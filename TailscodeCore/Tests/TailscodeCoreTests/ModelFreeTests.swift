import CodingAgentKit
import Foundation
import Testing
@testable import TailscodeCore

@Suite("Free models")
struct ModelFreeTests {
    let now = Date()

    func json(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }

    func listing(
        _ id: String, _ name: String, price: String = "0", tools: Bool = true, answers: [String] = ["text"],
        coding: Int? = nil, index: Int? = nil, expires: String? = nil
    ) -> [String: Any] {
        var item: [String: Any] = [
            "id": id, "name": name, "context_length": 1_048_576, "created": 1_796_000_000,
            "pricing": ["prompt": price, "completion": price],
            "architecture": ["output_modalities": answers],
            "supported_parameters": tools ? ["tools", "max_tokens"] : ["max_tokens"],
        ]
        var scores: [String: Any] = [:]
        if let coding { scores["coding_agent_index"] = coding }
        if let index { scores["intelligence_index"] = index }
        item["benchmarks"] = ["artificial_analysis": scores]
        if let expires { item["expiration_date"] = expires }
        return item
    }

    func gift(_ id: String, _ name: String, price: Double = 0, tools: Bool = true) -> [String: Any] {
        [
            "id": id, "name": name, "limit": ["context": 200_000],
            "cost": ["text": ["input": ["price": price], "output": ["price": price]]],
            "capabilities": ["tools": ["supported": tools]],
        ]
    }

    func book(now: Date? = nil) throws -> ModelIntelBook {
        let filler = (0..<12).map { listing("filler/model-\($0 + 1)", "Filler", price: "0.000001") }
        let models = try json([
            "data": filler + [
                listing("z-ai/glm-5.3", "Z.ai: GLM 5.3", price: "0.000002", coding: 40),
                listing("z-ai/glm-5.3:free", "Z.ai: GLM 5.3 (free)", coding: 40),
                listing("meta/muse-ember-1.1", "Meta: Muse Ember 1.1", price: "0.000001", coding: 46, index: 37),
                listing("nvidia/nemotron-3.5-super-vl", "NVIDIA: Nemotron 3.5 Super VL", price: "0.000001", index: 13),
                listing("nvidia/nemotron-3.5-super-vl:free", "NVIDIA: Nemotron 3.5 Super VL (free)", index: 13),
                listing("recursive/flint-v1.1:free", "Recursive: Flint 1.1 (free)"),
                listing("tencent/hy4-flash", "Tencent: Hy4 flash", price: "0.000001", index: 22),
                listing("tencent/hy4.1-flash", "Tencent: Hy4.1 flash", price: "0.000001"),
                listing("google/lyria-4", "Google: Lyria 4", answers: ["text", "audio"]),
                listing("small/mute-1:free", "Mute 1 (free)", tools: false),
                listing("gone/ended-1:free", "Ended 1 (free)", expires: "2020-01-01"),
                listing("openrouter/free", "Free Models Router"),
                listing("~recursive/flint-latest:free", "Flint Latest (free)"),
                listing("openrouter/auto", "Auto Router", price: "-1"),
            ]
        ])
        let zen = try json([
            "data": [
                gift("big-pickle", "Big Pickle"), gift("hy4-flash-free", "Hy4.1 flash Free"),
                gift("muse-ember-1.1-free", "Muse Ember 1.1 Free"), gift("flint-v1.1-free", "Flint 1.1 Free"),
                gift("jev-1.13-free", "Jev 1.13 Free", tools: false), gift("claude-opus-5", "Claude Opus 5", price: 5),
            ]
        ])
        return try #require(ModelIntelBook.read(models: models, rankings: nil, zen: zen, now: now ?? self.now))
    }

    func hosted(_ id: String, _ name: String) -> ModelInfo {
        ModelInfo(id: id, name: name, providerID: "opencode", agentName: "opencode")
    }

    var fleet: [ModelInfo] {
        [
            hosted("openrouter/z-ai/glm-5.3", "openrouter/GLM 5.3"),
            hosted("openrouter/z-ai/glm-5.3:free", "openrouter/GLM 5.3 (free)"),
            hosted("opencode-go/glm-5.3", "opencode-go/GLM 5.3"),
            hosted("opencode-go/iceman-contributor-free", "opencode-go/Iceman Contributor Free"),
            hosted("opencode/muse-ember-1.1-free", "opencode/Muse Ember 1.1 Free"),
            hosted("opencode/hy4-flash-free", "opencode/Hy4.1 flash Free"),
            hosted("openrouter/nvidia/nemotron-3.5-super-vl:free", "openrouter/Nemotron 3.5 Super VL (free)"),
            hosted("openrouter/openrouter/auto", "openrouter/Auto Router"),
        ]
    }

    func chooser(
        _ models: [ModelInfo]? = nil, book: ModelIntelBook?, reached: Set<ModelSelection> = [], others: [ModelSource] = []
    ) -> ModelChooser {
        ModelChooser(
            sources: [
                ModelSource(
                    profileID: "arch", name: "arch", backend: .claudeCode, models: models ?? fleet, isCurrent: true,
                    allowsServerDefault: false, acceptsAnyModelID: false)
            ] + others, selected: nil, recents: [], favorites: [], quotas: [], pins: [], intel: book, uses: [:],
            intelDesk: ModelIntelDesk(folder: nil), reached: reached)
    }

