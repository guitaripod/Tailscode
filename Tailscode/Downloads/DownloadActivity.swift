import ActivityKit
import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// Keeps the card of the downloads on the Lock Screen and in the Dynamic Island.
///
/// iOS lets only an app that is in front put a card up, and shows neither over the app it belongs to, so
/// it is asked for once a download proves to take a while and written as the app leaves the screen. From
/// then on the app sleeps: the bar moves by itself from how fast it was going, and where the server can
/// push, that server puts it right as the bytes leave it (`POST /files/downloads/card`). The process the
/// system wakes when the last piece is here writes how it ended.
@MainActor
final class DownloadActivity {
    static let shared = DownloadActivity()

    /// A download over sooner than this is not worth a card.
    private static let worthwhile: TimeInterval = 4
    /// How long a card that has nothing more to say stays on the Lock Screen.
    private static let lingers: TimeInterval = 30 * 60

    private let voice = DownloadCardVoice()
    private var line: Task<Void, Never>?
    private var started = false
    /// The downloads this card is about: all that were under way at any time since it was put up.
    private var outing: Set<String> = []
    private var isUp = false
    private var shown: DownloadCard?
    /// Whether the app has left the screen, or is about to: iOS still calls it active as it leaves.
    private var isAway = false
    /// The server that keeps the card right, and what it was told.
    private var keeper: (profileID: String, files: Set<String>)?

