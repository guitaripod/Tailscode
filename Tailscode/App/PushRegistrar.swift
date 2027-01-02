import CodingAgentKit
import CodingAgentKitApple
import Foundation
import MidgarCore
import TailscodeCore

/// Uploads the APNs device token to every connected claude-code bridge so the
/// server can push turn-completion alerts and silent usage refreshes. Older
/// bridges without the route 404; each upload is fire-and-forget.
@MainActor
enum PushRegistrar {
    private static let tokenKey = "tailscode.apnsToken"

    /// What the last upload attempt to a bridge established, so Settings can
    /// answer "why am I not getting pushes from this server" without the user
    /// reading the log.
    enum State: Equatable {
        case unknown
        case registered
        case unsupported
        /// The server is current and simply has nothing to send pushes with (omp-bridge holds no
        /// APNs client), which no retry and no update changes.
        case notOffered
        case failed(String)

        var label: String {
            switch self {
            case .unknown: return "Not checked"
            case .registered: return "Registered"
            case .unsupported: return "Bridge too old"
            case .notOffered: return "Sends no pushes"
            case .failed: return "Failed"
            }
        }
    }

    private(set) static var states: [URL: State] = [:]

    /// Whether a bridge that accepted this device's token actually holds an APNs client behind
    /// it, read from `registerDeviceTokenReceipt`'s own answer rather than assumed from the bare
    /// success of registering. Absent for a bridge that predates the receipt — that is not the
    /// same as `false`, and `covers(profileID:)` reads it that way.
    private(set) static var delivers: [URL: Bool] = [:]

    /// Whether each bridge took this installation's Live Activity start token. A bridge that has
    /// not — an older one, or one that updated since it was last told — is told again whenever the
    /// app comes forward, so it starts cards from its next turn without the app being relaunched.
    private(set) static var startsCards: [URL: Bool] = [:]

    static var ackedBridgeURLs: Set<URL> {
        Set(states.filter { $0.value == .registered }.keys)
    }

    static func state(for baseURL: URL) -> State { states[baseURL] ?? .unknown }

    /// Whether a bridge's own remote push already announces this profile's turn endings, so a
    /// local fallback would only duplicate it. Registered with no verdict on `delivers` — an
    /// older bridge that predates the field — keeps today's behaviour and still reads as covered;
    /// only a bridge that says outright it holds no APNs client breaks coverage.
    static func covers(profileID: String) -> Bool {
        guard
            let profile = ConnectionController.shared.profiles.first(where: { $0.id == profileID }),
            profile.backend == .claudeCode, states[profile.baseURL] == .registered
        else { return false }
        return delivers[profile.baseURL] != false
    }

    /// The servers that took this device's token and push to it, each once.
    static func pushingBackends() -> [(profile: ConnectionProfile, backend: any CodingAgentBackend)] {
        var seen = Set<URL>()
        return ConnectionController.shared.allBackends().filter { entry in
            let url = entry.profile.baseURL
            return entry.profile.backend == .claudeCode
                && !entry.profile.id.hasPrefix(DemoWorld.profilePrefix)
                && states[url] == .registered && delivers[url] != false
                && seen.insert(url).inserted
        }
    }

    static var hasToken: Bool { UserDefaults.standard.string(forKey: tokenKey) != nil }

    /// The APNs token bridges know this device by, while pushes from them are on.
    static var activeToken: String? {
        guard AppPreferences.pushAlertsEnabled else { return nil }
        return UserDefaults.standard.string(forKey: tokenKey)
    }

    static func register(tokenHex: String) {
        if UserDefaults.standard.string(forKey: tokenKey) != tokenHex {
            states.removeAll()
        }
        UserDefaults.standard.set(tokenHex, forKey: tokenKey)
        upload(tokenHex)
    }

    static func reregisterIfNeeded() {
        guard let token = UserDefaults.standard.string(forKey: tokenKey) else { return }
        upload(token)
    }

    /// Hands every bridge the person's new notification rules. A push is decided on the server,
    /// so a rule the server has not heard is a rule that does nothing to what reaches the phone.
    static func rulesChanged() {
        guard let token = UserDefaults.standard.string(forKey: tokenKey) else { return }
        upload(token, skippingAcked: false)
    }

    private static var told: NoticeWriter??
    private static var writerWatch: NSObjectProtocol?
    private static var lookedForWriter = false

