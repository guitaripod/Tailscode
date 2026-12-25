import CodingAgentKit
import Foundation

/// One model a service gives away at this moment: nothing for what is sent, nothing for what comes
/// back. Read from the service's own public price list and from nowhere else, so a plan that has
/// already been paid for, a router that bills for whatever it picks and a catalog that knows no
/// price are never called free.
public struct FreeModel: Sendable, Hashable, Codable {
    /// The services that publish their prices to anyone who asks.
    public enum Service: String, Sendable, Codable, CaseIterable {
        case openRouter = "openrouter"
        /// OpenCode Zen, whose free models opencode runs with no account and no key.
        case zen = "opencode"

        public var title: String {
            switch self {
            case .openRouter: return "OpenRouter"
            case .zen: return "OpenCode Zen"
            }
        }

        /// The service behind a provider id, whichever agent spells it.
        static func of(_ providerID: String) -> Service? {
            switch providerID.lowercased() {
            case "openrouter": return .openRouter
            case "opencode", "opencode-zen", "zen": return .zen
            default: return nil
            }
        }
    }

    public let service: Service
    public let id: String
    public let name: String
    /// The key of the facts OpenRouter has about it, and what tells it from another free model.
    public let key: String
    public let contextLength: Int?
    public let expires: Date?
    public let readAt: Date

    public init(
        service: Service, id: String, name: String, key: String, contextLength: Int? = nil,
        expires: Date? = nil, readAt: Date
    ) {
        self.service = service
        self.id = id
        self.name = name
        self.key = key
        self.contextLength = contextLength
        self.expires = expires
        self.readAt = readAt
    }

    /// Past this a price list is too old to promise anybody that a model is still free.
    static let goodFor: TimeInterval = 3 * 86_400

    var route: String { Self.route(service, id) }

    static func route(_ service: Service, _ id: String) -> String { service.rawValue + "|" + id.lowercased() }

    func stands(now: Date) -> Bool {
        now.timeIntervalSince(readAt) < Self.goodFor && expires.map { $0 > now } ?? true
    }

    /// OpenRouter's free models an agent can work with: priced at zero both ways, answering in
    /// words and nothing else, and able to call tools. Its own routers and its aliases for the
    /// newest of a line are not models.
    static func openRouter(_ item: [String: Any], now: Date) -> FreeModel? {
        guard let id = item["id"] as? String, let key = ModelIntel.key(for: id),
            let pricing = item["pricing"] as? [String: Any],
            ModelIntelBook.number(pricing["prompt"]) == 0, ModelIntelBook.number(pricing["completion"]) == 0,
            (item["supported_parameters"] as? [String])?.contains("tools") == true
        else { return nil }
        let answers = (item["architecture"] as? [String: Any])?["output_modalities"] as? [String]
        guard answers ?? ["text"] == ["text"] else { return nil }
        return FreeModel(
            service: .openRouter, id: id, name: plain(item["name"] as? String ?? id), key: key,
            contextLength: ModelIntelBook.number(item["context_length"]).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil },
            expires: (item["expiration_date"] as? String).flatMap(ModelIntelBook.day), readAt: now)
    }

    /// OpenCode Zen's free models by the same rule, read from its model list. Nil when what came
    /// back is not that list, so a failed read is told from a service that gives nothing away.
    static func zen(_ data: Data, knowing entries: [String: ModelIntel], now: Date) -> [FreeModel]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let list = root["data"] as? [[String: Any]], !list.isEmpty
        else { return nil }
        return list.compactMap { item in
            let cost = (item["cost"] as? [String: Any])?["text"] as? [String: Any]
            let tools = (item["capabilities"] as? [String: Any])?["tools"] as? [String: Any]
            guard let id = item["id"] as? String,
                ModelIntelBook.number((cost?["input"] as? [String: Any])?["price"]) == 0,
                ModelIntelBook.number((cost?["output"] as? [String: Any])?["price"]) == 0,
                tools?["supported"] as? Bool == true
            else { return nil }
            let name = plain(item["name"] as? String ?? id)
            guard let key = key(id: id, name: name, knowing: entries) else { return nil }
            let limit = item["limit"] as? [String: Any]
            return FreeModel(
                service: .zen, id: id, name: name, key: key,
                contextLength: ModelIntelBook.number(limit?["context"]).map { Int($0) }.flatMap { $0 > 0 ? $0 : nil },
                readAt: now)
        }
    }

    /// Zen keeps an id while the model behind it moves on (`hy4-flash-free` answers as Hy4.1 flash),
    /// so where the name and the id say different releases the name is believed, and the older
    /// release's scores are never worn by the newer one.
    static func key(id: String, name: String, knowing entries: [String: ModelIntel]) -> String? {
        let byID = ModelIntel.key(for: id)
        guard let byName = ModelIntel.key(for: name.replacingOccurrences(of: "/", with: " ")) else { return byID }
        guard entries[byName] == nil, let byID else { return byName }
        let named = byName.split(separator: "|").dropFirst().first
        let filed = byID.split(separator: "|").dropFirst().first
        return named == nil || named == filed ? byID : byName
    }

    /// A listed name without its maker and without the word that says what the list already says.
    static func plain(_ name: String) -> String {
        var words = name.range(of: ": ").map { String(name[$0.upperBound...]) } ?? name
        for ending in ["(free)", " free"] where words.lowercased().hasSuffix(ending) {
            words = String(words.dropLast(ending.count))
        }
        let trimmed = words.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? name : trimmed
    }
}

extension ModelIntelBook {
    /// The free model a request sent through this offer would run, when the services' lists still say so.
    func freeModel(for offer: ModelOffer, now: Date) -> FreeModel? {
        guard let free, !offer.isLocal, let service = FreeModel.Service.of(offer.gate?.id ?? offer.providerID)
        else { return nil }
        return free[FreeModel.route(service, ModelGate.bareID(offer.model))].flatMap { $0.stands(now: now) ? $0 : nil }
    }

    /// Everything given away right now, best first, one per model.
    func freeModels(now: Date) -> [FreeModel] {
        var seen = Set<String>()
        return (free ?? [:]).values.filter { $0.stands(now: now) }
            .sorted { lhs, rhs in
                let (left, right) = (ModelStanding(entries[lhs.key]), ModelStanding(entries[rhs.key]))
                if left != right { return left > right }
                if lhs.key != rhs.key { return lhs.key < rhs.key }
                return lhs.service == .zen && rhs.service != .zen
            }
            .filter { seen.insert($0.key).inserted }
    }
}

/// Where a model stands among others a person might try: by how well it does a coding agent's
/// work, else by general intelligence where nobody has measured that, both on Artificial
/// Analysis's scale; the unmeasured after the measured, the ones people use most first.
struct ModelStanding: Comparable, Sendable {
    let score: Int?
    let tokens: Double
    let released: Date

    init(_ intel: ModelIntel?) {
        score = intel?.codingAgent ?? intel?.intelligence
        tokens = intel?.weekTokens ?? 0
        released = intel?.released ?? .distantPast
    }

    static func < (lhs: ModelStanding, rhs: ModelStanding) -> Bool {
        if lhs.score != rhs.score { return (lhs.score ?? -1) < (rhs.score ?? -1) }
        if lhs.tokens != rhs.tokens { return lhs.tokens < rhs.tokens }
        return lhs.released < rhs.released
    }
}
