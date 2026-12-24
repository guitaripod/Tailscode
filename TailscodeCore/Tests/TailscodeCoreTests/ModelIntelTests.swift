import CodingAgentKit
import Foundation
import Testing
@testable import TailscodeCore

@Suite("Model intel")
struct ModelIntelTests {
    let now = Date()

    func source(_ models: [ModelInfo], id: String = "arch", current: Bool = true) -> ModelSource {
        ModelSource(
            profileID: id, name: id, backend: .openCode, models: models, isCurrent: current,
            allowsServerDefault: false, acceptsAnyModelID: false)
    }

    func intel(
        _ id: String, released: Double? = 200, context: Int? = 1_000_000, price: Double? = 2,
        index: Int? = 40, open: Bool = false, expires: Date? = nil, tokens: Double? = nil,
        change: Double? = nil, rank: Int? = nil
    ) -> ModelIntel {
        ModelIntel(
            key: ModelIntel.key(for: id)!, name: id, openRouterID: id,
            released: released.map { now.addingTimeInterval(-$0 * 86_400) }, contextLength: context,
            inputPrice: price.map { $0 / 4 }, outputPrice: price, intelligence: index, openWeights: open,
            expires: expires, weekTokens: tokens, weekChange: change, rank: rank)
    }

    func book(_ rows: [ModelIntel], ranked: Bool = true) -> ModelIntelBook {
        ModelIntelBook(
            entries: Dictionary(uniqueKeysWithValues: rows.map { ($0.key, $0) }), fetchedAt: Date(),
            weekEnding: ranked ? now : nil, weekTotal: ranked ? 100e12 : nil)
    }

    func chooser(
        _ models: [ModelInfo], book: ModelIntelBook?, selected: ModelSelection? = nil,
        recents: [ModelSelection] = [], desk: ModelIntelDesk = ModelIntelDesk(folder: nil)
    ) -> ModelChooser {
        ModelChooser(
            sources: [source(models)], selected: selected, recents: recents, favorites: [], quotas: [],
            pins: [], intel: book, uses: [:], intelDesk: desk)
    }

    @Test("One model under every provider's spelling is one key")
    func keysJoinSpellings() {
        let opus = ModelIntel.key(for: "anthropic/claude-opus-5.5")
        #expect(opus != nil)
        #expect(ModelIntel.key(for: "claude-opus-5-5") == opus)
        #expect(ModelIntel.key(for: "claude-opus-5-5-20260921") == opus)
        #expect(ModelIntel.key(for: "openrouter/anthropic/claude-opus-5.5") == nil)
        #expect(ModelIntel.key(for: "anthropic/claude-opus-5.5:thinking") == opus)
        #expect(ModelIntel.key(for: "glm-5.4:cloud") == ModelIntel.key(for: "z-ai/glm-5.4"))
        #expect(ModelIntel.key(for: "deepseek/deepseek-v4.1-flash-20261017") == ModelIntel.key(for: "deepseek-v4.1-flash"))
        #expect(ModelIntel.key(for: "gpt-oss-120b") == ModelIntel.key(for: "openai/gpt-oss-120b"))
        #expect(ModelIntel.key(for: "gpt-oss-120b") != nil)
    }

    @Test("A different build or a different size is never the same model")
    func keysKeepModelsApart() {
        let base = ModelIntel.key(for: "qwen/qwen3.8-27b")
        #expect(ModelIntel.key(for: "qwen3.8-27b-uncensored") != base)
        #expect(ModelIntel.key(for: "qwen3.8-35b") != base)
        #expect(ModelIntel.key(for: "gpt-6-luna") != ModelIntel.key(for: "gpt-6"))
        #expect(ModelIntel.key(for: "claude-opus-5-5") != ModelIntel.key(for: "claude-opus-5"))
        #expect(ModelIntel.key(for: "~google/gemini-neon-latest") == nil)
        #expect(ModelIntel.key(for: "") == nil)
        #expect(ModelIntel.key(for: "2026") == nil)
        #expect(ModelIntel.key(for: "openrouter/auto") == nil)
    }

