import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Synchronization

/// The desk that sets Tailscode's own model up, as the page sees it. Only a Linux computer has one.
public protocol OwnModelKeeping: AnyObject, Sendable {
    var state: OwnModelState { get }
    var size: Int64 { get }
    var canLend: Bool { get }
    @discardableResult
    func watch(_ handler: @escaping @Sendable (OwnModelState) -> Void) -> UUID
    func unwatch(_ id: UUID)
    func setUp(lends: Bool)
    func pause()
    func resume()
    func remove()
    func setLends(_ on: Bool)
}

extension OwnModel {
    /// The one on this computer, where a computer like this can have one.
    public static var keeper: (any OwnModelKeeping)? {
        #if os(Linux)
            return OwnModelDesk.shared
        #else
            return nil
        #endif
    }
}

/// One thing the model does, as a switch.
public enum YourModelUse: String, CaseIterable, Sendable, Identifiable {
    case inShort, clean, shipped, studio

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inShort: YourModelPageWords.useInShort
        case .clean: YourModelPageWords.useClean
        case .shipped: YourModelPageWords.useShipped
        case .studio: YourModelPageWords.useStudio
        }
    }

    public var body: String {
        switch self {
        case .inShort: YourModelPageWords.useInShortBody
        case .clean: YourModelPageWords.useCleanBody
        case .shipped: YourModelPageWords.useShippedBody
        case .studio: YourModelPageWords.useStudioBody
        }
    }

    public var isOn: Bool {
        switch self {
        case .inShort: NeuralGistSetting.isOn
        case .clean: CleanSetting.current.modelTidies
        case .shipped: ShippedSetting.isOn
        case .studio: YourModelStore.current()?.enabled ?? true
        }
    }

    public func set(_ on: Bool) {
        switch self {
        case .inShort: NeuralGistSetting.set(on)
        case .clean: CleanSetting.update { $0.modelTidies = on }
        case .shipped: ShippedSetting.set(on)
        case .studio: YourModelStore.setStudio(on)
        }
    }

    /// The uses a page offers. The Studio has a choice of its own for the model inside a device, so its switch is
    /// about a filed one.
    public static func offered(filed: ImageGenHelper?) -> [YourModelUse] {
        allCases.filter { $0 != .studio || filed != nil }
    }
}

/// The sample turn on the page: what an agent did, line by line, and what a person reads of it. Before anybody
/// can write, it is an example written once; after that it is the real writer's, with the time it took.
public struct YourModelShow: Sendable, Equatable {
    public enum Stage: Sendable, Equatable {
        case example, reading, told, failed
    }

    /// One line of what the agent did.
    public struct Line: Sendable, Equatable, Identifiable {
        public let id: Int
        public let zone: NeuralZone
        public let text: String
    }

    public var stage: Stage
    public var title: String
    public var now: String
    /// "29 steps read in 1.2 s", nil for the example.
    public var took: String?

    /// How many lines stand for the whole turn.
    static let shown = 7

    /// The lines of the sample turn, spread over the whole of it.
    public static let lines: [Line] = {
        let steps = (NeuralGistSample.model()?.steps ?? []).filter { !$0.detail.isEmpty }
        guard steps.count > shown else { return steps.enumerated().map { Line(id: $0.offset, zone: $0.element.zone, text: $0.element.detail) } }
        return (0..<shown).map { slot in
            let step = steps[slot * (steps.count - 1) / (shown - 1)]
            return Line(id: slot, zone: step.zone, text: step.detail)
        }
    }()

    public static var example: YourModelShow {
        let gist = NeuralGistSample.model().flatMap(NeuralGistDemo.film)
        return YourModelShow(stage: .example, title: gist?.title ?? "", now: gist?.now ?? "")
    }

    static func told(_ gist: NeuralGist, seconds: TimeInterval) -> YourModelShow {
        YourModelShow(
            stage: .told, title: gist.title, now: gist.now,
            took: YourModelPageWords.showTook(seconds, steps: NeuralGistSample.stepCount))
    }

    func at(_ stage: Stage) -> YourModelShow {
        var next = self
        next.stage = stage
        return next
    }
}

/// The Your model page at work, the same on every client: it looks for models, knows who writes, has the writer
/// tell the sample turn once, carries out the one press and says what to draw. A client draws the `Reading` and
/// calls back, and holds no rule of its own.
///
/// Everything happens on a line of its own. Each reading that differs from the last is handed to `onChange` from
/// there, and a client hops to its own thread. Nothing that would make a server load a model happens without a
/// press.
public final class YourModelRoom: @unchecked Sendable {
    /// One who could write.
    public struct Writer: Sendable, Equatable, Identifiable {
        public let id: String
        public let title: String
        public let detail: String
        public let isChosen: Bool
    }

