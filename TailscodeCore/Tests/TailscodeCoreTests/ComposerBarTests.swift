import Foundation
import Testing

@testable import TailscodeCore

@Suite("The bar over a message box is the person's")
struct ComposerBarTests {
    private func defaults() -> UserDefaults { UserDefaults(suiteName: "bar.\(UUID().uuidString)")! }

    @Test("Untouched, a chat's bar is what it always was and Home's is empty")
    func standardBars() {
        let store = defaults()
        #expect(ComposerBarStore.bar(on: .chat, in: store).items.map(\.id) == [
            "preview", "agents", "background", "goal", "context", "wall", "cache", "spend", "git", "chapters",
        ])
        #expect(ComposerBarStore.bar(on: .home, in: store).items.isEmpty)
    }

    @Test("What was added, moved, dressed and taken off is there again, and a reading taken off stays off")
    func survivesAStore() {
        let store = defaults()
        let words = BarItem(words: "put on tf", sends: false)
        ComposerBarStore.update(.chat, in: store) {
            $0.remove("cache")
            $0.add(BarItem(.terminal))
            $0.add(words)
            $0.order([words.id, "context", "terminal"])
            $0.change("terminal") { $0.isIcon = true }
        }
        let bar = ComposerBarStore.bar(on: .chat, in: store)
        #expect(!bar.holds(.cache))
        #expect(bar.items.filter { [words.id, "context", "terminal"].contains($0.id) }.map(\.id) == [words.id, "context", "terminal"])
        #expect(bar.items.first { $0.id == "terminal" }?.isIcon == true)
        ComposerBarStore.reset(.chat, in: store)
        #expect(ComposerBarStore.bar(on: .chat, in: store) == ComposerBar(on: .chat))
    }

    @Test("A button of a later version is kept and not shown, a reading this one gained comes by itself")
    func readsOtherVersions() throws {
        let store = defaults()
        let stored = #"{"items":[{"id":"hologram"},{"id":"git"},{"id":"git"}],"removed":["context"]}"#
        store.set(Data(stored.utf8), forKey: ComposerBarStore.key(.chat))
        let bar = ComposerBarStore.bar(on: .chat, in: store)
        #expect(bar.items.prefix(2).map(\.id) == ["hologram", "git"])
        #expect(bar.items.filter { $0.id == "git" }.count == 1)
        #expect(bar.shown(on: .chat).first?.id == "git")
        #expect(bar.holds(.agents) && !bar.holds(.context))
    }

    @Test("However a bar is changed, nothing is in it twice, nothing is lost and it never grows past its limit")
    func holdsUnderAnyWalk() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<200 {
            var bar = ComposerBar(on: .chat)
            for _ in 0..<60 {
                switch Int.random(in: 0..<4, using: &generator) {
                case 0: bar.add(BarItem(BarButton.allCases.randomElement(using: &generator)!))
                case 1: bar.add(BarItem(words: "say it", sends: true))
                case 2: if let one = bar.items.randomElement(using: &generator) { bar.remove(one.id) }
                default:
                    let before = Set(bar.items)
                    let some = bar.items.shuffled(using: &generator).prefix(5).map(\.id)
                    bar.order(some)
                    #expect(Set(bar.items) == before)
                    #expect(bar.items.map(\.id).filter(some.contains) == some)
                }
                #expect(Set(bar.items.map(\.id)).count == bar.items.count && bar.items.count <= ComposerBar.limit)
            }
        }
    }

    @Test("Every button has a name, a mark and a place to stand")
    func everyButtonIsWhole() {
        for button in BarButton.allCases {
            #expect(!button.title.isEmpty && !button.symbol.isEmpty && !button.surfaces.isEmpty, "\(button)")
        }
        let laid = BarSurface.allCases.flatMap { surface in
            BarButton.Group.allCases.flatMap { BarButton.offered(on: surface, in: $0) }
        }
        #expect(Set(laid) == Set(BarButton.allCases))
    }

    @Test("A habit is three of the same, however it is written, and never a command or a sentence")
    func learnsHabits() {
        let store = defaults()
        for words in ["put on tf", "Put on TF.", "put on tf "] { OftenSaid.note(words, in: store) }
        for _ in 0..<5 {
            OftenSaid.note("/compact", in: store)
            OftenSaid.note("status?", in: store)
            OftenSaid.note("this is a sentence longer than a habit", in: store)
        }
        OftenSaid.note("show me", in: store)
        var bar = ComposerBar(on: .chat)
        #expect(OftenSaid.offers(beside: bar, in: store) == ["put on tf"])
        #expect(OftenSaid.offers(beside: bar, at: Date() + 61 * 86_400, in: store).isEmpty)
        bar.add(BarItem(words: "Put on TF", sends: true))
        #expect(OftenSaid.offers(beside: bar, in: store).isEmpty)
        for index in 0..<100 { OftenSaid.note("words \(index)", in: store) }
        let kept = store.data(forKey: OftenSaid.key).flatMap { try? JSONDecoder().decode([OftenSaid.Entry].self, from: $0) }
        #expect(kept?.count == OftenSaid.limit)
    }
}