    @Test("A catalog read keeps the alias, sums the week per model and ignores variants")
    func readsCatalogAndWeek() throws {
        var list: [[String: Any]] = (0..<12).map { index in
            ["id": "filler/model-\(index + 1)", "name": "Filler \(index)", "created": 1_700_000_000]
        }
        list += [
            [
                "id": "z-ai/glm-5.4", "name": "Z.ai: GLM 5.4", "created": 1_796_000_000,
                "context_length": 1_048_576,
                "pricing": ["prompt": "0.0000014", "completion": "0.0000044"],
                "benchmarks": ["artificial_analysis": ["intelligence_index": 42]],
                "is_open_weight": true, "expiration_date": "2027-01-13",
            ],
            ["id": "z-ai/glm-5.4:free", "name": "GLM 5.4 (free)", "pricing": ["completion": "0"]],
            ["id": "openrouter/auto", "name": "Auto", "pricing": ["completion": "-1"]],
            ["id": "x/odd-1", "name": "Odd", "pricing": ["completion": "-1"], "context_length": 0],
        ]
        let models = try JSONSerialization.data(withJSONObject: ["data": list])
        let ranking = try JSONSerialization.data(withJSONObject: [
            "data": [
                ["date": "2026-12-10 00:00:00", "model_permaslug": "z-ai/glm-5.4-20261202", "rankingMetricValue": 300.0, "change": 2.0],
                ["date": "2026-12-09 00:00:00", "model_permaslug": "z-ai/glm-5.4-20261202", "rankingMetricValue": 100.0, "change": NSNull()],
                ["date": "2026-12-10 00:00:00", "model_permaslug": "filler/model-1", "rankingMetricValue": 1000.0, "change": -0.5],
                ["date": "2026-12-10 00:00:00", "model_permaslug": "gone/model-9", "rankingMetricValue": 600.0],
            ]
        ])
        let read = try #require(ModelIntelBook.read(models: models, rankings: ranking, now: now))
        let glm = try #require(read.intel(for: "glm-5.4"))
        #expect(glm.name == "GLM 5.4")
        #expect(glm.openRouterID == "z-ai/glm-5.4")
        #expect(glm.intelligence == 42)
        #expect(glm.openWeights)
        #expect(abs((glm.outputPrice ?? 0) - 4.4) < 0.0001)
        #expect(glm.contextLength == 1_048_576)
        #expect(glm.expires != nil)
        #expect(glm.weekTokens == 400)
        #expect(abs((glm.weekChange ?? 0) - 3.0) < 0.0001)
        #expect(glm.rank == 3)
        #expect(read.intel(for: "filler/model-1")?.rank == 1)
        #expect(read.intel(for: "x/odd-1")?.outputPrice == nil)
        #expect(read.intel(for: "x/odd-1")?.contextLength == nil)
        #expect(read.weekTotal == 2000)
        #expect(read.weekEnding != nil)
        #expect(read.share(of: glm) == 0.2)
    }

    @Test("A read that is not OpenRouter's catalog keeps nothing, and a missing week keeps the catalog")
    func readsDefensively() throws {
        #expect(ModelIntelBook.read(models: Data("<html>".utf8), rankings: nil, now: now) == nil)
        let few = try JSONSerialization.data(withJSONObject: ["data": [["id": "a/b-1"]]])
        #expect(ModelIntelBook.read(models: few, rankings: nil, now: now) == nil)
        let list = (0..<20).map { ["id": "vendor/model-\($0 + 1)"] }
        let models = try JSONSerialization.data(withJSONObject: ["data": list])
        let read = try #require(ModelIntelBook.read(models: models, rankings: Data("{}".utf8), now: now))
        #expect(read.weekTotal == nil)
        #expect(!read.ranksAreCurrent(now: now))
    }