    /// Who could write on one machine, this device's own first.
    public struct Group: Sendable, Equatable, Identifiable {
        public let id: String
        public let title: String
        public let writers: [Writer]
    }

    /// What can be done with the model the app set up here.
    public struct Own: Sendable, Equatable {
        /// Whether other devices may ask it, nil where this computer cannot offer it.
        public let lends: Bool?
        public let bytes: Int64
    }

    /// The speed of the filed model, asked for by a press.
    public enum Speed: Sendable, Equatable {
        case idle
        case asking(String)
        case told(line: String, text: String)
        case failed(String)
    }

    /// The same model as an agent of a server that lists it.
    public struct Carry: Sendable, Equatable {
        public let title: String
        public let body: String
        /// Whether it is in the party already.
        public let isCarried: Bool
    }

    public struct Reading: Sendable, Equatable {
        public var page: YourModelPage
        public var show: YourModelShow
        public var groups: [Group]
        public var isLooking: Bool
        /// "5 models on 2 servers", or where it looked and found none.
        public var found: String
        public var suggestion: YourModelCandidate?
        public var filed: ImageGenHelper?
        /// "Qwen3.5 2B on this device, kept warm": what the filed model is, for whoever wants to know.
        public var about: String?
        public var own: Own?
        public var speed: Speed
        public var carry: Carry?
        public var uses: [YourModelUse]
    }

    public var onChange: (@Sendable (Reading) -> Void)? {
        get { hook.withLock { $0 } }
        set { hook.withLock { $0 = newValue } }
    }

    private static let deviceID = "device"
    /// What each writer said of the sample turn since the app started: nobody is asked twice.
    private static let told = Mutex<[String: YourModelShow]>([:])

    private let hook = Mutex<(@Sendable (Reading) -> Void)?>(nil)
    private let line = DispatchQueue(label: "tailscode.yourmodel.room", qos: .userInitiated)
    private let device: ModelDevice
    private let without: BuiltInModel
    private let desk: NeuralGistDesk
    private let own: (any OwnModelKeeping)?
    private let transport: any NeuralGistTransport
    private let survey: @Sendable ([YourModelSurvey.Place]) async -> [YourModelServer]
    private let clock: @Sendable () -> Date

    private var held: Reading?
    private var servers: [YourModelServer] = []
    private var places: [YourModelSurvey.Place] = []
    private var profiles: [ConnectionProfile] = []
    private var hasLooked = false
    private var looking = 0
    private var show = YourModelShow.example
    private var shown: String?
    private var speed = Speed.idle
    private var speedOf: String?
    private var work: [Task<Void, Never>] = []
    private var watch: YourModelWatch?
    private var ownWatch: UUID?
    private var observers: [any NSObjectProtocol] = []