    func start() {
        guard !started else { return }
        started = true
        isAway = !isInFront
        PauseDownloadIntent.pause = { id in await Self.pauseFromCard(id) }
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(leaving), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(
            self, selector: #selector(back), name: UIApplication.didBecomeActiveNotification, object: nil)
        enqueue { voice in
            guard let standing = await voice.meet() else { return }
            await MainActor.run {
                let own = DownloadActivity.shared
                own.isUp = true
                own.shown = standing
                own.outing.formUnion(standing.items.map(\.id))
                own.follow()
            }
        }
    }

    private var isInFront: Bool { UIApplication.shared.applicationState == .active }

    private var readings: [DownloadReading] {
        DownloadCenter.shared.records.filter { outing.contains($0.id) }.map(DownloadCenter.shared.reading)
    }

    /// Something began, moved, turned or ended.
    func follow() {
        guard started else { return }
        let center = DownloadCenter.shared
        outing.formUnion(center.active.map(\.id))
        guard AppPreferences.liveActivitiesEnabled else { return takeDown() }
        guard !outing.isEmpty else { return }
        if isInFront {
            if !center.isBusy { return takeDown() }
            if !isUp, center.active.contains(where: isWorthwhile) { say() }
        } else {
            guard isUp else { return }
            say()
        }
    }

    private func isWorthwhile(_ record: DownloadRecord) -> Bool {
        let reading = DownloadCenter.shared.reading(record)
        guard record.phase == .running, Date().timeIntervalSince(record.askedAt) > 1 else { return false }
        return reading.left.map { $0 > Self.worthwhile } ?? (Date().timeIntervalSince(record.askedAt) > Self.worthwhile)
    }

    /// The person is about to see the card and not the app.
    @objc private func leaving() {
        isAway = true
        guard started, AppPreferences.liveActivitiesEnabled, DownloadCenter.shared.isBusy else { return }
        outing.formUnion(DownloadCenter.shared.active.map(\.id))
        say()
    }

    @objc private func back() {
        isAway = false
        handBack()
        enqueue { await $0.sweep() }
        follow()
    }

    /// Writes the card, or puts it up. What only moved is not written again while the app is not in front,
    /// since the card moves by itself.
    private func say() {
        let now = Date()
        let card = DownloadCard(readings, now: now)
        guard !card.items.isEmpty else { return takeDown() }
        if let shown, isUp, !isInFront, shown.isSameNews(as: card) { return }
        shown = card
        isUp = true
        let hold = DownloadCenter.awake("card")
        if card.isOver, !isInFront {
            handBack()
            outing = []
            isUp = false
            shown = nil
            enqueue { voice in
                await voice.end(with: card, until: now.addingTimeInterval(Self.lingers))
                await MainActor.run { hold?.release() }
            }
            return
        }
        MidgarLog.info("download card: \(card.gist)", category: .downloads)
        enqueue { voice in
            let token = await voice.say(card, staleAt: card.staleAt(from: now))
            if let token { await DownloadActivity.shared.handOver(token: token, card: card) }
            await MainActor.run { hold?.release() }
        }
    }

    private func takeDown() {
        outing = []
        guard isUp else { return }
        isUp = false
        shown = nil
        handBack()
        enqueue { await $0.takeDown() }
    }

    private static func pauseFromCard(_ id: String) async {
        MidgarLog.info("download \(id): paused from the card", category: .downloads)
        DownloadCenter.shared.pause(id)
        await shared.flush()
    }

    /// One after the other, so the last word is the latest.
    private func enqueue(_ work: @escaping @Sendable (DownloadCardVoice) async -> Void) {
        let before = line
        let voice = voice
        line = Task.detached(priority: .userInitiated) {
            await before?.value
            await work(voice)
        }
    }

    func flush() async { await line?.value }
}

/// The server that keeps the card right while the app sleeps.
extension DownloadActivity {
    /// Hands the card to the server most of what is under way comes from. One that cannot push says so,
    /// and one from before it could answers with an error; the card then goes on by its own reckoning.
    private func handOver(token: String, card: DownloadCard) async {
        let running = card.items.filter { $0.phase.isActive && $0.phase != .finishing && $0.total != nil }
        guard isAway, !running.isEmpty else { return handBack() }
        let owners = running.compactMap { item in
            DownloadCenter.shared.record(item.id).map { (item, $0.profileID) }
        }
        let owed = Dictionary(grouping: owners, by: \.1).mapValues { entries in
            entries.reduce(0) { $0 + ($1.0.total ?? 0) - $1.0.received }
        }
        guard let lead = owed.max(by: { $0.value < $1.value })?.key else { return }
        let files = owners.filter { $0.1 == lead }.map(\.0)
        if keeper?.profileID != lead { handBack() }
        guard
            let body = try? DownloadCardHandOver(
                token: token, environment: Self.environment, state: card,
                files: files.map { .init(id: $0.id, total: $0.total ?? 0, received: $0.received) }
            ).encoded()
        else { return }
        keeper = (lead, Set(files.map(\.id)))
        let answer = await Self.send("POST", query: nil, body: body, to: lead)
        MidgarLog.info("download card: handed to its server, \(answer)", category: .downloads)
    }

    /// The app writes the card itself again.
    private func handBack() {
        guard let keeper else { return }
        self.keeper = nil
        enqueue { voice in
            guard let token = await voice.token else { return }
            _ = await Self.send("DELETE", query: token, body: nil, to: keeper.profileID)
        }
    }

    private static func send(_ method: String, query token: String?, body: Data?, to profileID: String) async -> String {
        guard let profile = ConnectionController.shared.profiles.first(where: { $0.id == profileID }) else {
            return "no such server"
        }
        let credentials = ConnectionController.shared.password(for: profileID).map {
            BasicCredentials(username: "claude", password: $0)
        }
        let builder = RequestBuilder(config: ServerConfig(baseURL: profile.baseURL, credentials: credentials))
        guard
            var request = try? builder.request(
                method == "POST" ? .post : .delete, "/files/downloads/card",
                query: token.map { [URLQueryItem(name: "token", value: $0)] } ?? [], body: body)
        else { return "no address" }
        request.timeoutInterval = 8
        guard let (data, response) = try? await URLSession.shared.data(for: request) else { return "no answer" }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let delivers = String(decoding: data, as: UTF8.self).contains("\"delivers\":true")
        return status == 200 ? (delivers ? "which pushes" : "which cannot push") : "refused with \(status)"
    }