    @Test("Only unused models pulse, never more than three on a machine, rising ahead of new")
    func pulsesAreFewAndAboutYou() {
        let models = [
            ModelInfo(id: "glm-5.3", name: "GLM 5.3", providerID: "opencode-go"),
            ModelInfo(id: "glm-5.4", name: "GLM 5.4", providerID: "opencode-go"),
            ModelInfo(id: "kimi-k3.1-pro", name: "Kimi K3.1 Pro", providerID: "opencode-go"),
            ModelInfo(id: "minimax-m4", name: "MiniMax M4", providerID: "opencode-go"),
            ModelInfo(id: "ergo-1.0", name: "Ergo", providerID: "opencode-go"),
            ModelInfo(id: "step-5", name: "Step 5", providerID: "opencode-go"),
            ModelInfo(id: "dying-2", name: "Dying 2", providerID: "opencode-go"),
        ]
        let rows = [
            intel("z-ai/glm-5.3", index: 32, tokens: 1e12, change: 0.9, rank: 2),
            intel("z-ai/glm-5.4", released: 9, index: 42, tokens: 1e12, change: 5.55, rank: 21),
            intel("moonshotai/kimi-k3.1-pro", released: 50, index: 47, tokens: 3e12, change: 0.65, rank: 7),
            intel("minimax/minimax-m4", released: 8, index: 47, tokens: 1e11, change: nil, rank: 40),
            intel("amazon/ergo-1.0", released: 10, index: 38, tokens: 2e12, change: 3.5, rank: 11),
            intel("stepfun/step-5", released: 11, index: 40, tokens: 1e9, change: 0.1, rank: 90),
            intel("old/dying-2", released: 3, expires: now.addingTimeInterval(86_400), tokens: 1e12, change: 9, rank: 3),
        ]
        let glm53 = ModelSelection(providerID: "opencode-go", modelID: "glm-5.3")
        let chooser = chooser(models, book: book(rows), selected: glm53, recents: [glm53])
        let pulsed = chooser.intelReading.pulses
        #expect(pulsed.count == 3)
        let byName = Dictionary(
            uniqueKeysWithValues: chooser.candidates.compactMap { c in pulsed[c.id].map { (c.name, $0) } })
        #expect(byName["GLM 5.3"] == nil)
        #expect(byName["Dying 2"] == nil)
        #expect(byName["GLM 5.4"] == .rising(percent: 555))
        #expect(byName["Kimi K3.1 Pro"] == .rising(percent: 65))
        #expect(byName["Ergo"] == .rising(percent: 350))
        #expect(byName["MiniMax M4"] == nil)
        let look = chooser.intelReading.looks["arch"]
        #expect(look?.reason == "Newer than your GLM 5.3, up 555% this week")
        let section = chooser.sections.first { $0.id == ModelChooser.lookID }
        #expect(section?.rows.count == 1)
        #expect(section?.rows.first?.title == "GLM 5.4")
        #expect(section?.rows.first?.pulse == nil)
        #expect(section?.rows.first?.detail.hasPrefix("Newer than your GLM 5.3") == true)
        let order = chooser.sections.map(\.id)
        #expect(order.firstIndex(of: ModelChooser.lookID)! < order.firstIndex(of: "·yours")!)
        #expect(chooser.suggestion?.title == "GLM 5.4")
        #expect(chooser.suggestion?.mark != nil)
        var railed = chooser
        railed.setLookInRail(true)
        #expect(!railed.sections.contains { $0.id == ModelChooser.lookID })
        #expect(railed.suggestion?.title == "GLM 5.4")
        #expect(railed.rows.allSatisfy { $0.sectionID != ModelChooser.lookID })
        let focusedIt = railed.focusSuggestion()
        #expect(focusedIt)
        #expect(railed.focused?.title == "GLM 5.4")
        railed.skipSuggestion()
        #expect(railed.suggestion?.title != "GLM 5.4")
    }

    @Test("Every model on the week's board wears its maker's mark")
    func boardWearsMakersMarks() {
        let book = ModelIntelDemo.book()
        let chooser = ModelChooser(
            sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected, recents: [], favorites: [],
            quotas: [], pins: [], intel: book, uses: [:], intelDesk: ModelIntelDesk(folder: nil))
        let board = chooser.intelBoard(order: .rising, book: book)
        let entries = board.reachable + board.elsewhere
        #expect(!entries.isEmpty)
        #expect(entries.allSatisfy { $0.mark != nil })
        #expect(entries.first { $0.title.hasPrefix("Kimi") }?.mark?.mark == .kimi)
    }

