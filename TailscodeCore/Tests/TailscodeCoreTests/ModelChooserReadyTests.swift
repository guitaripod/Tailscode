import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("A model list made ahead of the press is the list the press would have made")
struct ModelChooserReadyTests {
    private static func catalog(_ server: Int, seed: Int = 0) -> [ModelInfo] {
        let houses = ["claude-opus", "claude-sonnet", "gpt", "grok", "deepseek", "kimi-k", "qwen", "glm"]
        let doors = ["anthropic", "openrouter", "opencode-go", "opencode", "xai", "deepseek"]
        return (0..<60).map { index in
            let mixed = (index * 7 + server * 13 + seed * 31) % 480
            let house = houses[mixed % houses.count]
            let door = doors[(mixed / 8) % doors.count]
            let version = 3 + (mixed / 48) % 4
            return ModelInfo(
                id: door == "openrouter" ? "lab/\(house)-\(version)" : "\(house)-\(version)",
                name: "\(house.replacingOccurrences(of: "-", with: " ").capitalized) \(version)",
                providerID: door)
        }
    }

    private static func fleet(current: Int = 0) -> [ModelSource] {
        (0..<4).map { server in
            ModelSource(
                profileID: "server-\(server)", name: "server \(server)", backend: .openCode,
                models: catalog(server), isCurrent: server == current, allowsServerDefault: true,
                acceptsAnyModelID: false)
        }
    }

    private static func ask(
        selected: ModelSelection? = nil, recents: [ModelSelection] = [], quotas: [UsageQuota] = [],
        sources: [ModelSource] = fleet(), looks: MarkLooks = .automatic
    ) -> ModelChooserAsk {
        ModelChooserAsk(
            sources: sources, selected: selected, recents: recents, favorites: [], quotas: quotas, pins: [],
            looks: looks)
    }

    private static func quota(_ fraction: Double, resets: Date?) -> UsageQuota {
        UsageQuota(
            providerName: "Claude", subtitle: "", source: "api", live: true,
            gauges: [
                UsageQuota.Gauge(
                    key: "weekly", label: "Weekly", fraction: fraction, resetsAt: resets,
                    trustedReset: true)
            ], details: [])
    }

    @Test("A row found by its door is the row the whole fold gives, whatever the chat prefers")
    func oneRowIsTheFoldsRow() {
        for source in Self.fleet() {
            for model in source.models {
                let selection = ModelSelection(providerID: model.providerID ?? "", modelID: model.id)
                for preferred in [nil, selection] {
                    let whole = ModelChooser.fold(source: source, preferred: preferred)
                    let found = ModelChooser.candidate(carrying: selection, on: source, preferred: preferred)
                    #expect(found == whole.first { $0.carries(selection) })
                }
            }
        }
    }

    @Test("The door in hand leads its row, then the doors reached for, the latest first")
    func preferenceStillLeads() throws {
        let source = Self.fleet()[0]
        let row = try #require(ModelChooser.fold(source: source).max { $0.offers.count < $1.offers.count })
        #expect(row.offers.count > 1)
        for offer in row.offers {
            let held = ModelChooser.fold(source: source, preferred: offer.selection).first { $0.id == row.id }
            #expect(held?.primary.selection == offer.selection)
            #expect(Set(held?.offers.map(\.selection) ?? []) == Set(row.offers.map(\.selection)))
        }
        let reached = Array(row.offers.map(\.selection).reversed())
        let kept = ModelChooser.fold(source: source, remembered: reached).first { $0.id == row.id }
        #expect(kept?.offers.map(\.selection) == reached)
    }