    /// Tells every bridge when another model is filed as the person's, or may no longer tell turns in
    /// short, since it is the one that says what finished work came to.
    private static func watchWriter() {
        guard writerWatch == nil else { return }
        writerWatch = NotificationCenter.default.addObserver(
            forName: YourModelStore.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                guard let told, told != NoticeGist.writer() else { return }
                rulesChanged()
            }
        }
    }

    /// Looks once a launch for a model on the person's machines where none is filed, by the one rule
    /// every surface files by. Filing it is heard by the watch, which hands it to the bridges.
    private static func findWriter() {
        watchWriter()
        guard !lookedForWriter, NeuralGistSetting.isOn, YourModelStore.current() == nil else { return }
        lookedForWriter = true
        let places = StudioPlatform.modelPlaces()
        Task.detached(priority: .utility) {
            YourModelStore.adopt(await YourModelSurvey.survey(places))
        }
    }

    /// Applies the server-push preference: on, every bridge gets the token back;
    /// off, every bridge is told to forget it, which is the only thing that
    /// actually stops the pushes arriving.
    static func applyPreference() {
        guard let token = UserDefaults.standard.string(forKey: tokenKey) else { return }
        if AppPreferences.pushAlertsEnabled {
            upload(token)
        } else {
            unregisterAll(token: token)
        }
    }

    static func unregister(from backend: any CodingAgentBackend, baseURL: URL, name: String) {
        states.removeValue(forKey: baseURL)
        delivers.removeValue(forKey: baseURL)
        startsCards.removeValue(forKey: baseURL)
        guard let token = UserDefaults.standard.string(forKey: tokenKey) else { return }
        let registration = DevicePushRegistration(
            token: token, environment: environment, liveActivity: forgetting)
        Task {
            if (try? await backend.unregisterDeviceToken(registration)) != nil {
                MidgarLog.info(
                    "push: device token unregistered from \(name)", category: .connection)
            }
        }
    }

    private static func unregisterAll(token: String) {
        let registration = DevicePushRegistration(
            token: token, environment: environment, liveActivity: forgetting)
        for entry in bridges(skippingAcked: false) {
            let backend = entry.backend
            let name = entry.profile.name
            let baseURL = entry.profile.baseURL
            states.removeValue(forKey: baseURL)
            delivers.removeValue(forKey: baseURL)
            startsCards.removeValue(forKey: baseURL)
            Task {
                if (try? await backend.unregisterDeviceToken(registration)) != nil {
                    MidgarLog.info(
                        "push: device token unregistered from \(name)", category: .connection)
                }
            }
        }
    }

    /// What a bridge reads as "forget this installation's start token" when the device leaves it.
    private static var forgetting: LiveActivityStarter {
        LiveActivityStarter(
            token: "", deviceID: LiveActivityDevice.id, profileID: "", profileName: "", follows: false)
    }

    private static var environment: String {
        #if DEBUG
            "development"
        #else
            "production"
        #endif
    }

    private static func bridges(skippingAcked: Bool)
        -> [(profile: ConnectionProfile, backend: any CodingAgentBackend)]
    {
        var seen = Set<URL>()
        let owesStartToken = LiveActivityStartToken.current != nil
        return ConnectionController.shared.allBackends().filter { entry in
            let url = entry.profile.baseURL
            let settled = ackedBridgeURLs.contains(url) && (!owesStartToken || startsCards[url] == true)
            return entry.profile.backend == .claudeCode
                && !entry.profile.id.hasPrefix(DemoWorld.profilePrefix)
                && !(skippingAcked && settled)
                && seen.insert(url).inserted
        }
    }

    private static func upload(_ token: String, skippingAcked: Bool = true) {
        guard AppPreferences.pushAlertsEnabled else { return }
        let rules = AppPreferences.noticeRules.wire()
        let writer = NoticeGist.writer()
        told = .some(writer)
        findWriter()
        let bridges = bridges(skippingAcked: skippingAcked)
        guard !bridges.isEmpty else { return }
        MidgarLog.info(
            "push: uploading device token to \(bridges.count) bridge(s)", category: .connection)
        for entry in bridges {
            let backend = entry.backend
            let name = entry.profile.name
            let baseURL = entry.profile.baseURL
            let registration = DevicePushRegistration(
                token: token, environment: environment, rules: rules,
                liveActivity: LiveActivityStartToken.starter(for: entry.profile),
                deviceID: LiveActivityDevice.id, writer: writer)
            Task {
                do {
                    let receipt = try await backend.registerDeviceTokenReceipt(registration)
                    states[baseURL] = .registered
                    delivers[baseURL] = receipt.delivers
                    startsCards[baseURL] = receipt.startsCards
                    StandingReporter.registered(baseURL)
                    NotificationManager.syncBadge()
                    MidgarLog.info(
                        "push: device token registered with \(name) (delivers=\(receipt.delivers.map(String.init) ?? "unknown"))",
                        category: .connection
                    )
                } catch {
                    states[baseURL] = Self.classify(error)
                    delivers.removeValue(forKey: baseURL)
                    startsCards.removeValue(forKey: baseURL)
                    MidgarLog.error(
                        "push: registration with \(name) failed: \(error.localizedDescription)", category: .connection)
                }
                NotificationCenter.default.post(name: didChangeStates, object: nil)
            }
        }
    }

    /// A bridge that predates the push routes answers 404, which is a
    /// deployment fact the user can fix, not a transient error. One that has the
    /// routes and no way to send answers 501, which nothing on this side fixes.
    private static func classify(_ error: Error) -> State {
        if case AgentError.http(let status, _) = error {
            if status == 404 { return .unsupported }
            if status == 501 { return .notOffered }
        }
        return .failed(SessionListViewModel.readable(error))
    }

    static let didChangeStates = Notification.Name("PushRegistrar.didChangeStates")
}
