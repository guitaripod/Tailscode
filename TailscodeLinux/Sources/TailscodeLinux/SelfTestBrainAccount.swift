import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The claims about the right side of an open brain, each on a real widget in a window: that the
    /// account is the turn told in its own words and agrees with Core's reading of it, that what the
    /// agent said is easy to find, that it scales with the window and keeps its place through a
    /// resize, that the cursor, the list, the head and the account are one thing, that Reply sends
    /// nothing, and that a turn of two thousand steps costs a screenful of widgets.
    static func checkBrainAccount(_ expect: (Bool, String) throws -> Void) throws {
        try timedBrain("account data") { try checkAccountData(expect) }
        try timedBrain("account surface") { try checkAccountSurface(expect) }
        try timedBrain("account moves") { try checkAccountMoves(expect) }
        try timedBrain("account live") { try checkAccountLive(expect) }
        try timedBrain("account huge") { try checkAccountHuge(expect) }
        try timedBrain("account reader") { try checkAccountReader(expect) }
        try timedBrain("account in short") { try checkAccountShort(expect) }
    }

    /// The claims about a turn told in short: that a turn nobody told keeps its account, that a
    /// telling stands in the story's place with a row a stage and counts that add up to the turn,
    /// that a stage opens its own part of the account with the cursor on its first step, that the
    /// brackets, Esc and `i` move between them, and that a telling taken away leaves the account
    /// exactly as it was.
    private static func checkAccountShort(_ expect: (Bool, String) throws -> Void) throws {
        let (row, builder) = try accountRow("account")
        let bed = try BrainBed(row: row, width: 1440, key: "st-short", policy: { builder.brainPolicy })
        defer { bed.close() }
        _ = brainPump(10) { bed.view.stage?.hasPicture == true }
        settleAccount(bed.view)
        let view = bed.view
        guard let account = view.account else { throw SelfTestFailure("brain: no account") }
        let key = account.gistTurnKey
        defer { NeuralGistDesk.shared.forget(key) }
        let model = view.model
        let steps = model.steps.count
        let whole = account.fullAccount.items.count
        try expect(
            account.gistPane == nil && !account.showsShort && account.gistPin == nil && account.stagesPin == nil,
            "a turn nobody told keeps its account: no telling, no pins of one")
        guard
            let ask = NeuralGistAsk.make(
                account: account.fullAccount, stepCount: steps, running: false, prompt: nil, answer: nil, told: nil),
            ask.ends.count >= 3
        else { throw SelfTestFailure("brain: the account demo is too short to tell (\(steps) steps)") }
        let first = ask.ends[ask.ends.count / 3 - (ask.ends.count >= 6 ? 0 : 1)]
        let middle = ask.ends[max(2 * ask.ends.count / 3 - 1, ask.ends.count / 3)]
        guard first < middle, middle < steps,
            let gist = ask.read(
                "{\"title\": \"Checking the telling\", \"now\": \"It is told.\", \"stages\": [{\"says\": \"Began the work\", \"to\": \(first)}, {\"says\": \"Did the middle\", \"to\": \(middle)}, {\"says\": \"Finished it\", \"to\": \(steps)}]}",
                writer: "Check", place: ""),
            gist.stages.count == 3
        else { throw SelfTestFailure("brain: the account demo's items end at \(ask.ends), too few for three stages") }
        NeuralGistDesk.shared.place(gist, for: key, model: model)
        _ = brainPump(3) { account.gistPane != nil && account.stagesPin != nil }
        guard let pane = account.gistPane else { throw SelfTestFailure("brain: a placed telling made no pane") }
        try expect(
            account.showsShort && account.gistPin != nil && account.stagesPin != nil
                && gtk_widget_get_child_visible(account.story) == 0,
            "a telling stands in the story's place: its head and its stages, and the story is not drawn")
        try expect(
            pane.title == "Checking the telling" && pane.rows.count == gist.stages.count
                && pane.rows.map(\.stepCount).reduce(0, +) == steps && pane.rows.first?.from == 1
                && pane.rows.last?.to == steps,
            "a row a stage, and their steps add up to the turn's \(steps) (\(pane.rows.map(\.stepCount)))")
        try expect(
            abs(pane.rows.map(\.weight).reduce(0, +) - 1) < 0.001
                && pane.rows.map(\.detours).reduce(0, +) == model.verdicts.detours,
            "the rail's stretches make the whole turn and the stages count every error on the way (\(model.verdicts.detours))")
        _ = account.gistKey(.down)
        _ = account.gistKey(.down)
        try expect(account.gistCursor == 1, "the arrows walk the stages (\(account.gistCursor ?? -1))")
        _ = account.gistKey(.enter)
        _ = brainPump(0.4)
        let second = pane.rows[1]
        let numbers = account.account.items.compactMap { item -> Int? in
            switch item {
            case .said(let said): return said.number
            case .thought(let thought): return thought.number
            case .work(let work): return work.numbers.first
            case .ask, .answer: return nil
            }
        }
        try expect(
            account.gistScope == second.numbers && !account.showsShort && !numbers.isEmpty
                && numbers.allSatisfy { second.numbers.contains($0) }
                && gtk_widget_get_child_visible(account.story) != 0 && account.stagesPin == nil,
            "Enter opens the stage: only its part of the account (\(numbers) in \(second.from)-\(second.to)), and the story is back")
        let stageList = view.model.stepList
        try expect(
            view.model.pinnedStep == nil && stageList.filter.range == second.numbers
                && stageList.visibleCount == second.stepCount && !stageList.isNarrowed,
            "a stage opens on its story with no step chosen, and the list beside it is the index of its \(second.stepCount) steps (\(stageList.visibleCount))")
        var saidOnly = view.model
        NeuralListStart.override = .said
        _ = saidOnly.browse(.zoneChip(.say, solo: true))
        let underStart = AccountEntries.make(model: saidOnly, account: account.account, list: saidOnly.stepList)
        NeuralListStart.override = .everything
        let narrowed = AccountEntries.make(model: saidOnly, account: account.account, list: saidOnly.stepList)
        try expect(
            saidOnly.stepList.isSaidOnly && underStart.count == account.entries.count
                && narrowed.count <= underStart.count,
            "a stage is told whole where the list starts on what was said (\(underStart.count) of \(account.entries.count)), and a person's own SAID filter still narrows it (\(narrowed.count))")
        _ = account.gistKey(.character("]"))
        _ = brainPump(0.3)
        try expect(account.gistScope == pane.rows[2].numbers, "] opens the stage after")
        _ = account.gistKey(.character("["))
        _ = account.gistKey(.character("["))
        _ = brainPump(0.3)
        try expect(account.gistScope == pane.rows[0].numbers, "[ opens the stage before, and stops at the first")
        _ = account.gistKey(.escape)
        _ = brainPump(0.3)
        try expect(
            account.gistScope == nil && account.showsShort && account.account.items.count == whole,
            "Esc is the way back to the turn in short, and the account is whole again behind it")
        try expect(
            view.model.stepList.filter.range == nil && view.model.stepList.visibleCount == view.model.steps.count,
            "and the list is the whole turn's again")
        let third = pane.rows[2]
        let chosen = view.model.steps[third.to - 1].id
        view.browse(.click(chosen, double: false), grabFocus: false)
        _ = brainPump(0.4)
        try expect(
            account.gistScope == third.numbers && !account.showsShort && view.model.pinnedStep == chosen
                && view.model.stepList.filter.range == third.numbers,
            "a step chosen while the telling is the cover opens the stage that holds it, on that step")
        _ = view.brainKey(keyval: UInt32(GDK_KEY_Escape), state: 0)
        _ = brainPump(0.3)
        try expect(
            view.model.pinnedStep == nil && account.gistScope == third.numbers,
            "Esc lets go of the step first and keeps the stage")
        _ = view.brainKey(keyval: UInt32(GDK_KEY_Escape), state: 0)
        _ = brainPump(0.3)
        try expect(
            account.gistScope == nil && account.showsShort && view.isOpen && view.model.stepList.filter.range == nil,
            "Esc again is the cover, and the Ironwit is still open")
        if let other = view.model.stepList.zoneChips.first(where: { $0.zone != .say && $0.count > 0 }) {
            view.browse(.zoneChip(other.zone, solo: false), grabFocus: false)
            _ = brainPump(0.4)
            try expect(
                !account.showsShort && account.gistPin == nil && gtk_widget_get_child_visible(account.story) != 0
                    && account.entries.count > 0,
                "a filter set from the cover shows the steps it leaves, because a cover lists none")
            view.browse(.zoneChip(other.zone, solo: false), grabFocus: false)
            _ = brainPump(0.4)
            try expect(account.showsShort, "and the cover is back when the filter goes")
        }
        _ = account.gistKey(.character("i"))
        _ = brainPump(0.3)
        try expect(
            !account.showsShort && account.gistTold && account.gistPin == nil
                && gtk_widget_get_child_visible(account.story) != 0 && account.account.items.count == whole,
            "i shows what it told you: the whole account, as it always was")
        _ = account.gistKey(.character("i"))
        _ = brainPump(0.3)
        try expect(account.showsShort, "and i again is the turn in short")
        try accountInShortWhole(view, account: account, key: key, expect)
        NeuralGistDesk.shared.forget(key)
        _ = brainPump(2) { account.gistPane == nil }
        try expect(
            account.gistPane == nil && account.gistPin == nil && account.stagesPin == nil
                && gtk_widget_get_child_visible(account.story) != 0,
            "a telling taken away leaves the account exactly as it was")
        guard
            let outline = NeuralGistOutline.make(
                account: view.model.account(answer: "It shipped. Every check is green."), stepCount: steps,
                running: false, prompt: "ship the film", answer: "It shipped. Every check is green.", at: Date())
        else { throw SelfTestFailure("brain: the account demo says too little to outline") }
        NeuralGistDesk.shared.place(outline, for: key, model: view.model)
        _ = brainPump(3) { account.gistPane != nil && account.stagesPin != nil }
        guard let own = account.gistPane else { throw SelfTestFailure("brain: the outline was not taken") }
        try expect(
            !own.isModelWritten && account.showsShort && own.heading == "Ship the film" && own.now == "It shipped."
                && own.byline.isEmpty && own.rows.count == outline.stages.count
                && own.rows.map(\.stepCount).reduce(0, +) == steps,
            "with no model the turn is outlined from its own words: what was asked, how the answer opens, a stage a note (\(own.rows.map(\.says)))")
        let card = view.cardInShort()
        try expect(
            card.told == false && card.quote?.speaker == NeuralGistWords.title
                && card.quote?.words == NeuralGistLine.journey(outline.stages),
            "and the closed card says the stages in short where the agent's first words stood (\(card.quote?.words ?? "-"))")
        let invite = { account.gistPin.flatMap { Gtk.descendant(of: $0.widget, named: "bn-gs-invite") } }
        try expect(invite() == nil, "a check's muted desk makes no offer under the outline")
        NeuralGistInvite.openOverride = true
        defer { NeuralGistInvite.openOverride = nil }
        StoreNotice.post(NeuralGistDesk.didChange)
        _ = brainPump(2) { invite() != nil }
        try expect(invite() != nil, "with no model filed the offer to set one up stands under the sentence, where no window cuts it off")
        NeuralGistInvite.openOverride = false
        StoreNotice.post(NeuralGistDesk.didChange)
        _ = brainPump(2) { invite() == nil }
        try expect(invite() == nil && account.stagesPin != nil, "and Not now takes the offer away and leaves the outline")
        NeuralGistInvite.openOverride = nil
        NeuralGistDesk.shared.forget(key)
        _ = brainPump(2) { account.gistPane == nil }
        try expect(view.cardInShort().told == nil, "a card with nothing held says the agent's own first words again")
    }

    /// A turn told in as many stages as a telling may have, in an account with room for fewer: no
    /// row falls past the account's foot, no step is left out of a row, and Home and End reach the
    /// first stage and the last.
    private static func accountInShortWhole(
        _ view: BrainView, account: BrainAccount, key: String, _ expect: (Bool, String) throws -> Void
    ) throws {
        let steps = view.model.steps.count
        let count = min(NeuralGistPolicy.mostStagesEver, steps)
        let stages = (0..<count).map {
            NeuralGist.Stage(says: "Stage \($0 + 1)", from: $0 * steps / count + 1, to: ($0 + 1) * steps / count)
        }
        let long = NeuralGist(
            title: "A long turn", now: "It is told.", stages: stages, stepCount: steps, running: false, writer: "Check",
            place: "", writtenAt: Date(timeIntervalSince1970: 0))
        NeuralGistDesk.shared.place(long, for: key, model: view.model)
        _ = brainPump(3) { account.gistPane?.title == "A long turn" && account.stagesPin != nil }
        _ = brainPump(0.4)
        guard let pane = account.gistPane, let frame = account.frameCache, let foot = frame.footer,
            let last = frame.pins.last
        else { throw SelfTestFailure("brain: a long telling made no pane") }
        try expect(
            last.pin === account.stagesPin && last.rect.maxY <= foot.y + 0.5,
            "a telling of \(count) stages ends above the account's foot (\(Int(last.rect.maxY)) of \(Int(foot.y)), \(pane.rows.count) rows)")
        try expect(
            foot.y - last.rect.maxY < account.gistRowHeight + 8.5 || pane.rows.count == count,
            "and folds no further than it must (\(Int(foot.y - last.rect.maxY)) left)")
        try expect(
            pane.rows.first?.from == 1 && pane.rows.last?.to == steps
                && zip(pane.rows, pane.rows.dropFirst()).allSatisfy { $0.to + 1 == $1.from },
            "with every one of the \(steps) steps under a row (\(pane.rows.map(\.stepCount)))")
        _ = account.gistKey(.end)
        let end = account.gistCursor
        _ = account.gistKey(.home)
        try expect(end == pane.rows.count - 1 && account.gistCursor == 0, "End is the last stage and Home the first")
        let held = account.gistRowHeight
        account.gistRowHeight = held * 2.5
        account.refitGist()
        _ = brainPump(0.3)
        let folded = account.gistPane?.rows ?? []
        try expect(
            folded.count < pane.rows.count && folded.count == account.gistRoom
                && folded.map(\.stepCount).reduce(0, +) == steps && folded.first?.from == 1 && folded.last?.to == steps,
            "with room for \(account.gistRoom ?? 0) of them the lightest neighbours fold and no step is lost (\(folded.map(\.stepCount)))")
        account.gistRowHeight = held
        account.refitGist()
        _ = brainPump(0.3)
        try expect(account.gistPane?.rows.count == pane.rows.count, "and every stage is back with its room")
    }

    static func accountRow(
        _ kind: String, settled: Bool = false, open: Bool = true
    ) throws -> (row: BrainRow, builder: TranscriptRowBuilder) {
        guard let script = BrainAccountDemo.script(kind: kind, now: Date()) else {
            throw SelfTestFailure("brain: no account demo named \(kind)")
        }
        let running = script.running && !settled
        var state = ConversationState(
            status: running ? .running : .idle, connection: .live, hasLoadedTranscript: true)
        state.messages = script.messages
        if script.waiting, !settled {
            state.pendingPermissions = [PermissionRequest(id: "call-wait", sessionID: "demo", toolName: "Bash")]
        }
        let builder = brainBuilder(style: .brain)
        let rows = builder.rows(state: state)
        var found: BrainRow?
        for row in rows {
            if case .brain(let brain) = row.kind { found = brain }
        }
        guard var brain = found else { throw SelfTestFailure("brain: the \(kind) demo made no brain") }
        brain.open = open
        return (brain, builder)
    }

    private static func settleAccount(_ view: BrainView, _ seconds: Double = 1.5) {
        _ = brainPump(seconds) {
            guard let account = view.account else { return false }
            return !account.isAnimating && !account.realizeScheduled && !account.cells.isEmpty
        }
        _ = brainPump(0.1)
    }

    private static func accountTag(_ entry: AccountEntry) -> String {
        switch entry.kind {
        case .said: return "said"
        case .thought: return "thought"
        case .work: return "work"
        case .asked: return "asked"
        case .plan: return "plan"
        case .result: return "result"
        }
    }


    private static func checkAccountData(_ expect: (Bool, String) throws -> Void) throws {
        let (row, builder) = try accountRow("account")
        let model = NeuralBrainModel(turn: row.turn, context: .none)
        let account = model.account(answer: row.answer.isEmpty ? nil : row.answer)
        let entries = AccountEntries.make(model: model, account: account, list: model.stepList)
        try expect(
            entries.map(accountTag)
                == ["plan", "thought", "work", "said", "work", "said", "work", "thought", "said", "work", "result"],
            "the account is the turn in order: its plan, thought, said, work, thought, said, work and the result (\(entries.map(accountTag).joined(separator: " ")))")
        let notes = model.steps.filter { NeuralReading.isNote($0) }
        try expect(
            entries.compactMap { entry -> String? in
                if case .said(let said) = entry.kind { return said.text }
                return nil
            } == notes.map(\.text) && account.utteranceCount == 3 && account.thoughtCount == 2,
            "the notes are the agent's own words, whole and untouched, three said and two thought")
        let tools = model.steps.filter { NeuralReading.isTool($0) }.map(\.id)
        try expect(
            entries.flatMap { entry -> [String] in
                if case .work(let work) = entry.kind { return work.stepIDs }
                return []
            } == tools,
            "and every tool step is in one work line, in the order it ran")
        let works = entries.compactMap { entry -> AccountEntry.Work? in
            if case .work(let work) = entry.kind { return work }
            return nil
        }
        if let work = works.first(where: { $0.fixedCount > 0 }) {
            try expect(
                work.fixedCount == 1 && work.failedCount == 0 && work.fixedWords.count == 1
                    && work.clauses.contains { $0.verdict == .fixed },
                "a work line says an error was fixed, in the quiet words, and never calls it failed (\(work.fixedWords))")
        }
        if let work = works.first(where: { $0.zones == [.act, .shell, .sense, .delegate] }) {
            try expect(
                work.zones == [.act, .shell, .sense, .delegate] && !work.clauses.isEmpty,
                "and marks the zones in the order they were first used and says the work in clauses (\(work.zones))")
        }

        let list = model.stepList
        let heights = list.rows.map { ($0.kind, $0.height()) }
        try expect(
            heights.allSatisfy { $0.0 == .note ? $0.1 == 40 : $0.1 == 28 },
            "a said row is 40 points tall and every other row 28")
        try expect(
            list.zoneChips.first?.zone == .say && list.zoneChips.first?.count == 3
                && NeuralZone.say.displayLabel == "SAID" && NeuralZone.say.filterKey == 1
                && NeuralZone.filterOrder.map(\.filterKey) == [1, 2, 3, 4, 5, 6],
            "the SAID chip leads the filters with its count, and the digits are SAID then the rest")
        var solo = model
        solo.browse(.key(.character("1")))
        let filtered = AccountEntries.make(model: solo, account: solo.account(), list: solo.stepList)
        try expect(
            filtered.map(accountTag) == ["said", "said", "said", "result"],
            "SAID solo makes the account the transcript of what it said (\(filtered.map(accountTag).joined(separator: " ")))")
        solo.browse(.key(.character("2")))
        let both = AccountEntries.make(model: solo, account: solo.account(), list: solo.stepList)
        try expect(
            both.map(accountTag) == ["thought", "work", "said", "said", "thought", "said", "work", "result"],
            "and a second zone adds its steps to it (\(both.map(accountTag).joined(separator: " ")))")
        var failedOnly = model
        failedOnly.browse(.key(.character("x")))
        let failed = AccountEntries.make(model: failedOnly, account: failedOnly.account(), list: failedOnly.stepList)
        try expect(
            failed.map(accountTag) == ["work"] && !AccountEntries.showsResult(failedOnly.stepList.filter),
            "failed only leaves the work that failed and no answer")

        let quote = NeuralAccount.quote(of: notes[0].text, maxChars: 40)
        try expect(
            quote.count <= 41 && quote.hasSuffix("\u{2026}") && !quote.contains("\n"),
            "the quote line is cut at a word with an ellipsis (\(quote))")
        _ = builder
    }


    private static func checkAccountSurface(_ expect: (Bool, String) throws -> Void) throws {
        let (row, builder) = try accountRow("account")
        let bed = try BrainBed(row: row, width: 1440, key: "st-account", policy: { builder.brainPolicy })
        defer { bed.close() }
        _ = brainPump(10) { bed.view.stage?.hasPicture == true }
        settleAccount(bed.view)
        let view = bed.view
        guard let account = view.account, let list = view.list, let filters = view.filters else {
            throw SelfTestFailure("brain: no account")
        }
        let model = view.model
        try expect(
            account.entries.count >= 9 && !account.cells.isEmpty && account.cells.count <= account.entries.count,
            "the account exists beside the head with its items made (\(account.cells.count) of \(account.entries.count))")

        let chips = filters.chipSummary
        try expect(
            chips.first?.zone == .say && chips.first?.label == NeuralZone.say.displayLabel && chips.first?.count == 3
                && chips.dropFirst().allSatisfy { $0.label == nil },
            "the SAID chip leads the chips, is the only one that carries its word, and carries its count")

        let said = model.steps.filter { NeuralReading.isNote($0) }
        let metrics = view.currentMetrics
        let prose = account.proseProbe.em * 36
        if let first = account.account.items.compactMap({ item -> NeuralAccount.Said? in
            if case .said(let said) = item { return said }
            return nil
        }).first, let cell = account.cells[first.id] {
            var widest = 0.0
            func walk(_ node: UnsafeMutablePointer<GtkWidget>) {
                let instance = UnsafeMutableRawPointer(node).assumingMemoryBound(to: GTypeInstance.self)
                if g_type_check_instance_is_a(instance, gtk_label_get_type()) != 0,
                    gtk_widget_has_css_class(node, "bn-said-text") != 0
                {
                    widest = max(widest, Double(gtk_widget_get_width(node)))
                }
                var child = gtk_widget_get_first_child(node)
                while let held = child {
                    walk(held)
                    child = gtk_widget_get_next_sibling(held)
                }
            }
            walk(cell.widget)
            try expect(
                widest > 100 && widest <= min(prose, account.boxWidth) + 1,
                "a note's prose is held to 36 em, \(Int(prose)) points, however wide the item is (\(Int(widest)))")
        }
        try expect(metrics.accountLayout == .split, "at 1440 the account is two columns")

        for width in [700, 900, 1100, 1300, 1440, 1920] {
            gtk_widget_set_size_request(bed.holder, Int32(width), -1)
            gtk_window_set_default_size(ptr(bed.window), Int32(width + 40), 1000)
            _ = brainPump(1.0) { Int(gtk_widget_get_width(bed.widget)) == width }
            settleAccount(view, 1.0)
            let m = view.currentMetrics
            let place = bed.rect(of: account.root)
            let split = width >= 860
            let wantWidth = split ? Double(width) - 24 - NeuralStageMetrics.columnWidth(rowWidth: Double(width)) : Double(width)
            try expect(
                abs(place.w - wantWidth) <= 1.5 && (split ? abs(place.x - (Double(width) - wantWidth)) <= 1.5 : abs(place.x) <= 1.5),
                "at \(width) the account takes everything the column leaves, \(Int(wantWidth)) points, with no cap (\(Int(place.w)))")
            let two = split && wantWidth >= 924
            try expect(
                (m.accountLayout == .split) == two,
                "and is \(two ? "two columns" : "one") at \(Int(wantWidth)) points (the split is from 924)")
            let clip = view.readoutClip.map { bed.rect(of: $0) }
            if two, let detail = account.detailRect(), let clip {
                try expect(
                    abs(clip.x - (place.x + detail.x)) <= 1.5 && abs(clip.w - detail.width) <= 1.5
                        && detail.width >= NeuralStageMetrics.detailMin - 1,
                    "the open step's detail is the second column, at least 460 wide (\(Int(clip.w)))")
            }
            try expect(
                account.boxWidth <= (split ? NeuralStageMetrics.storyMax : Double(width)) && account.boxWidth >= 120,
                "and the items are \(Int(account.boxWidth)) wide inside it")
        }
        gtk_widget_set_size_request(bed.holder, 1440, -1)
        gtk_window_set_default_size(ptr(bed.window), 1480, 1000)
        _ = brainPump(1.0) { Int(gtk_widget_get_width(bed.widget)) == 1440 }
        settleAccount(view)

        let ids = said.map(\.id)
        view.browse(.click(ids[2], double: false))
        settleAccount(view)
        let item = account.account.item(containing: ids[2])
        try expect(
            view.model.pinnedStep == ids[2] && view.ringed(ids[2])?.number == (model.steps.firstIndex { $0.id == ids[2] } ?? -2) + 1
                && list.visibleIDs.contains(ids[2]) && item.flatMap({ account.cells[$0.id] }) != nil,
            "a cursor on a note rings its node with the number, scrolls the list to its row and the account to its item (pinned \(view.model.pinnedStep == ids[2]) ring \(view.ringed(ids[2])?.number ?? -1) list \(list.visibleIDs.contains(ids[2])) cell \(item.flatMap { account.cells[$0.id] } != nil) item \(item?.id ?? "-") cells \(account.cells.keys.sorted()))")
        if let cell = item.flatMap({ account.cells[$0.id] }) {
            let top = bed.rect(of: cell.widget).y - bed.rect(of: account.story).y
            try expect(
                top >= -2 && top < account.viewHeight,
                "and the item stands inside the story's window (\(Int(top)) of \(Int(account.viewHeight)))")
        }
        try expect(
            view.leaderState.current?.stepID == ids[2],
            "and the leader ties that node to the account")
        view.clearSelection()
        settleAccount(view)

        press(view, "s")
        try expect(view.model.pinnedStep == ids[0], "s goes to the first thing it said")
        press(view, "s")
        try expect(view.model.pinnedStep == ids[1], "and again to the next")
        press(view, "S")
        try expect(view.model.pinnedStep == ids[0], "S goes back")
        press(view, "S")
        try expect(view.model.pinnedStep == ids[0], "and stops at the first")
        view.clearSelection()

        account.focus()
        _ = brainPump(0.2)
        try expect(account.hasFocus, "the account takes the keyboard")
        _ = view.accountKey(keyval: UInt32(GDK_KEY_Down), state: 0)
        let walk = account.entries.filter { $0.isStory || $0.isResult }
        let first = walk[0].stepIDs.first
        try expect(view.model.pinnedStep == first, "Down in the account walks to its first item")
        _ = view.accountKey(keyval: UInt32(GDK_KEY_Down), state: 0)
        _ = view.accountKey(keyval: UInt32(GDK_KEY_Down), state: 0)
        try expect(
            view.model.pinnedStep == walk[2].stepIDs.first
                && account.account.item(containing: view.model.pinnedStep ?? "")?.id == walk[2].id,
            "and on down, an item at a time, a work line by its first step")
        _ = view.accountKey(keyval: UInt32(GDK_KEY_Up), state: 0)
        try expect(view.model.pinnedStep == walk[1].stepIDs.first, "Up walks back")
        _ = view.accountKey(keyval: UInt32(GDK_KEY_Return), state: 0)
        _ = brainPump(0.2)
        try expect(
            gtk_widget_has_focus(view.list!.canvas) != 0 || (!account.hasFocus && view.hasBrainFocus),
            "Enter goes on from the account, to the detail's buttons or back to the list")
        view.clearSelection()

        guard let first2 = account.entries.first(where: { $0.isSaid }), case .said(let note) = first2.kind else {
            throw SelfTestFailure("brain: the account holds no note")
        }
        var quoted: String?
        bed.host.reply = { quoted = $0 }
        view.accountReply(note.stepID)
        let wantQuote = NeuralBrowse.replyQuote(of: model.steps.first { $0.id == note.stepID }!)
        try expect(
            quoted == wantQuote && wantQuote.hasPrefix("> ") && wantQuote.hasSuffix("\n\n"),
            "Reply hands the composer a quote, every line behind a '> ' and a blank line to write under")
        let editor = PromptEditor(css: "composer", placeholder: "x")
        editor.setText("Fix", caretAtEnd: true)
        editor.vim.reset(to: "Fix", cursor: 3, mode: .normal)
        editor.insertReplyQuote(wantQuote)
        try expect(
            editor.text == "Fix\n" + wantQuote && editor.cursor == editor.text.count && editor.vim.mode == .insert,
            "which lands at the caret on a line of its own, with the caret under it in insert mode")
        editor.setText("", caretAtEnd: true)
        editor.insertReplyQuote(wantQuote)
        try expect(editor.text == wantQuote, "and in an empty box there is no blank line before it")
        try expect(
            view.model.browseState.outbox.isEmpty && bed.host.reply != nil,
            "and the quote is taken once: the brain keeps nothing waiting to be sent")

        view.accountCopy(note.stepID)
        _ = brainPump(0.1)
        try expect(
            account.cells[first2.id]?.copyButton.map { String(cString: gtk_button_get_label(ptr($0))) } == BrainWords.copied
                && clipboardText() == note.text,
            "Copy puts the note's words on the clipboard and says Copied (\(account.cells[first2.id]?.copyButton.map { String(cString: gtk_button_get_label(ptr($0))) } ?? "no button") / \(clipboardText()?.prefix(40) ?? "no clipboard"))")

        view.clearSelection()
        view.accountToggleText(first2.id)
        _ = brainPump(0.3)
        try expect(account.expandedText.contains(first2.id), "Show all opens a long note and Space does the same")
    }

    private static func clipboardText() -> String? {
        guard let display = gdk_display_get_default(), let clipboard = gdk_display_get_clipboard(display),
            let provider = gdk_clipboard_get_content(clipboard)
        else { return nil }
        var value = GValue()
        g_value_init(&value, g_type_from_name("gchararray"))
        defer { g_value_unset(&value) }
        guard gdk_content_provider_get_value(provider, &value, nil) != 0, let raw = g_value_get_string(&value)
        else { return nil }
        return String(cString: raw)
    }


    /// Nothing in the account opens or folds unless it was pressed: a second card leaves the first
    /// one and everything above it where it was, a hover opens nothing, and one key opens every line.
    private static func checkAccountFolds(
        _ view: BrainView, _ account: BrainAccount, _ expect: (Bool, String) throws -> Void
    ) throws {
        let long = account.entries.first { entry in
            if case .work(let work) = entry.kind { return work.stepIDs.count >= 3 }
            return false
        }
        guard let long, case .work(let work) = long.kind else { throw SelfTestFailure("brain: no long work line") }
        view.accountToggleAllLines()
        settleAccount(view)
        try expect(account.folds == NeuralFolds(), "folding every line puts every card away")
        view.accountToggleWork(long.id)
        settleAccount(view)
        let first = work.stepIDs[0], third = work.stepIDs[2]
        view.accountPressStep(first, double: false)
        settleAccount(view)
        let page = account.cells[long.id]?.pages.first?.page
        let scroll = account.scroll
        let top = account.entryIndex[long.id].map { account.offsets[$0] }
        view.accountPressStep(third, double: false)
        settleAccount(view)
        let pages = account.cells[long.id]?.pages ?? []
        try expect(
            pages.map(\.spec.id) == [first, third] && pages.first?.page === page,
            "a second step's card opens under it and the first one stays, the same card (\(pages.map(\.spec.id)))")
        try expect(
            abs(account.scroll - scroll) < 0.5 && account.entryIndex[long.id].map { account.offsets[$0] } == top,
            "and the page does not move under the press")
        view.accountHover(work.stepIDs[1])
        settleAccount(view)
        try expect((account.cells[long.id]?.pages.count ?? 0) == 2, "a hover opens nothing")
        view.accountHover(nil)
        view.accountPressStep(first, double: false)
        settleAccount(view)
        try expect(
            account.cells[long.id]?.pages.map(\.spec.id) == [third] && account.folds.isOpen(line: long.id),
            "a second press closes that card alone")
        view.accountToggleAllLines()
        view.accountToggleAllLines()
        settleAccount(view)
        try expect(
            account.entries.filter(\.isWork).allSatisfy { account.folds.isOpen(line: $0.id) }, "one key opens every line")
        view.accountToggleAllLines()
        settleAccount(view)
    }

    private static func checkAccountMoves(_ expect: (Bool, String) throws -> Void) throws {
        let (row, builder) = try accountRow("account")
        let bed = try BrainBed(row: row, width: 1100, key: "st-account-moves", policy: { builder.brainPolicy })
        defer { bed.close() }
        _ = brainPump(10) { bed.view.stage?.hasPicture == true }
        settleAccount(bed.view)
        let view = bed.view
        guard let account = view.account else { throw SelfTestFailure("brain: no account") }
        let model = view.model
        let steps = model.steps

        view.browse(.click(steps.first { $0.status == .failed }!.id, double: false))
        settleAccount(view)
        let cursor = view.model.pinnedStep
        let before = account.anchor()
        let workIDs = account.entries.filter(\.isWork).map(\.id)
        let other = workIDs.first { id in
            if case .work(let work)? = account.entryIndex[id].map({ account.entries[$0].kind }) {
                return !work.stepIDs.contains(cursor ?? "")
            }
            return false
        }
        if let other { view.accountToggleWork(other) }
        settleAccount(view)
        try expect(
            view.model.pinnedStep == cursor && other.map({ account.folds.isOpen(line: $0) }) == true,
            "unfolding another work line keeps the cursor where it is")
        try expect(
            account.cells.values.contains { $0.cursorPage != nil },
            "and the cursor's own card is open under its row in one column")
        if let other { view.accountToggleWork(other) }
        settleAccount(view)
        try expect(
            view.model.pinnedStep == cursor && !account.folds.isOpen(line: other ?? ""),
            "folding it again keeps it too")
        try checkAccountFolds(view, account, expect)
        if let cursor { view.browse(.click(cursor, double: false)) }
        settleAccount(view)

        try expect(account.maxScroll > 1, "the account has room to scroll")
        account.driveScroll(-1_000_000)
        try expect(
            !account.wheel(-1) && account.wheel(1),
            "a notch moving up from the top of the account goes on to the page, and one moving down is the account's")
        account.driveScroll(1_000_000)
        try expect(
            !account.wheel(1) && account.wheel(-1),
            "a notch moving down from the end goes on to the page, and one moving up is the account's")
        account.driveScroll(1_000_000)
        view.host?.scrollTurn.reset()
        let stays = [-1.0, 1, 1, 1].map { view.playScroll(.notch($0), overAccount: true) }
        try expect(
            stays.allSatisfy { $0 } && account.target == account.maxScroll,
            "a turn of the wheel that runs the account to its end stops there and leaves the page still (\(stays))")
        view.host?.scrollTurn.reset()
        let passes = [1.0, -1].map { view.playScroll(.notch($0), overAccount: true) }
        try expect(
            passes == [false, false] && account.target == account.maxScroll,
            "a turn that begins at the end is the page's, and stays the page's for a notch the account could have used")
        view.host?.scrollTurn.reset()
        view.host?.pageHeard(.notch(1))
        try expect(
            !view.playScroll(.notch(-1), overAccount: true),
            "a chat being wheeled is not caught by an account that comes under the pointer")
        view.host?.scrollTurn.reset()
        let from = account.target
        _ = view.playScroll(.notch(-0.25), overAccount: true)
        try expect(
            abs(account.target - (from - 0.25 * BrainAccount.wheelStep)) < 0.01,
            "a quarter of a notch from a fine wheel moves the account a quarter of a notch")
        view.host?.scrollTurn.reset()
        _ = view.playScroll(Gtk.ScrollEvent(kind: .moved, dy: -30, precise: true), overAccount: true)
        try expect(
            abs(account.scroll - (from - 0.25 * BrainAccount.wheelStep - 30)) < 0.01 && account.scroll == account.target,
            "a touchpad's pixels move the account with the fingers, with no ease behind them")
        view.host?.scrollTurn.reset()

        account.driveScroll(60)
        settleAccount(view)
        let held = account.anchor()
        let state = (cursor, account.folds)
        for width in [1440, 1100, 760, 1920, 1100] {
            gtk_widget_set_size_request(bed.holder, Int32(width), -1)
            gtk_window_set_default_size(ptr(bed.window), Int32(width + 40), 1000)
            _ = brainPump(1.0) { Int(gtk_widget_get_width(bed.widget)) == width }
            settleAccount(view, 1.2)
        }
        _ = brainPump(0.6)
        let after = account.anchor()
        try expect(
            view.model.pinnedStep == state.0 && account.folds == state.1 && view.phase == .open,
            "resizing across the split and the accordion keeps the cursor and what was unfolded")
        try expect(
            held?.index == after?.index || (held != nil && after != nil && abs(held!.index - after!.index) <= 1),
            "and the item at the top of the story (\(held?.index ?? -1) then \(after?.index ?? -1) of \(before?.index ?? -1))")

        BrainLogWatch.install()
        let complaints = BrainLogWatch.count
        let began = Date()
        var rounds = 0
        let ids = steps.map(\.id)
        var spent: [String: UInt64] = [:]
        func timed(_ name: String, _ body: () -> Void) {
            let start = DispatchTime.now().uptimeNanoseconds
            body()
            spent[name, default: 0] += DispatchTime.now().uptimeNanoseconds - start
        }
        let hardStop = began.addingTimeInterval(8)
        while Date().timeIntervalSince(began) < 1.5 || (rounds < 60 && Date() < hardStop) {
            let id = ids[rounds % ids.count]
            timed("hover") {
                view.accountHover(id)
                view.accountHover(ids[(rounds * 5) % ids.count])
            }
            if rounds % 3 == 0 { timed("wheel") { _ = account.wheel(rounds % 6 < 3 ? 1 : -1) } }
            if rounds % 7 == 0 { timed("choose") { view.accountChooseStep(id, fromAccount: rounds % 2 == 0) } }
            if rounds % 11 == 0, let work = workIDs.randomElement() { timed("fold") { view.accountToggleWork(work) } }
            if rounds % 13 == 0 {
                timed("text") { view.accountToggleText(account.entries[(rounds / 13) % account.entries.count].id) }
            }
            if rounds % 17 == 0 {
                timed("key") { _ = view.accountKey(keyval: UInt32(rounds % 34 == 0 ? GDK_KEY_Down : GDK_KEY_Up), state: 0) }
            }
            rounds += 1
            timed("loop") {
                while g_main_context_iteration(nil, 0) != 0 {}
            }
            Thread.sleep(forTimeInterval: 0.001)
        }
        report("brain account sweep: \(rounds) rounds " + spent.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value / 1_000_000)ms" }.joined(separator: " "))
        _ = brainPump(0.4)
        try expect(
            rounds > 50 && BrainLogWatch.count == complaints && view.phase == .open,
            "a pointer, the wheel and the keys swept over the account while its items are made and dropped, \(rounds) times, and the toolkit complained of nothing (\(BrainLogWatch.count - complaints): \(BrainLogWatch.last))")
        view.clearSelection()
        let entryCount = account.entries.count
        view.restate(view.row)
        try expect(account.entries.count == entryCount, "and a restated turn changes nothing in what it says")
    }

    private static func checkAccountLive(_ expect: (Bool, String) throws -> Void) throws {
        let (waitingRow, waitingBuilder) = try accountRow("accountwait")
        let waiting = try BrainBed(row: waitingRow, width: 1100, key: "st-account-wait", policy: { waitingBuilder.brainPolicy })
        _ = brainPump(10) { waiting.view.stage?.hasPicture == true }
        settleAccount(waiting.view)
        guard let wa = waiting.view.account else { throw SelfTestFailure("brain: no account while waiting") }
        try expect(
            wa.account.needsYou && wa.askWidget != nil && wa.askHeight > 40 && wa.entries.allSatisfy { !$0.isResult },
            "what the agent is waiting on you for is pinned above the story")
        let askRect = waiting.rect(of: wa.askWidget!)
        let storyRect = waiting.rect(of: wa.story)
        try expect(
            askRect.y < storyRect.y && askRect.y + askRect.h <= storyRect.y + 1,
            "above it and never inside it (\(Int(askRect.y)) over \(Int(storyRect.y)))")
        let askText = wa.account.askItem?.subject ?? ""
        try expect(
            !askText.isEmpty && wa.askSignature.contains(askText) && askText.contains("install-linuxapp"),
            "in the agent's own words and with the command it wants to run (\(askText))")
        var asked = false
        waiting.host.revealApproval = { asked = true }
        wa.driveScroll(80)
        _ = brainPump(0.3)
        let still = waiting.rect(of: wa.askWidget!)
        try expect(abs(still.y - askRect.y) <= 1, "and it stays where it is when the story scrolls (\(Int(askRect.y)) then \(Int(still.y)))")
        waiting.view.model.setBrowseFocus(.list)
        press(waiting.view, "a")
        try expect(
            asked && waiting.view.model.pinnedStep == wa.account.askItem?.stepID,
            "`a` goes to the ask and scrolls the transcript to the card that carries it (asked \(asked), cursor \(waiting.view.model.pinnedStep ?? "none"), ask \(wa.account.askItem?.stepID ?? "none"), phase \(waiting.view.phase), stage \(waiting.view.stage != nil), focus \(waiting.view.model.browseFocus), needsYou \(waiting.view.model.account().needsYou))")
        waiting.close()

        let (liveRow, liveBuilder) = try accountRow("accountlive")
        let live = try BrainBed(row: liveRow, width: 1100, key: "st-account-live", policy: { liveBuilder.brainPolicy })
        defer { live.close() }
        _ = brainPump(10) { live.view.stage?.hasPicture == true }
        settleAccount(live.view)
        guard let account = live.view.account else { throw SelfTestFailure("brain: no account while live") }
        try expect(
            live.view.model.stepList.isFollowing && account.folds == NeuralFolds()
                && account.cells.values.allSatisfy { $0.rows.isEmpty && $0.pages.isEmpty },
            "a running turn is followed and opens nothing by itself")
        try expect(
            account.maxScroll <= 0 || account.scroll >= account.maxScroll - 1,
            "and it sits at its end")
        if let running = live.view.model.steps.last?.id {
            live.view.browse(.click(running, double: false))
            settleAccount(live.view)
            try expect(
                account.visibleText.contains("ffmpeg") && account.cells.values.contains { !$0.pages.isEmpty },
                "going to the running step opens its card, output tail and all, under its row")
            live.view.accountJumpToLatest()
            settleAccount(live.view)
            try expect(live.view.model.stepList.isFollowing, "the way back follows it again")
        }
        account.driveScroll(-40)
        _ = brainPump(0.3)
        try expect(
            !live.view.model.stepList.isFollowing && account.pillShown,
            "a scroll up by hand stops it following and offers the way back")
        live.view.accountJumpToLatest()
        _ = brainPump(3) { !account.pillShown && (account.maxScroll <= 0 || abs(account.scroll - account.maxScroll) < 2) }
        try expect(
            live.view.model.stepList.isFollowing && !account.pillShown && (account.maxScroll <= 0 || abs(account.scroll - account.maxScroll) < 2),
            "which takes it back to the newest item (following \(live.view.model.stepList.isFollowing), pill \(account.pillShown), \(Int(account.scroll)) of \(Int(account.maxScroll)), target \(Int(account.target)))")
    }


    private static func checkAccountHuge(_ expect: (Bool, String) throws -> Void) throws {
        let (row, builder) = try accountRow("big2000")
        BrainLogWatch.install()
        let complaints = BrainLogWatch.count
        let bed = try BrainBed(row: row, width: 1440, key: "st-account-huge", policy: { builder.brainPolicy })
        defer { bed.close() }
        _ = brainPump(15) { bed.view.stage?.hasPicture == true }
        settleAccount(bed.view, 3)
        let view = bed.view
        guard let account = view.account else { throw SelfTestFailure("brain: no account") }
        let total = account.entries.count
        let resting = account.cells.values.reduce(0) { $0 + $1.widgetCount }
        try expect(
            total > 150 && account.cells.count < total / 4 && resting < 700,
            "a turn of two thousand steps is \(total) items and the account holds \(account.cells.count) of them, \(resting) widgets")
        account.resetSolveStats()
        var peakWidgets = 0
        var peakCells = 0
        var frames: [Double] = []
        var lastFrame = Date()
        for index in 0..<90 {
            account.driveScroll(index % 30 < 15 ? 160 : -90)
            while g_main_context_iteration(nil, 0) != 0 {}
            Thread.sleep(forTimeInterval: 0.004)
            let now = Date()
            frames.append(now.timeIntervalSince(lastFrame))
            lastFrame = now
            peakWidgets = max(peakWidgets, account.cells.values.reduce(0) { $0 + $1.widgetCount })
            peakCells = max(peakCells, account.cells.count)
        }
        settleAccount(view, 3)
        let solve = Double(account.solveNanoseconds) / Double(max(account.solves, 1)) / 1_000_000
        frames.sort()
        let p95 = frames[min(frames.count - 1, Int(Double(frames.count) * 0.95))]
        report(
            String(
                format: "brain account at %d items: %d cells and %d widgets at most, solve %.2f ms, frame p95 %.1f ms, scroll %.0f of %.0f",
                total, peakCells, peakWidgets, solve, p95 * 1000, account.scroll, account.total))
        try expect(
            peakCells <= 60 && peakWidgets <= 1100,
            "scrolling it never holds more than a screenful and its margins (\(peakCells) items, \(peakWidgets) widgets)")
        try expect(
            BrainLogWatch.count == complaints,
            "and no widget of it is ever laid out in less room than it asked for (\(BrainLogWatch.last))")
        try expect(solve < 6, "and laying the story out is a few milliseconds (\(String(format: "%.2f", solve)) ms)")
        try expect(account.scroll > 1000, "the wheel scrolls it a long way")
        let mid = account.entries[total / 2]
        if let step = mid.stepIDs.first {
            view.browse(.click(step, double: false))
            settleAccount(view, 3)
            try expect(
                account.cells[mid.id] != nil && view.model.pinnedStep == step,
                "and a step in the middle is found by the cursor and its item made")
        }
    }

    /// The detail card of a step that wrote a long file opens the whole of it, with line numbers
    /// and a copy button, in a reader that draws only what is in view.
    private static func checkAccountReader(_ expect: (Bool, String) throws -> Void) throws {
        let (row, builder) = try accountRow("write")
        let bed = try BrainBed(row: row, width: 1440, key: "st-reader", policy: { builder.brainPolicy })
        defer { bed.close() }
        _ = brainPump(10) { bed.view.stage?.hasPicture == true }
        settleAccount(bed.view)
        let view = bed.view
        guard let write = view.model.steps.first(where: { $0.call?.call.name == "Write" }) else {
            throw SelfTestFailure("brain: the write demo has no Write step")
        }
        view.pin(write.id)
        _ = brainPump(4) { view.readout?.page?.subject?.toggleOutput != nil }
        _ = brainPump(0.4)
        guard let readout = view.readout else { throw SelfTestFailure("brain: no readout beside the account") }
        try expect(
            readout.diffReader(of: write.id) == nil && readout.page?.subject?.toggleOutput != nil,
            "a written file's card shows its first lines and offers the whole of it")
        let before = readout.visibleText
        try expect(
            before.contains(NeuralReading.showAllLines(140)) && before.contains(NeuralReading.copyAllLabel),
            "with a button that says how many lines there are and one that copies them all")
        readout.toggleOutput()
        _ = brainPump(3) { readout.diffReader(of: write.id) != nil }
        _ = brainPump(0.4)
        guard let reader = readout.diffReader(of: write.id) else {
            throw SelfTestFailure("brain: pressing the button opened no reader")
        }
        try expect(
            reader.lineCount == 140 && reader.reading.contains("numbered=true"),
            "pressing it opens a reader of all 140 lines, numbered from one (\(reader.reading))")
        try expect(
            reader.visibleRange().count < 60 && readout.visibleText.contains(NeuralReading.showFewerLines),
            "that draws only the lines in view (\(reader.visibleRange().count) of 140) and says how to close it")
        let shown = Double(gtk_widget_get_height(reader.widget))
        let card = Double(gtk_widget_get_height(readout.page?.scroller ?? reader.widget))
        try expect(
            shown >= 200 && shown <= 640 && shown <= card,
            "and the reader fits the card it is in (\(Int(shown)) of \(Int(card)))")
        readout.toggleOutput()
        _ = brainPump(3) { readout.diffReader(of: write.id) == nil }
        try expect(
            readout.diffReader(of: write.id) == nil && readout.visibleText.contains(NeuralReading.showAllLines(140)),
            "pressing again puts the first lines back")
        let wholeFile = NeuralReading.pasteText(of: NeuralReadout.fullDiff(of: write))
        try expect(
            wholeFile.split(separator: "\n", omittingEmptySubsequences: false).count == 140
                && !wholeFile.hasPrefix("+"),
            "and Copy all puts the file itself on the pasteboard, a diff's marks only where it is an edit")
    }
}