    @Test("A catalog is read once, and one that changed is read again")
    func shelvesAreKeyedByTheCatalog() {
        let shelves = CatalogShelves()
        let models = Self.catalog(1)
        #expect(shelves.shelf(for: models).places.count == shelves.shelf(for: models).places.count)
        let grown = models + [ModelInfo(id: "novel-1", name: "Novel 1", providerID: "lab")]
        let selection = ModelSelection(providerID: "lab", modelID: "novel-1")
        #expect(shelves.shelf(for: models).doors[selection] == nil)
        #expect(shelves.shelf(for: grown).doors[selection] != nil)
        for seed in 0..<(CatalogShelves.capacity + 6) { _ = shelves.shelf(for: Self.catalog(2, seed: seed)) }
        #expect(shelves.count <= CatalogShelves.capacity)
    }

    @Test("A list made ahead is handed out for the same ask and never for another")
    func readyListIsTheSameList() {
        let shelf = ModelChooserShelf()
        let ask = Self.ask()
        #expect(!shelf.isReady(ask))
        shelf.prepare(ask)
        #expect(shelf.isReady(ask))
        #expect(shelf.take(ask) == ask.chooser())
        let selection = ModelSelection(providerID: "anthropic", modelID: Self.catalog(0)[0].id)
        for other in [
            Self.ask(selected: selection), Self.ask(recents: [selection]), Self.ask(sources: Self.fleet(current: 2)),
        ] {
            #expect(!shelf.isReady(other))
            #expect(shelf.take(other) == other.chooser())
        }
    }

    @Test("A list drawn before an icon was chosen is drawn again, its week with it")
    func anotherIconIsAnotherList() {
        let shelf = ModelChooserShelf()
        var looks = MarkLooks.automatic
        looks.set(MarkChoice(mark: .hermes), for: .house(.claude))
        let before = Self.ask(), after = Self.ask(looks: looks)
        shelf.prepare(before)
        #expect(!shelf.isReady(after))
        #expect(!before.readsTheWeek(as: after))
        #expect(after.readsTheWeek(as: Self.ask(looks: looks)))
    }

    @Test("A gauge that moves short of its wall leaves the list ready, and a wall that lands does not")
    func onlyWallsAreCarried() {
        let shelf = ModelChooserShelf()
        let later = Date().addingTimeInterval(3600)
        shelf.prepare(Self.ask(quotas: [Self.quota(0.41, resets: later)]))
        #expect(shelf.isReady(Self.ask(quotas: [Self.quota(0.42, resets: later)])))
        #expect(!shelf.isReady(Self.ask(quotas: [Self.quota(1, resets: later)])))
        #expect(shelf.isReady(Self.ask(quotas: [Self.quota(1, resets: Date().addingTimeInterval(-60))])))
    }

    @Test("The walls a list wears are read from every quota or from the used-up ones alike")
    func wallsReadTheSame() {
        let later = Date().addingTimeInterval(3600)
        let quotas = [Self.quota(0.4, resets: later), Self.quota(1, resets: later)]
        let whole = ModelChooser(sources: Self.fleet(), selected: nil, recents: [], favorites: [], quotas: quotas, pins: [])
        #expect(!whole.walls.isEmpty)
        #expect(Self.ask(quotas: quotas).chooser().walls == whole.walls)
    }

    @Test("A list made an hour ago is made again, and the shelf holds a few")
    func readyListsAge() {
        let clock = Moment()
        let shelf = ModelChooserShelf(clock: { clock.now })
        let ask = Self.ask()
        shelf.prepare(ask)
        clock.advance(ModelChooserShelf.goodFor - 1)
        #expect(shelf.isReady(ask))
        clock.advance(2)
        #expect(!shelf.isReady(ask))
        shelf.prepare(ask)
        for current in 0..<4 { shelf.prepare(Self.ask(sources: Self.fleet(current: current))) }
        shelf.prepare(Self.ask(recents: [ModelSelection(providerID: "xai", modelID: "grok-4")]))
        #expect(shelf.count <= ModelChooserShelf.capacity)
        shelf.empty()
        #expect(shelf.count == 0)
    }

    private final class Moment: @unchecked Sendable {
        private let lock = NSLock()
        private var at = Date()
        var now: Date { lock.withLock { at } }
        func advance(_ seconds: TimeInterval) { lock.withLock { at.addTimeInterval(seconds) } }
    }
}