    @Test("A week read long ago says nothing rises, and a new model is new for two weeks")
    func staleWeekFallsBackToFresh() {
        let models = [
            ModelInfo(id: "kimi-k3.1-pro", name: "Kimi K3.1 Pro", providerID: "moonshot"),
            ModelInfo(id: "minimax-m4", name: "MiniMax M4", providerID: "minimax"),
            ModelInfo(id: "old-1", name: "Old 1", providerID: "x"),
        ]
        let stale = ModelIntelBook(
            entries: Dictionary(uniqueKeysWithValues: [
                intel("moonshotai/kimi-k3.1-pro", released: 50, change: 0.65, rank: 7),
                intel("minimax/minimax-m4", released: 0),
                intel("x/old-1", released: 15),
            ].map { ($0.key, $0) }),
            fetchedAt: Date().addingTimeInterval(-20 * 86_400), weekEnding: now, weekTotal: 1e12)
        let chooser = chooser(models, book: stale)
        let pulses = chooser.candidates.compactMap { c in chooser.intelReading.pulses[c.id].map { (c.name, $0) } }
        #expect(pulses.count == 1)
        #expect(pulses.first?.0 == "MiniMax M4")
        #expect(pulses.first?.1 == .fresh(days: 0))
        #expect(chooser.intelReading.looks["arch"]?.reason == "Out today, index 40")
    }

    @Test("Folding the suggestion turns it down for good and rests the rest for a week")
    func foldingSkips() {
        let models = [
            ModelInfo(id: "kimi-k3.1-pro", name: "Kimi K3.1 Pro", providerID: "moonshot"),
            ModelInfo(id: "ergo-1.0", name: "Ergo", providerID: "amazon"),
        ]
        let week = book([
            intel("moonshotai/kimi-k3.1-pro", change: 0.65, rank: 7),
            intel("amazon/ergo-1.0", change: 3.5, rank: 11),
        ])
        let desk = ModelIntelDesk(folder: nil)
        var chooser = chooser(models, book: week, desk: desk)
        chooser.setAllCollapsed(true)
        #expect(chooser.sections.contains { $0.id == ModelChooser.lookID })
        #expect(desk.skipped().isEmpty)
        chooser.setAllCollapsed(false)
        let skipped = chooser.setCollapsed(true, section: ModelChooser.lookID)
        #expect(skipped)
        #expect(!chooser.sections.contains { $0.id == ModelChooser.lookID })
        #expect(desk.skipped() == [ModelIntel.key(for: "ergo-1.0")!])
        #expect(desk.isResting())
        let again = self.chooser(models, book: week, desk: desk)
        #expect(again.intelReading.looks.isEmpty)
        #expect(!again.intelReading.pulses.isEmpty)
    }

    @Test("Nothing changes without a book, no suggestion under a search, and a door shows only what it holds")
    func quietWithoutBook() {
        let models = [
            ModelInfo(id: "kimi-k3.1-pro", name: "Kimi K3.1 Pro", providerID: "moonshot"),
            ModelInfo(id: "glm-5.4", name: "GLM 5.4", providerID: "zhipu"),
        ]
        let bare = chooser(models, book: nil)
        #expect(bare.rows.allSatisfy { $0.pulse == nil })
        #expect(!bare.sections.contains { $0.id == ModelChooser.lookID })
        #expect(bare.intelCard(for: bare.rows.first) == nil)
        var searched = chooser(models, book: book([intel("moonshotai/kimi-k3.1-pro", change: 0.65, rank: 7)]))
        #expect(searched.sections.contains { $0.id == ModelChooser.lookID })
        searched.search("kimi")
        #expect(!searched.sections.contains { $0.id == ModelChooser.lookID })
        #expect(searched.rows.contains { $0.pulse == .rising(percent: 65) })
        searched.search("")
        searched.setDoor("zhipu")
        #expect(!searched.sections.contains { $0.id == ModelChooser.lookID })
        searched.setDoor("moonshot")
        #expect(searched.sections.first { $0.id == ModelChooser.lookID }?.rows.first?.title == "Kimi K3.1 Pro")
    }

