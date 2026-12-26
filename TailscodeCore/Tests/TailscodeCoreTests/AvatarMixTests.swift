import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Avatars given one at a time")
struct AvatarMixTests {
    private static let looks = MarkLooks.mixed

    private func worn(by session: AgentSession) -> BrandMark? {
        guard let id = session.model else { return nil }
        return Self.looks.model(id: id, name: nil, providerID: nil, maker: BrandMark.maker(id: id))?.mark
    }

    @Test("the mix has something out of every pack, and no pack is worn whole")
    func aLittleOfEach() {
        let marks = Self.looks.models.compactMap(\.choice.mark)
        #expect(marks.contains { $0.pack == nil })
        #expect(Set(marks.compactMap(\.pack)) == Set(AvatarPack.allCases) && Self.looks.pack == nil)
        #expect(marks.count == Self.looks.models.count && Self.looks.houses.isEmpty)
    }

    @Test("the demo's lists show every set and the app's own cast beside each other")
    func demoWorld() async throws {
        let sessions = try await DemoWorld.claude.listSessions() + DemoWorld.openCode.listSessions()
        let marks = sessions.compactMap(worn)
        #expect(Set(marks.compactMap(\.pack)) == Set(AvatarPack.allCases))
        #expect(marks.contains { $0.pack == nil })
        #expect(Set(marks.prefix(4)).count >= 3)
    }

    @Test("a store's picture of the page opens on models nobody makes, with every set among them")
    func storePicture() throws {
        let first = try #require(MarkLooks.staged("local")).models.suffix(MarkLooks.mixedLocal.models.count - Self.looks.models.count)
        let marks = first.compactMap(\.choice.mark)
        #expect(first.count >= 12 && Set(marks).count == marks.count)
        #expect(Set(marks.compactMap(\.pack)) == Set(AvatarPack.allCases) && marks.contains { $0.pack == nil })
        #expect(first.allSatisfy { BrandMark.maker(id: $0.id, name: $0.name) == nil })
    }

    @Test("the demo is dressed in the mix, a person's own choices stand in it, and the real world is left alone")
    func demoRule() {
        var own = MarkLooks.automatic
        own.set(MarkChoice(mark: .jadeKing), for: .house(.gemini))
        #expect(MarkLookStore.demoLooks(over: .automatic, isDemo: true) == .mixed)
        #expect(MarkLookStore.demoLooks(over: own, isDemo: true) == own)
        #expect(MarkLookStore.demoLooks(over: own, isDemo: false) == nil)
    }

    @Test("what a person gave is listed newest first, under the names their servers use, with what they dressed besides a model last")
    func given() throws {
        let models = [
            ModelInfo(id: "claude-opus-5-6", name: "Opus 5.6", providerID: "anthropic"),
            ModelInfo(id: "bolt", name: "Bolt", providerID: "llama-server"),
        ]
        let catalog = MarkCatalog(models: models, agents: [.claudeCode], looks: .automatic)
        #expect(catalog.given(in: .automatic) == nil)
        var looks = MarkLooks.automatic
        looks.pack = .lanterns
        #expect(catalog.given(in: looks) == nil)
        looks.set(MarkChoice(mark: .ivoryQueen), for: .model(id: "claude-opus-5-6", name: "opus", maker: nil))
        looks.set(MarkChoice(mark: .fernOwl), for: .model(id: "gone", name: "Gone", maker: nil))
        looks.set(MarkChoice(mark: .starRedKnight), for: .model(id: "bolt", name: "Bolt", maker: nil))
        looks.set(MarkChoice(mark: .roseKoi), for: .house(.gemini))
        let section = try #require(catalog.given(in: looks))
        #expect(section.id == MarkCatalog.givenID)
        #expect(section.subjects.map(\.title) == ["Bolt", "Gone", "Opus 5.6", BrandMark.gemini.company])
        looks.set(MarkChoice(), for: .model(id: "bolt", name: "Bolt", maker: nil))
        #expect(catalog.given(in: looks)?.subjects.count == 3)
    }
}
