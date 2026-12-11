import CodingAgentKit
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// What a provider's status page says about the chat in front of the person, or nothing.
///
/// A page lists a dozen components and incidents that name the models they hit. Only the parts the
/// chat's own door runs through count (Claude Code's agent and the API it calls, OpenAI's Responses
/// and Codex), and an incident naming models leaves alone a chat on a model it does not name: an
/// Opus chat is not told about "Elevated errors on Haiku".
public struct ProviderOutage: Sendable, Hashable {
    public struct Part: Sendable, Hashable {
        public let name: String
        public let health: ComponentHealth
    }

    public let page: StatusPage
    /// The worst health among the parts this chat runs through.
    public let health: ComponentHealth
    /// The open incident that concerns this chat, newest update first; nil when only a component's
    /// state says something is wrong.
    public let incident: StatusReport.Incident?
    public let parts: [Part]
    public let readAt: Date

    public var tone: StatusTone {
        max(health.tone, incident.map { Self.tone(impact: $0.impact) } ?? .fine)
    }

    /// A stable name for what is being said, so a person who put this one away is not shown it
    /// again until the page says something new.
    public var key: String {
        "\(page.rawValue)|\(incident?.id ?? "-")|\(incident?.updates.first?.at.timeIntervalSince1970 ?? 0)|\(health.rawValue)"
    }

    public var link: URL { incident?.link ?? page.pageURL }

    /// The incident's own title, or the worst part's state: "Claude Code: Partial outage".
    public var headline: String {
        if let incident { return incident.name }
        guard let worst = parts.max(by: { $0.health < $1.health }) else { return health.words }
        return "\(worst.name): \(worst.health.words)"
    }

    /// The newest thing the company said, as it said it.
    public var latest: String? { incident?.updates.first?.body }

    /// One line for a banner: who says it and what, short enough for three lines on a phone.
    public var bannerLine: String {
        Localized.text("%@ reports: %@", page.company, Self.clip(headline, to: 90))
    }

    /// The fact on a desktop band: the company and the state, nothing that needs a second line.
    public var bandWords: String {
        Localized.text("%@: %@", page.company, stateWords)
    }

    /// The incident's stage in the company's own vocabulary when there is one, else the worst state.
    public var stateWords: String {
        if incident?.isMaintenance == true { return Localized.text("Maintenance") }
        if health != .operational { return health.words }
        return incident.map { Self.impactWords($0.impact) } ?? health.words
    }

    /// "Investigating · updated 4 min ago" under the headline.
    public func stageLine(now: Date = Date()) -> String {
        var pieces: [String] = []
        if let phase = incident?.updates.first?.phase ?? incident?.phase, let words = Self.phaseWords(phase) {
            pieces.append(words)
        }
        let when = incident?.updatedAt ?? readAt
        pieces.append(Localized.text("updated %@", Self.ago(when, now: now)))
        return pieces.joined(separator: " · ")
    }

    /// When the incident began, or nil for a state with no incident behind it.
    public func sinceLine(now: Date = Date()) -> String? {
        guard let started = incident?.startedAt else { return nil }
        return Localized.text("Began %@", Self.ago(started, now: now))
    }

    public static func phaseWords(_ phase: String) -> String? {
        switch phase {
        case "investigating": return Localized.text("Investigating")
        case "identified": return Localized.text("Identified")
        case "monitoring": return Localized.text("Monitoring a fix")
        case "in_progress": return Localized.text("In progress")
        case "verifying": return Localized.text("Verifying")
        case "scheduled": return Localized.text("Scheduled")
        case "resolved", "completed": return Localized.text("Resolved")
        default: return nil
        }
    }

    static func impactWords(_ impact: String) -> String {
        switch impact {
        case "critical": return ComponentHealth.majorOutage.words
        case "major": return ComponentHealth.partialOutage.words
        default: return ComponentHealth.degraded.words
        }
    }

    static func tone(impact: String) -> StatusTone {
        switch impact {
        case "critical", "major": return .danger
        case "minor": return .attention
        default: return .quiet
        }
    }