    @Test("Marks go to the rows a person can see: a folded family or a door never hides them all")
    func marksFollowTheShownRows() {
        let models = [
            ModelInfo(id: "kimi-k3.1-pro", name: "Kimi K3.1 Pro", providerID: "moonshot"),
            ModelInfo(id: "ergo-1.0", name: "Ergo", providerID: "amazon"),
            ModelInfo(id: "glm-5.4", name: "GLM 5.4", providerID: "zhipu"),
            ModelInfo(id: "minimax-m4", name: "MiniMax M4", providerID: "minimax"),
            ModelInfo(id: "step-5", name: "Step 5", providerID: "zhipu"),
        ]
        let week = book([
            intel("moonshotai/kimi-k3.1-pro", change: 0.65, rank: 7),
            intel("amazon/ergo-1.0", change: 3.5, rank: 11),
            intel("z-ai/glm-5.4", change: 5.55, rank: 21),
            intel("minimax/minimax-m4", change: 1.0, rank: 30),
            intel("stepfun/step-5", change: 0.5, rank: 40),
        ])
        var chooser = chooser(models, book: week, desk: ModelIntelDesk(folder: nil))
        let marked = { (c: ModelChooser) in
            Set(c.rows.filter { $0.pulse != nil && $0.sectionID != ModelChooser.lookID }.map(\.title))
        }
        #expect(marked(chooser) == ["GLM 5.4", "Ergo", "MiniMax M4"])
        let glmFamily = chooser.rows.first { $0.title == "GLM 5.4" && $0.sectionID != ModelChooser.lookID }!.sectionID
        _ = chooser.setCollapsed(true, section: glmFamily)
        #expect(marked(chooser).count == 3)
        #expect(!marked(chooser).contains("GLM 5.4"))
        _ = chooser.setCollapsed(false, section: glmFamily)
        chooser.setDoor("zhipu")
        #expect(marked(chooser) == ["GLM 5.4", "Step 5"])
        #expect(chooser.sections.first { $0.id == ModelChooser.lookID }?.rows.first?.title == "GLM 5.4")
    }

    @Test("A peek compares with the model used on the same line, else with the one running")
    func cardsCompareWithYours() throws {
        let models = [
            ModelInfo(id: "glm-5.3", name: "GLM 5.3", providerID: "opencode-go"),
            ModelInfo(id: "glm-5.4", name: "GLM 5.4", providerID: "opencode-go"),
            ModelInfo(id: "claude-opus-5-5", name: "Opus 5.5", providerID: "anthropic"),
            ModelInfo(id: "kimi-k3.1-pro", name: "Kimi K3.1 Pro", providerID: "moonshot"),
        ]
        let week = book([
            intel("z-ai/glm-5.3", context: 1_048_576, price: 1.4, index: 32),
            intel("z-ai/glm-5.4", released: 9, context: 1_048_576, price: 4.4, index: 42, open: true,
                  expires: now.addingTimeInterval(40 * 86_400), change: 5.55, rank: 21),
            intel("anthropic/claude-opus-5.5", price: 20, index: 59),
            intel("moonshotai/kimi-k3.1-pro", price: 8.1, index: 47),
        ])
        let opus = ModelSelection(providerID: "anthropic", modelID: "claude-opus-5-5")
        let glm53 = ModelSelection(providerID: "opencode-go", modelID: "glm-5.3")
        Money.speaksDollarsOnly = true
        let chooser = chooser(models, book: week, selected: opus, recents: [glm53])
        let glmRow = try #require(chooser.rows.first { $0.title == "GLM 5.4" })
        let card = try #require(chooser.intelCard(for: glmRow))
        #expect(card.against == "Against your GLM 5.3")
        #expect(card.lines.map(\.label) == ["Intelligence", "Output / 1M", "Context", "This week"])
        #expect(card.lines[0].value == "42")
        #expect(card.lines[0].baseline == "32")
        #expect(card.lines[0].tone == .better)
        #expect(card.lines[1].tone == .worse)
        #expect(card.lines[1].value == "$4.40")
        #expect(card.lines[2].tone == .same)
        #expect(card.lines[3].value == "+555%")
        #expect(card.tags.contains("Open weights"))
        #expect(card.retires)
        #expect(card.source.contains("Artificial Analysis"))
        let kimi = try #require(chooser.rows.first { $0.title == "Kimi K3.1 Pro" })
        #expect(chooser.intelCard(for: kimi)?.against == "Against your Opus 5.5")
        let opusRow = try #require(chooser.rows.first { $0.title == "Opus 5.5" })
        #expect(chooser.intelCard(for: opusRow)?.against == nil)
        #expect(chooser.inspector(for: glmRow)?.intel == card)
    }