    private static var environment: String {
        #if DEBUG
            "development"
        #else
            "production"
        #endif
    }
}

/// What a server is told about the card (`POST /files/downloads/card`).
struct DownloadCardHandOver: Encodable {
    struct File: Encodable {
        let id: String
        let total: Int
        let received: Int
    }

    let token: String
    let environment: String
    let state: DownloadCard
    let files: [File]

    /// Dates as ActivityKit reads them out of a push, which is the coder's own way with them.
    func encoded() throws -> Data { try JSONEncoder().encode(self) }
}

/// The one voice ActivityKit hears about downloads, away from the main thread: its calls wait on a daemon.
actor DownloadCardVoice {
    /// `@unchecked` for what ``CardHandle`` says of ActivityKit's own.
    private struct Card: @unchecked Sendable {
        let activity: Activity<DownloadActivityAttributes>
        var stands: Bool { activity.activityState == .active || activity.activityState == .stale }
    }

    private var card: Card?
    private(set) var token: String?
    private var listening: Task<Void, Never>?

    /// The card a process before this one left standing, and what it says. Any other goes.
    func meet() async -> DownloadCard? {
        let left = Activity<DownloadActivityAttributes>.activities
        let standing = left.first { $0.activityState == .active || $0.activityState == .stale }
        for stray in left where stray.id != standing?.id && stray.activityState != .ended {
            await stray.end(nil, dismissalPolicy: .immediate)
        }
        guard let standing else { return nil }
        card = Card(activity: standing)
        listen(to: standing)
        return standing.content.state
    }

    /// Answers with the token a server can push to the card with, once there is one.
    func say(_ state: DownloadCard, staleAt: Date?) async -> String? {
        let content = ActivityContent(state: state, staleDate: staleAt)
        if let card, card.stands {
            await card.activity.update(content)
        } else {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
            do {
                let made = try put(content)
                card = Card(activity: made)
                token = nil
                listen(to: made)
            } catch {
                MidgarLog.info("download card: not shown, \(error.localizedDescription)", category: .downloads)
                return nil
            }
        }
        for _ in 0..<30 where token == nil { try? await Task.sleep(for: .milliseconds(100)) }
        return token
    }

    /// A card a server can push to, or where the system grants none of those, one that only this app writes.
    private func put(_ content: ActivityContent<DownloadCard>) throws -> Activity<DownloadActivityAttributes> {
        do {
            return try Activity.request(attributes: DownloadActivityAttributes(), content: content, pushType: .token)
        } catch {
            MidgarLog.info("download card: none to push to, \(error)", category: .downloads)
            return try Activity.request(attributes: DownloadActivityAttributes(), content: content, pushType: nil)
        }
    }

    func end(with state: DownloadCard, until: Date) async {
        MidgarLog.info("download card: over, \(state.gist)", category: .downloads)
        await card?.activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(until))
        letGo()
    }

    /// Takes away the cards of downloads that were over before the person came back: they would pile up
    /// over the next one's.
    func sweep() async {
        for over in Activity<DownloadActivityAttributes>.activities where over.activityState == .ended {
            await over.end(nil, dismissalPolicy: .immediate)
        }
    }

    func takeDown() async {
        for standing in Activity<DownloadActivityAttributes>.activities {
            await standing.end(nil, dismissalPolicy: .immediate)
        }
        letGo()
    }

    private func letGo() {
        listening?.cancel()
        listening = nil
        card = nil
        token = nil
    }

    private func listen(to activity: Activity<DownloadActivityAttributes>) {
        listening?.cancel()
        token = activity.pushToken.map(Self.hex)
        nonisolated(unsafe) let activity = activity
        listening = Task { [weak self] in
            for await data in activity.pushTokenUpdates { await self?.heard(Self.hex(data)) }
        }
    }

    private func heard(_ token: String) { self.token = token }

    private static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
}