    /// - Parameter without: how the model inside the device stands where the system is too old to be asked.
    public init(
        device: ModelDevice, without: BuiltInModel = .none, desk: NeuralGistDesk = .shared,
        own: (any OwnModelKeeping)? = OwnModel.keeper, transport: any NeuralGistTransport = NeuralGistURLTransport(),
        survey: @escaping @Sendable ([YourModelSurvey.Place]) async -> [YourModelServer] = { await YourModelSurvey.survey($0) },
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.device = device
        self.without = without
        self.desk = desk
        self.own = own
        self.transport = transport
        self.survey = survey
        self.clock = clock
        watch = YourModelWatch { [weak self] in self?.again() }
        ownWatch = own?.watch { [weak self] _ in self?.again() }
        observers = [NeuralGistDesk.didChange, NeuralGistSetting.didChange].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                guard note.object == nil else { return }
                self?.again()
            }
        }
    }

    deinit {
        ownWatch.map { own?.unwatch($0) }
        observers.forEach(NotificationCenter.default.removeObserver)
        work.forEach { $0.cancel() }
    }

    /// The page as it stands, for its first drawing.
    public var reading: Reading { line.sync { held ?? make() } }

    /// Looks on every place at once and files what it finds where nothing is filed by hand.
    public func look(_ places: [YourModelSurvey.Place], profiles: [ConnectionProfile]) {
        line.async { [self] in
            self.places = places
            self.profiles = profiles
            lookAgain()
        }
    }

    /// Carries out the page's one press.
    /// - Returns: false for what only the client can do: opening the system's settings, or the setup.
    @discardableResult
    public func press(_ action: YourModelPage.Action) -> Bool {
        switch action {
        case .openSettings, .openSetup: return false
        case .setUpOwn: own.map { $0.setUp(lends: $0.canLend) }
        case .pause: own?.pause()
        case .resume: own?.resume()
        case .load: line.async { [self] in tell(isPressed: true) }
        case .look: line.async { [self] in lookAgain() }
        }
        return true
    }

    /// Has somebody else write, by the id of a row.
    public func choose(_ id: String) {
        line.async { [self] in
            if id == Self.deviceID { return YourModelStore.letDeviceLead() }
            guard let candidate = servers.flatMap(\.models).first(where: { $0.id == id }) else { return }
            YourModelStore.choose(candidate, byHand: true)
        }
    }

    public func useSuggestion() {
        line.async { [self] in
            guard let suggestion = held?.suggestion else { return }
            YourModelStore.choose(suggestion, byHand: true)
        }
    }

    /// Has the writer tell the sample again.
    public func tellAgain() {
        line.async { [self] in
            guard let writer = writer(isPressed: true) else { return }
            Self.told.withLock { _ = $0.removeValue(forKey: writer.id) }
            tell(isPressed: true)
        }
    }

    public func setLends(_ on: Bool) { own?.setLends(on) }

    public func removeOwn() { own?.remove() }

    public func set(_ use: YourModelUse, _ on: Bool) {
        use.set(on)
        again()
    }

    /// Times the filed model on a fixed question.
    public func measure() {
        line.async { [self] in
            guard let filed = YourModelStore.current() else { return }
            speed = .asking("")
            speedOf = filed.identity
            say()
            keep(
                Task { [weak self] in
                    do {
                        let proof = try await YourModelProving.prove(filed) { [weak self] text in
                            self?.measured(filed, .asking(text))
                        }
                        self?.measured(filed, .told(line: proof.line, text: proof.text))
                    } catch {
                        let reason = (error as? ImageGenEnhancer.Failure)?.reason ?? error.localizedDescription
                        self?.measured(filed, .failed(reason))
                    }
                })
        }
    }

    private func measured(_ filed: ImageGenHelper, _ next: Speed) {
        line.async { [self] in
            guard speedOf == filed.identity else { return }
            speed = next
            say()
        }
    }

    /// Carries the filed model in the party, where an agent's server lists it.
    /// - Returns: why it could not, or nil.
    public func carry() -> String? {
        let profiles = line.sync { self.profiles }
        guard let filed = YourModelStore.current(),
            let offer = YourModelAgents.offers(of: filed.model, profiles: profiles).first
        else { return nil }
        let full = YourModelAgents.carry(offer, name: filed.label) == .full
        again()
        return full ? YourModelWords.partyFull : nil
    }

    /// Reads everything again, after something the page shows may have changed.
    public func again() {
        line.async { [self] in
            say()
            tell(isPressed: false)
        }
    }

    private func lookAgain() {
        looking += 1
        let mine = looking
        let places = places
        say()
        tell(isPressed: false)
        keep(
            Task { [weak self, survey] in
                let found = await survey(places)
                self?.landed(found, look: mine)
            })
    }

    private func landed(_ found: [YourModelServer], look mine: Int) {
        line.async { [self] in
            guard looking == mine else { return }
            servers = found
            looking = 0
            hasLooked = true
            YourModelStore.adopt(found)
            say()
            tell(isPressed: false)
        }
    }

    private func keep(_ task: Task<Void, Never>) {
        work.removeAll(where: \.isCancelled)
        work = work.suffix(4) + [task]
    }

    private func say() {
        let next = make()
        guard next != held else { return }
        held = next
        onChange?(next)
    }

    private func situation() -> YourModelPage.Situation {
        let filed = YourModelStore.current()
        var found = YourModelPick.find(filed, in: servers)
        if found == nil, let filed, OwnModel.isHere(filed), own?.state.isReady == true { found = OwnModel.candidate() }
        return YourModelPage.Situation(
            device: device, builtIn: desk.builtIn ?? without, filed: filed, found: found, hasLooked: hasLooked,
            own: own?.state, ownSize: own?.size ?? 0)
    }

    private func make() -> Reading {
        let now = situation()
        var next = Self.reading(of: now, servers: servers, profiles: profiles)
        next.show = show
        next.isLooking = looking > 0
        next.speed = speedOf == now.filed?.identity ? speed : .idle
        return next
    }

    /// The page for a situation, with nobody asked anything: what a check lands on a page it lays out.
    public static func reading(
        of now: YourModelPage.Situation, servers: [YourModelServer], profiles: [ConnectionProfile] = []
    ) -> Reading {
        let models = servers.flatMap(\.models).count
        return Reading(
            page: YourModelPage.make(now), show: .example, groups: groups(now, servers), isLooking: false,
            found: models == 0 ? YourModelWords.noneBody : YourModelWords.found(models: models, servers: servers.count),
            suggestion: now.deviceWrites ? nil : YourModelPick.suggestion(for: now.filed, in: servers), filed: now.filed,
            about: now.filed.map { about($0, now.found) }, own: ownControls(now.own), speed: .idle,
            carry: now.filed.map { carry($0, profiles) }, uses: YourModelUse.offered(filed: now.filed))
    }

    private static func about(_ filed: ImageGenHelper, _ found: YourModelCandidate?) -> String {
        guard let found else { return YourModelWords.place(filed) }
        return [YourModelWords.detail(found), YourModelWords.place(found)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func ownControls(_ state: OwnModelState?) -> Own? {
        guard case .ready(let ready) = state else { return nil }
        return Own(lends: ready.lends, bytes: ready.bytes)
    }

    private static func carry(_ filed: ImageGenHelper, _ profiles: [ConnectionProfile]) -> Carry {
        let offers = YourModelAgents.offers(of: filed.model, profiles: profiles)
        let name = filed.label ?? filed.model
        guard let first = offers.first else { return Carry(title: name, body: YourModelWords.agentsNone, isCarried: true) }
        return Carry(
            title: name, body: YourModelWords.agentsOffer(offers.map(\.said)), isCarried: YourModelAgents.isCarried(first))
    }

    private static func groups(_ now: YourModelPage.Situation, _ servers: [YourModelServer]) -> [Group] {
        var all: [Group] = []
        if now.builtIn == .ready {
            let row = Writer(
                id: deviceID, title: NeuralGistDeviceWords.appleIntelligence,
                detail: YourModelPageWords.builtInRow, isChosen: now.deviceWrites)
            all.append(Group(id: deviceID, title: now.device.heading, writers: [row]))
        }
        for server in servers {
            let writers = server.rows(filed: now.filed).map { row in
                let standsIn = row.isFiled && now.deviceWrites
                return Writer(
                    id: row.candidate.id, title: row.title,
                    detail: standsIn ? row.detail + " · " + YourModelPageWords.standsIn : row.detail,
                    isChosen: row.isFiled && !standsIn)
            }
            if !writers.isEmpty { all.append(Group(id: server.id, title: server.heading, writers: writers)) }
        }
        return all
    }

    /// Who the sample may be asked of, with the name its answer is kept under.
    private struct Asked {
        let id: String
        let write: @Sendable (any NeuralGistTransport) async -> NeuralGist?
    }

    private func writer(isPressed: Bool) -> Asked? {
        let now = situation()
        if now.deviceWrites, let model = desk.deviceModel {
            guard isPressed || model.mayTell else { return nil }
            return Asked(id: Self.deviceID) { _ in await NeuralGistSample.write(device: model) }
        }
        guard let filed = now.filed, YourModelStore.isPrivate(filed), !desk.isMuted,
            isPressed || YourModelPick.asksOnItsOwn(now.found)
        else { return nil }
        return Asked(id: filed.identity) { await NeuralGistSample.write(helper: filed, transport: $0) }
    }

    /// Has whoever writes tell the sample turn, once since the app started.
    private func tell(isPressed: Bool) {
        guard let writer = writer(isPressed: isPressed) else {
            if show.stage != .example, shown.map({ $0 != current() }) ?? true {
                (show, shown) = (.example, nil)
                say()
            }
            return
        }
        if let told = Self.told.withLock({ $0[writer.id] }) {
            (show, shown) = (told, writer.id)
            return say()
        }
        guard shown != writer.id || isPressed, show.stage != .reading || shown != writer.id else { return }
        shown = writer.id
        show = show.at(.reading)
        say()
        keep(
            Task { [weak self, transport, clock] in
                let began = clock()
                let gist = await writer.write(transport)
                self?.heard(gist, from: writer.id, seconds: clock().timeIntervalSince(began))
            })
    }

    /// Who writes now, whether or not it may be asked this moment.
    private func current() -> String? {
        let now = situation()
        return now.deviceWrites ? Self.deviceID : now.filed?.identity
    }

    private func heard(_ gist: NeuralGist?, from writer: String, seconds: TimeInterval) {
        let told = gist.map { YourModelShow.told($0, seconds: seconds) }
        if let told { Self.told.withLock { $0[writer] = told } }
        line.async { [self] in
            guard shown == writer else { return }
            show = told ?? YourModelShow.example.at(.failed)
            say()
        }
    }

    /// For a check: as if the app had just started.
    static func forget() { told.withLock { $0 = [:] } }
}