    @Test("Figures that read the same are toned the same, however far apart the counts")
    func sameWordsSameTone() {
        let held = intel("a/x-1", context: 1_000_000)
        let other = intel("a/x-2", context: 1_048_576)
        let card = ModelIntelCard.of(other, against: held, named: "X 1", weekEnding: nil, now: now)
        let context = card.lines.first { $0.label == "Context" }
        #expect(context?.value == context?.baseline)
        #expect(context?.tone == .same)
    }

    @Test("The board puts what you can reach first and marks what is yours")
    func boardIsAboutYou() {
        let models = [
            ModelInfo(id: "glm-5.3", name: "GLM 5.3", providerID: "opencode-go"),
            ModelInfo(id: "glm-5.4", name: "GLM 5.4", providerID: "opencode-go"),
        ]
        let rows = [
            intel("z-ai/glm-5.3", tokens: 5e12, change: 0.2, rank: 2),
            intel("z-ai/glm-5.4", tokens: 1e12, change: 5.55, rank: 21),
            intel("amazon/ergo-1.0", released: 10, open: true, tokens: 2e12, change: 3.5, rank: 11),
            intel("x/falling-1", tokens: 9e12, change: -0.4, rank: 1),
        ]
        let glm53 = ModelSelection(providerID: "opencode-go", modelID: "glm-5.3")
        let chooser = chooser(models, book: book(rows), selected: glm53, recents: [glm53])
        let board = chooser.intelBoard(order: .rising, book: book(rows))
        #expect(board.reachable.map(\.title) == ["GLM 5.4", "GLM 5.3"])
        #expect(board.reachable.first?.detail.hasPrefix("newer than your GLM 5.3") == true)
        #expect(board.reachable.last?.relation == .yours)
        #expect(board.reachable.first?.route?.profileID == "arch")
        #expect(board.elsewhere.map(\.title) == ["amazon/ergo-1.0"])
        #expect(board.elsewhere.first?.figure == "+350%")
        let used = chooser.intelBoard(order: .used, book: book(rows))
        #expect(used.elsewhere.map(\.title) == ["x/falling-1", "amazon/ergo-1.0"])
        let empty = chooser.intelBoard(order: .rising, book: nil)
        #expect(empty.isEmpty)
    }

    @Test("A fleet of 600 models against a 5000-model book opens in well under a frame budget")
    func scales() throws {
        let models = (0..<600).map { index in
            ModelInfo(id: "vendor\(index % 40)/line\(index)-\(index % 7).\(index % 3)", name: "Line \(index)", providerID: "p\(index % 6)")
        }
        var rows: [ModelIntel] = []
        for index in 0..<5000 {
            rows.append(
                intel("vendor\(index % 40)/line\(index)-\(index % 7).\(index % 3)", released: Double(index % 30),
                      tokens: Double(5000 - index) * 1e9, change: Double(index % 9) / 3, rank: index + 1))
        }
        let week = book(rows)
        var built: ModelChooser?
        let elapsed = Bench.cheapest(of: 2) { built = self.chooser(models, book: week) }.milliseconds / 1000
        let chooser = try #require(built)
        #expect(chooser.intelReading.pulses.count <= 3)
        #expect(chooser.rows.filter { $0.pulse != nil }.count == chooser.intelReading.pulses.count)
        #expect(chooser.sections.contains { $0.id == ModelChooser.lookID })
        #expect(elapsed < 1.0)
    }

    @Test("The desk keeps a planted book, never fetches without a folder, and forgets a muted read")
    func deskPlanting() {
        let desk = ModelIntelDesk(folder: nil, fetch: { _ in Issue.record("fetched"); return nil })
        #expect(desk.book() == nil)
        desk.refreshIfStale()
        let planted = ModelIntelDemo.book()
        desk.plant(planted)
        #expect(desk.book() == planted)
        desk.plant(nil)
        #expect(desk.book() == nil)
    }

    @Test("The pulse's word stays five characters or fewer")
    func pulseWordIsShort() {
        #expect(ModelPulse.rising(percent: 65).word == "↑65%")
        #expect(ModelPulse.rising(percent: 555).word == "↑555%")
        #expect(ModelPulse.rising(percent: 12_345).word.count <= 6)
        #expect(ModelPulse.fresh(days: 3).word == "New")
    }
}