    func section(_ chooser: ModelChooser) -> ModelChooserSection? {
        chooser.sections.first { $0.id == ModelChooser.freeID }
    }

    @Test("Only a model priced at zero both ways, that talks and calls tools, is free")
    func readsOnlyWhatIsFree() throws {
        let free = try #require(try book().free)
        #expect(
            Set(free.keys) == [
                "openrouter|z-ai/glm-5.3:free", "openrouter|nvidia/nemotron-3.5-super-vl:free",
                "openrouter|recursive/flint-v1.1:free", "openrouter|gone/ended-1:free", "opencode|big-pickle",
                "opencode|hy4-flash-free", "opencode|muse-ember-1.1-free", "opencode|flint-v1.1-free",
            ])
        let names = try book().freeModels(now: now).map(\.name)
        #expect(names.prefix(3) == ["Muse Ember 1.1", "GLM 5.3", "Nemotron 3.5 Super VL"])
        #expect(!names.contains("Ended 1"))
        #expect(names.filter { $0 == "Flint 1.1" }.count == 1)
        #expect(try book().entries.values.contains { $0.name == "Flint 1.1" })
    }

    @Test("A name that has moved on from its id never wears the older release's score")
    func believesTheName() throws {
        let book = try book()
        let hy = try #require(book.free?["opencode|hy4-flash-free"])
        #expect(hy.key == ModelIntel.key(for: "hy4.1-flash"))
        #expect(book.entries[hy.key]?.intelligence == nil)
        var chooser = chooser(fleet + [hosted("opencode-go/hy4-flash", "opencode-go/Hy4.1 flash")], book: book)
        chooser.toggleSection(ModelChooser.freeID)
        let row = try #require(section(chooser)?.rows.first { $0.title.contains("Hy4") })
        #expect(row.title == "Hy4.1 flash")
        #expect(row.detail == "Not scored yet · 200.0k context · OpenCode Zen")
        #expect(FreeModel.key(id: "nemotron-3-ultra-free", name: "Nemotron 3 Ultra", knowing: [:]) != nil)
        #expect(FreeModel.plain("Google: Gemma 4 26B A4B  (free)") == "Gemma 4 26B A4B")
        #expect(FreeModel.plain("Free") == "Free")
    }

    @Test("The list shows the best few, opens onto all of them, and goes only through free doors")
    func sectionLeadsWithTheBest() throws {
        var chooser = chooser(book: try book())
        let shut = try #require(section(chooser))
        #expect(shut.rows.count == 3 && shut.count == 4 && shut.canCollapse && shut.isCollapsed)
        #expect(shut.rows.map(\.selection?.modelID) == [
            "opencode/muse-ember-1.1-free", "openrouter/z-ai/glm-5.3:free",
            "openrouter/nvidia/nemotron-3.5-super-vl:free",
        ])
        #expect(shut.rows[0].detail == "Coding 46 · index 37 · 200.0k context · OpenCode Zen")
        #expect(shut.rows[1].detail == "Coding 40 · 1.0M context · OpenRouter")
        let opened = chooser.toggleSection(ModelChooser.freeID)
        #expect(opened)
        let open = try #require(section(chooser))
        #expect(open.rows.count == 4 && !open.isCollapsed)
        #expect(open.rows[3].detail.hasPrefix("Not scored yet"))
        #expect(!open.rows.contains { $0.selection?.modelID.contains("iceman") == true })
        #expect(Set(chooser.rows.map(\.id)).count == chooser.rows.count)
    }

    @Test("Opening everything leaves the best few, and nothing offers to open them all")
    func foldingLeavesItAlone() throws {
        var chooser = chooser(book: try book())
        #expect(chooser.foldAction?.title.contains("1") != true)
        chooser.setAllCollapsed(true)
        chooser.setAllCollapsed(false)
        #expect(section(chooser)?.rows.count == 3)
    }

    @Test("A provider nobody has used is still where a free model is found")
    func unusedProvidersCount() throws {
        let reached: Set = [ModelSelection(providerID: "opencode", modelID: "opencode-go/glm-5.3")]
        let chooser = chooser(book: try book(), reached: reached)
        #expect(section(chooser)?.count == 4)
    }

    @Test("Searching for free is the free list, and free beside a name is the free way into it")
    func searches() throws {
        var chooser = chooser(book: try book())
        chooser.search("free")
        #expect(chooser.sections.first?.id == ModelChooser.freeID)
        #expect(chooser.sections.first?.rows.count == 4)
        #expect(chooser.sections.first?.canCollapse == false)
        chooser.search("glm free")
        #expect(chooser.rows.map(\.selection?.modelID) == ["openrouter/z-ai/glm-5.3:free"])
        chooser.search("iceman free")
        #expect(chooser.rows.first?.selection?.modelID == "opencode-go/iceman-contributor-free")
        chooser.search("glm")
        #expect(chooser.rows.first?.selection?.modelID != "openrouter/z-ai/glm-5.3:free")
    }

    @Test("Another machine's free models answer the same search under their own heading")
    func searchesElsewhere() throws {
        let other = ModelSource(
            profileID: "mac", name: "mac", backend: .claudeCode, models: [hosted("opencode/big-pickle", "opencode/Big Pickle")],
            isCurrent: false, allowsServerDefault: false, acceptsAnyModelID: false)
        var chooser = chooser(book: try book(), others: [other])
        chooser.search("free")
        let elsewhere = try #require(chooser.sections.first { $0.id == "·elsewhere" })
        #expect(elsewhere.rows.map(\.title) == ["Big Pickle"])
        #expect(elsewhere.rows[0].detail.hasPrefix("Not scored yet"))
        #expect(Set(chooser.rows.map(\.id)).count == chooser.rows.count)
    }

    @Test("The board says what the machines run, then what they could and what it takes")
    func board() throws {
        let book = try book()
        var chooser = chooser(book: book)
        #expect(chooser.knowsTheWeek)
        let board = chooser.intelBoard(order: .free, book: book)
        #expect(board.reachable.map(\.figure) == ["46", "40", "13", "—"])
        #expect(board.reachable.allSatisfy { $0.route != nil })
        #expect(Set(board.elsewhere.map(\.title)) == ["Big Pickle", "Flint 1.1"])
        #expect(board.elsewhere.allSatisfy { $0.route == nil && $0.detail.contains("no key needed") })
        #expect(board.captionStands)
        #expect(
            board.reachable.allSatisfy { entry in
                let steps = entry.detail.components(separatedBy: "·").map { $0.trimmingCharacters(in: .whitespaces) }
                return zip(steps, steps.dropFirst()).allSatisfy { !$1.hasPrefix($0) }
            }, "a service is named once: \(board.reachable.map(\.detail))")
        let keys = (board.reachable + board.elsewhere).map(\.key)
        #expect(Set(keys).count == keys.count)
        let route = try #require(board.reachable.last?.route)
        let landed = chooser.reveal(route)
        #expect(landed)
        #expect(chooser.focused?.sectionID == ModelChooser.freeID)
        #expect(chooser.focused?.selection == route.selection)
        #expect(chooser.intelBoard(order: .free, book: nil).isEmpty)
    }

    @Test("A model standing in the free list and under its own name wears its mark once")
    func markIsWornOnce() throws {
        var chooser = ModelChooser(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, intel: ModelIntelDemo.book())
        chooser.setAllCollapsed(false)
        let marked = chooser.rows.filter { $0.pulse != nil }.compactMap { $0.candidate?.id }
        #expect(!marked.isEmpty)
        #expect(Set(marked).count == marked.count)
    }

    @Test("A row that goes through a free door costs nothing on its card")
    func cardIsFree() throws {
        let chooser = chooser(book: try book())
        let row = try #require(section(chooser)?.rows.first { $0.selection?.modelID.contains("glm") == true })
        let card = try #require(chooser.intelCard(for: row))
        #expect(card.lines.contains { $0.value == Localized.text("no cost") })
        #expect(card.lines.first?.value == "40")
    }

    @Test("A price list too old to promise anything calls nothing free")
    func oldPricesPromiseNothing() throws {
        let old = try book(now: now.addingTimeInterval(-4 * 86_400))
        #expect(section(chooser(book: old)) == nil)
        #expect(old.freeModels(now: now).isEmpty)
        #expect(section(chooser(book: nil)) == nil)
    }

    @Test("A failed read of one list keeps what it said before, and a book from before is read again")
    func keepsAndRefreshes() async throws {
        let first = try book()
        let filler = try json(["data": (0..<12).map { listing("filler/model-\($0 + 1)", "Filler", price: "1") }])
        let kept = try #require(ModelIntelBook.read(models: filler, rankings: nil, zen: nil, previous: first, now: now))
        #expect(kept.free?.count == 4)
        let emptied = try #require(
            ModelIntelBook.read(models: filler, rankings: nil, zen: try json(["data": [gift("paid-1", "Paid", price: 1)]]), previous: first, now: now))
        #expect(emptied.free?.isEmpty == true)

        let before = ModelIntelBook(entries: [:], fetchedAt: now, weekEnding: nil, weekTotal: nil)
        let coded = try JSONEncoder().encode(before)
        #expect(try JSONDecoder().decode(ModelIntelBook.self, from: coded).free == nil)
        #expect(try JSONDecoder().decode(ModelIntelBook.self, from: JSONEncoder().encode(first)) == first)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try coded.write(to: folder.appendingPathComponent("book.json"))
        let asked = AsksForFree()
        let desk = ModelIntelDesk(folder: folder, clock: { [now] in now }, fetch: { url in
            await asked.note(url)
            return url == ModelIntelDesk.catalogURL ? filler : nil
        })
        desk.refreshIfStale()
        for _ in 0..<200 where await asked.count < 3 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await asked.count == 3)
    }
}

private actor AsksForFree {
    private(set) var count = 0
    func note(_ url: URL) { count += 1 }
}
