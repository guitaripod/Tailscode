import CodingAgentKit
import Foundation
import Synchronization

/// One server's catalog folded as far as the catalog alone can decide it: which rows are one
/// model, what that model is called, which house it stands under and the order its doors lead in
/// before anybody has a preference.
///
/// This is nearly all of what folding costs (breaking every name and id into words, about 50 ms
/// for the two thousand models of nine servers on a desktop, more than twice that on an older
/// phone), and none of it depends on the chat, the person or which server is in hand. So it is
/// read once per catalog, and ``ModelChooser/fold(source:preferred:remembered:)`` only puts the
/// door this chat and this person mean first and says which server a row is on.
struct CatalogShelf: Sendable {
    struct Place: Sendable {
        let key: String
        let first: ModelInfo
        let name: String
        /// The doors in catalog order, which a preference is applied to.
        let offers: [ModelOffer]
        /// The doors in the order they lead in when nobody has reached for any of them.
        let led: [ModelOffer]
        let standing: Standing
    }

    /// The heading a place is listed under, short of whether the chat in hand is with that agent.
    enum Standing: Sendable {
        case house(ModelFamily)
        case agent(id: String, name: String, house: ModelFamily?, standing: Int)

        func family(leads: Bool) -> ModelFamily {
            switch self {
            case .house(let family): return family
            case .agent(let id, let name, let house, let standing):
                guard let house else {
                    return .agent(id: id, name: name, leads: leads, standing: standing)
                }
                return .agent(id: id, name: name, house: house, leads: leads, standing: standing)
            }
        }
    }

    let places: [Place]
    /// The first place each door is in.
    let doors: [ModelSelection: Int]

    init(places: [Place]) {
        self.places = places
        var doors: [ModelSelection: Int] = [:]
        doors.reserveCapacity(places.count)
        for (index, place) in places.enumerated() {
            for offer in place.offers where doors[offer.selection] == nil {
                doors[offer.selection] = index
            }
        }
        self.doors = doors
    }
}

/// What a set of catalogs says together, whoever is asking: every model by its id, every name's
/// place in the alphabet, and the agents that reach their models through more than one gate.
struct FleetFacts: Sendable {
    let index: ModelCatalogIndex
    let alphabet: [String: Int]
    let gatedAgents: Set<String>
}

/// The shelves already read, kept while the catalogs they were read from are still being asked
/// about. A catalog that changed is a different key, so nothing here is ever stale; the ones
/// asked for longest ago go first.
final class CatalogShelves: Sendable {
    static let shared = CatalogShelves()

    /// More servers than a person has, so a fleet never pushes itself out.
    static let capacity = 24
    /// A desk holds a chat on each of a few servers, each putting another catalog first.
    static let fleetCapacity = 12

    private let shelves = Mutex<[(models: [ModelInfo], shelf: CatalogShelf)]>([])
    private let fleets = Mutex<[(catalogs: [[ModelInfo]], facts: FleetFacts)]>([])

    var count: Int { shelves.withLock { $0.count } }

    func shelf(for models: [ModelInfo]) -> CatalogShelf {
        if let kept = shelves.withLock({ Self.take(from: &$0) { $0.models == models } }) {
            return kept.shelf
        }
        let made = ModelChooser.shelve(models)
        shelves.withLock { Self.keep((models, made), in: &$0, limit: Self.capacity) { $0.models == models } }
        return made
    }

    func facts(for sources: [ModelSource]) -> FleetFacts {
        let catalogs = sources.map(\.models)
        if let kept = fleets.withLock({ Self.take(from: &$0) { $0.catalogs == catalogs } }) {
            return kept.facts
        }
        let read = catalogs.map(shelf(for:))
        let made = FleetFacts(
            index: ModelCatalogIndex(catalogs.flatMap { $0 }),
            alphabet: ModelChooser.alphabet(of: read.flatMap { $0.places.map(\.name) }),
            gatedAgents: ModelChooser.gatedAgents(in: read.flatMap { $0.places.flatMap(\.offers) }))
        fleets.withLock {
            Self.keep((catalogs, made), in: &$0, limit: Self.fleetCapacity) { $0.catalogs == catalogs }
        }
        return made
    }

    /// The first entry that matches, moved to the front.
    private static func take<Entry>(from list: inout [Entry], where matches: (Entry) -> Bool) -> Entry? {
        guard let index = list.firstIndex(where: matches) else { return nil }
        let entry = list.remove(at: index)
        list.insert(entry, at: 0)
        return entry
    }

    private static func keep<Entry>(
        _ entry: Entry, in list: inout [Entry], limit: Int, replacing matches: (Entry) -> Bool
    ) {
        list.removeAll(where: matches)
        list.insert(entry, at: 0)
        if list.count > limit { list.removeLast(list.count - limit) }
    }
}
