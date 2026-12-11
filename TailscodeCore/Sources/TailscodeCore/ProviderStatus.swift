import Foundation

/// A provider's public status page, the Atlassian Statuspage kind both Anthropic and OpenAI run.
/// Each answers `/api/v2/summary.json` with every component's state and every incident still open,
/// which is all a chat needs to tell "the agent broke" from "the model's company is down".
public enum StatusPage: String, Sendable, Hashable, CaseIterable, Codable {
    case anthropic
    case openai

    public var summaryURL: URL {
        switch self {
        case .anthropic: return URL(string: "https://status.claude.com/api/v2/summary.json")!
        case .openai: return URL(string: "https://status.openai.com/api/v2/summary.json")!
        }
    }

    /// The page a person reads, opened when they want more than the app can say.
    public var pageURL: URL {
        switch self {
        case .anthropic: return URL(string: "https://status.claude.com")!
        case .openai: return URL(string: "https://status.openai.com")!
        }
    }

    public var company: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openai: return "OpenAI"
        }
    }

    /// The page's host, said where a link is offered so the reader knows where it goes.
    public var host: String { pageURL.host ?? pageURL.absoluteString }
}

/// How bad one component is, in the page's own five words, ordered so the worst wins.
public enum ComponentHealth: Int, Sendable, Hashable, Comparable, Codable {
    case operational
    case maintenance
    case degraded
    case partialOutage
    case majorOutage

    init(statuspage raw: String) {
        switch raw {
        case "degraded_performance": self = .degraded
        case "partial_outage": self = .partialOutage
        case "major_outage": self = .majorOutage
        case "under_maintenance": self = .maintenance
        default: self = .operational
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    public var words: String {
        switch self {
        case .operational: return Localized.text("Operational")
        case .maintenance: return Localized.text("Under maintenance")
        case .degraded: return Localized.text("Degraded performance")
        case .partialOutage: return Localized.text("Partial outage")
        case .majorOutage: return Localized.text("Major outage")
        }
    }

    public var tone: StatusTone {
        switch self {
        case .operational: return .fine
        case .maintenance: return .quiet
        case .degraded: return .attention
        case .partialOutage, .majorOutage: return .danger
        }
    }
}

/// The three colours an outage can wear, plus the one for a component that is fine. A client maps
/// them onto its own palette; nothing here names a colour.
public enum StatusTone: Int, Sendable, Hashable, Comparable {
    case fine
    case quiet
    case attention
    case danger

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// One status page read at one moment: its components and the incidents and maintenance still open.
public struct StatusReport: Sendable, Hashable {
    public struct Component: Sendable, Hashable {
        public let id: String
        public let name: String
        public let health: ComponentHealth
    }

    public struct Update: Sendable, Hashable {
        public let phase: String
        public let body: String
        public let at: Date
    }

    public struct Incident: Sendable, Hashable {
        public let id: String
        public let name: String
        /// minor, major or critical as the page states it; maintenance reads as none.
        public let impact: String
        public let phase: String
        public let startedAt: Date
        public let link: URL?
        public let componentIDs: [String]
        /// Newest first.
        public let updates: [Update]
        public let isMaintenance: Bool

        public var updatedAt: Date { updates.first?.at ?? startedAt }
    }

    public let page: StatusPage
    public let components: [Component]
    public let incidents: [Incident]
    public let readAt: Date

    public init(page: StatusPage, components: [Component], incidents: [Incident], readAt: Date) {
        self.page = page
        self.components = components
        self.incidents = incidents
        self.readAt = readAt
    }

    /// The page's summary document read, or nil for anything that is not one. Group headers are
    /// left out: a group's state is only its members' worst, and its name names nothing a chat runs on.
    public static func read(_ data: Data, page: StatusPage, readAt: Date) -> StatusReport? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rawComponents = root["components"] as? [[String: Any]]
        else { return nil }
        let components = rawComponents.compactMap { raw -> Component? in
            guard (raw["group"] as? Bool) != true, let id = raw["id"] as? String,
                let name = raw["name"] as? String
            else { return nil }
            return Component(
                id: id, name: name, health: ComponentHealth(statuspage: raw["status"] as? String ?? ""))
        }
        let dates = Dates()
        let open = (root["incidents"] as? [[String: Any]] ?? []).compactMap {
            incident($0, maintenance: false, dates: dates)
        }
        let maintenance = (root["scheduled_maintenances"] as? [[String: Any]] ?? [])
            .filter { ($0["status"] as? String) == "in_progress" || ($0["status"] as? String) == "verifying" }
            .compactMap { incident($0, maintenance: true, dates: dates) }
        return StatusReport(
            page: page, components: components,
            incidents: (open + maintenance).filter { $0.phase != "resolved" && $0.phase != "completed" },
            readAt: readAt)
    }

    private static func incident(_ raw: [String: Any], maintenance: Bool, dates: Dates) -> Incident? {
        guard let id = raw["id"] as? String, let name = raw["name"] as? String else { return nil }
        let updates = (raw["incident_updates"] as? [[String: Any]] ?? []).compactMap { update -> Update? in
            guard let body = update["body"] as? String,
                let at = dates.read(update["display_at"]) ?? dates.read(update["created_at"])
            else { return nil }
            return Update(phase: update["status"] as? String ?? "", body: body, at: at)
        }
        .sorted { $0.at > $1.at }
        let started = dates.read(raw["started_at"]) ?? dates.read(raw["created_at"]) ?? updates.last?.at ?? Date()
        let componentIDs = (raw["components"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }
        return Incident(
            id: id, name: name, impact: raw["impact"] as? String ?? "none",
            phase: raw["status"] as? String ?? "", startedAt: started,
            link: (raw["shortlink"] as? String).flatMap(URL.init(string:)),
            componentIDs: componentIDs, updates: updates, isMaintenance: maintenance)
    }

    /// The page's timestamps, with and without fractions of a second. Made once per read, because
    /// a formatter shared between two pages read at once is not safe on every platform.
    private struct Dates {
        let withFraction: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()
        let plain = ISO8601DateFormatter()

        func read(_ value: Any?) -> Date? {
            guard let text = value as? String else { return nil }
            return withFraction.date(from: text) ?? plain.date(from: text)
        }
    }
}