    /// "just now", "4 min ago", "2 h ago" in the device's language.
    public static func ago(_ date: Date, now: Date = Date()) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return Localized.text("just now") }
        if seconds < 3600 { return Localized.text("%lld min ago", Int64(seconds / 60)) }
        if seconds < 86400 { return Localized.text("%lld h ago", Int64(seconds / 3600)) }
        return Localized.text("%lld d ago", Int64(seconds / 86400))
    }

    static func clip(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

extension ProviderOutage {
    /// Which page speaks for a chat. Claude Code only ever calls Anthropic; opencode and Oh My Pi
    /// send through whatever door the model names, and only Anthropic's and OpenAI's doors have a
    /// page worth asking. A model on someone's own machine has no company to be down.
    public static func page(agent: AgentType?, selection: ModelSelection?, model: String? = nil) -> StatusPage? {
        if agent == .claudeCode { return .anthropic }
        let door = (selection?.providerID ?? "").lowercased()
        let name = (selection?.modelID ?? model ?? "").lowercased()
        if door == "anthropic" || door.hasPrefix("claude") { return .anthropic }
        if door == "openai" || door.hasPrefix("codex") || door == "chatgpt" { return .openai }
        if door.isEmpty {
            if name.hasPrefix("claude") { return .anthropic }
            if name.hasPrefix("gpt-") || name.contains("codex") { return .openai }
        }
        return nil
    }

    /// The parts of a page a chat runs through, by the words of their names, so a renamed
    /// component keeps being found: Claude Code's agent rides the API under it.
    static func runsThrough(_ name: String, page: StatusPage, agent: AgentType?) -> Bool {
        let lowered = name.lowercased()
        switch page {
        case .anthropic:
            if lowered.hasPrefix("claude api") { return true }
            return agent == .claudeCode && lowered.hasPrefix("claude code")
        case .openai:
            return lowered == "responses" || lowered == "chat completions" || lowered.contains("codex")
        }
    }

    /// Model families a status title names, and the chat's own, compared as words.
    static let families = [
        "opus", "sonnet", "haiku", "fable", "mythos", "gpt-5", "gpt-4", "codex",
    ]

    /// True when an incident's words name models and the chat's is not among them.
    static func namesOtherModels(_ incident: StatusReport.Incident, model: String?) -> Bool {
        guard let model = model?.lowercased(), !model.isEmpty else { return false }
        let text = ([incident.name] + incident.updates.prefix(1).map(\.body)).joined(separator: " ").lowercased()
        let named = families.filter { text.contains($0) }
        guard !named.isEmpty else { return false }
        return !named.contains { model.contains($0) }
    }

    /// What `report` says about a chat on `agent` sending with `model`, or nil when everything it
    /// runs through is fine.
    public static func read(
        _ report: StatusReport, agent: AgentType?, model: String?
    ) -> ProviderOutage? {
        let parts = report.components.filter { runsThrough($0.name, page: report.page, agent: agent) }
        let partIDs = Set(parts.map(\.id))
        let concerning = report.incidents.filter { incident in
            let touches =
                incident.componentIDs.isEmpty
                ? tone(impact: incident.impact) == .danger
                : !partIDs.isDisjoint(with: incident.componentIDs)
            return touches && !namesOtherModels(incident, model: model)
        }
        let sick = parts.filter { $0.health != .operational }
        let incident = concerning.max { lhs, rhs in
            (lhs.isMaintenance ? 0 : 1, tone(impact: lhs.impact), lhs.updatedAt)
                < (rhs.isMaintenance ? 0 : 1, tone(impact: rhs.impact), rhs.updatedAt)
        }
        if incident == nil {
            guard !sick.isEmpty else { return nil }
            if let modelSpecific = report.incidents.first(where: { namesOtherModels($0, model: model) }),
                !partIDs.isDisjoint(with: modelSpecific.componentIDs)
            {
                return nil
            }
        }
        let shown = (incident.map { touched in parts.filter { touched.componentIDs.contains($0.id) } } ?? [])
        let listed = (shown.isEmpty ? (sick.isEmpty ? parts : sick) : shown)
            .map { Part(name: $0.name, health: $0.health) }
        let health = listed.map(\.health).max() ?? .operational
        return ProviderOutage(
            page: report.page, health: health, incident: incident, parts: listed, readAt: report.readAt)
    }
}

/// Fetches the status pages chats run through, at most every two minutes per page and only while
/// some chat on that page is being drawn. The request carries nothing but the page's address — no
/// account, no machine, no model — and is never sent because a turn ended: a failed turn finds the
/// page the desk already holds, so nothing about this person's work leaves for the status host.
///
/// A reading older than ten minutes is dropped rather than shown: an outage the page has since
/// closed is worse news than none.
public final class ProviderStatusDesk: @unchecked Sendable {
    public static let shared = ProviderStatusDesk()
    public static let didChange = Notification.Name("tailscode.providerStatus.didChange")
    static let refreshEvery: TimeInterval = 120
    static let retryAfter: TimeInterval = 60
    static let goodFor: TimeInterval = 600

    /// Set by a selftest or a bench so the chrome reads the same everywhere; the demo world, which
    /// screenshots are taken in, is muted the same way, since a scripted chat has no provider.
    nonisolated(unsafe) public static var isMuted = false

    private let lock = NSLock()
    private let clock: @Sendable () -> Date
    private let fetch: @Sendable (URL) async -> Data?
    private var reports: [StatusPage: StatusReport] = [:]
    private var fetching: Set<StatusPage> = []
    private var lastAttempt: [StatusPage: Date] = [:]
    private var putAway: Set<String> = []

    public init(
        clock: @escaping @Sendable () -> Date = { Date() },
        fetch: @escaping @Sendable (URL) async -> Data? = ProviderStatusDesk.download
    ) {
        self.clock = clock
        self.fetch = fetch
        if let fixture = Self.fixture(now: clock()) { reports[fixture.page] = fixture }
    }

    public static let download: @Sendable (URL) async -> Data? = { url in
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }

    /// The outage a chat on `agent` sending with `selection` should hear about, asking the page
    /// again when the one held is due. Nil when nothing is wrong, nothing fresh is known, the chat
    /// sends through no company with a page, or the person put this very news away.
    public func outage(
        agent: AgentType?, selection: ModelSelection?, model: String?, includingPutAway: Bool = false
    ) -> ProviderOutage? {
        guard !(Self.isMuted || DemoMode.isActive) || Self.holdsFixture,
            let page = ProviderOutage.page(agent: agent, selection: selection, model: model)
        else { return nil }
        refreshIfDue(page)
        guard let report = fresh(page),
            let outage = ProviderOutage.read(report, agent: agent, model: selection?.modelID ?? model)
        else { return nil }
        if !includingPutAway, lock.withLock({ putAway.contains(outage.key) }) { return nil }
        return outage
    }

    /// Stops this news from being raised over chats until the page says something new about it.
    /// It stays on a desktop band, which is a line of facts rather than an interruption.
    public func putAway(_ outage: ProviderOutage) {
        lock.withLock { _ = putAway.insert(outage.key) }
        StoreNotice.post(Self.didChange)
    }

    public func isPutAway(_ outage: ProviderOutage) -> Bool {
        lock.withLock { putAway.contains(outage.key) }
    }

    func fresh(_ page: StatusPage) -> StatusReport? {
        let now = clock()
        return lock.withLock {
            guard let report = reports[page], Self.holdsFixture || now.timeIntervalSince(report.readAt) < Self.goodFor
            else {
                return nil
            }
            return report
        }
    }

    func refreshIfDue(_ page: StatusPage) {
        let now = clock()
        let due = lock.withLock { () -> Bool in
            guard !fetching.contains(page), !Self.holdsFixture else { return false }
            if let held = reports[page], now.timeIntervalSince(held.readAt) < Self.refreshEvery { return false }
            if let last = lastAttempt[page], now.timeIntervalSince(last) < Self.retryAfter { return false }
            fetching.insert(page)
            lastAttempt[page] = now
            return true
        }
        guard due else { return }
        Task.detached { [self] in
            let data = await fetch(page.summaryURL)
            let report = data.flatMap { StatusReport.read($0, page: page, readAt: clock()) }
            let changed = lock.withLock { () -> Bool in
                fetching.remove(page)
                guard let report else { return false }
                let before = reports[page]
                reports[page] = report
                return before?.components != report.components || before?.incidents != report.incidents
            }
            if changed { StoreNotice.post(Self.didChange) }
        }
    }

    /// A page a screenshot or a headless check can be drawn against, chosen by
    /// `TAILSCODE_PROVIDER_STATUS` (outage, degraded or maintenance); it never asks the network.
    nonisolated(unsafe) static var holdsFixture = false

    static func fixture(now: Date) -> StatusReport? {
        guard let kind = ProcessInfo.processInfo.environment["TAILSCODE_PROVIDER_STATUS"] else { return nil }
        let api = StatusReport.Component(id: "api", name: "Claude API (api.anthropic.com)", health: .operational)
        let code = StatusReport.Component(id: "code", name: "Claude Code", health: .operational)
        let web = StatusReport.Component(id: "web", name: "claude.ai", health: .operational)
        func with(_ component: StatusReport.Component, _ health: ComponentHealth) -> StatusReport.Component {
            .init(id: component.id, name: component.name, health: health)
        }
        let incident: StatusReport.Incident
        let components: [StatusReport.Component]
        switch kind {
        case "degraded":
            components = [with(api, .degraded), with(code, .degraded), web]
            incident = .init(
                id: "fixture-degraded", name: "Elevated latency for Claude Opus 5.5", impact: "minor",
                phase: "identified", startedAt: now.addingTimeInterval(-38 * 60),
                link: StatusPage.anthropic.pageURL, componentIDs: ["api", "code"],
                updates: [
                    .init(
                        phase: "identified",
                        body: "We have identified the cause of slower responses on Claude Opus 5.5 and are rolling out a fix.",
                        at: now.addingTimeInterval(-6 * 60)),
                    .init(
                        phase: "investigating", body: "We are investigating elevated latency on Claude Opus 5.5.",
                        at: now.addingTimeInterval(-38 * 60)),
                ], isMaintenance: false)
        case "maintenance":
            components = [with(api, .maintenance), code, web]
            incident = .init(
                id: "fixture-maintenance", name: "Scheduled maintenance of the Claude API", impact: "none",
                phase: "in_progress", startedAt: now.addingTimeInterval(-12 * 60),
                link: StatusPage.anthropic.pageURL, componentIDs: ["api"],
                updates: [
                    .init(
                        phase: "in_progress", body: "Scheduled maintenance is under way. Requests may briefly fail and be retried.",
                        at: now.addingTimeInterval(-12 * 60))
                ], isMaintenance: true)
        default:
            components = [with(api, .partialOutage), with(code, .majorOutage), with(web, .partialOutage)]
            incident = .init(
                id: "fixture-outage", name: "Elevated errors on Claude Code and the Claude API", impact: "major",
                phase: "investigating", startedAt: now.addingTimeInterval(-21 * 60),
                link: StatusPage.anthropic.pageURL, componentIDs: ["api", "code", "web"],
                updates: [
                    .init(
                        phase: "monitoring",
                        body: "A fix has been deployed and error rates are falling. We are monitoring for full recovery.",
                        at: now.addingTimeInterval(-3 * 60)),
                    .init(
                        phase: "identified", body: "The issue has been identified and a fix is being implemented.",
                        at: now.addingTimeInterval(-11 * 60)),
                    .init(
                        phase: "investigating",
                        body: "We are investigating elevated error rates across Claude Code and the Claude API.",
                        at: now.addingTimeInterval(-21 * 60)),
                ], isMaintenance: false)
        }
        holdsFixture = true
        return StatusReport(page: .anthropic, components: components, incidents: [incident], readAt: now)
    }
}
