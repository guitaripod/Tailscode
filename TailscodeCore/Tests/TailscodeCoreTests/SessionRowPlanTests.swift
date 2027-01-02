import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a row says under a preset and at a width")
struct SessionRowPlanTests {
    typealias F = ChatListFixtures

    private let chip = ModelChip(name: "opus", family: nil, effort: "ultracode")

    private func plan(
        _ preset: ChatRowPreset = .standard, row: SessionRowModel? = nil,
        vocabulary: ChatListVocabulary = .full, section: SessionSection? = .recent
    ) -> SessionRowPlan {
        let row = row ?? F.row(F.entry("a", said: "Done."), unread: true, saved: true, pinned: true)
        return SessionRowPlan.eligible(
            row, preset: preset, vocabulary: vocabulary, section: section,
            news: ChatRowNews.reading(for: row), chip: chip)
    }

    /// One point per character, so a test reads widths off the words.
    private func measure(_ plan: SessionRowPlan, title: String = "chat a", age: String = "10m") -> SessionRowPlan.Measure {
        SessionRowPlan.Measure(
            title: Double(title.count),
            marks: { line in Double(line.marks.count * 4 + (line.master ? 4 : 0)) },
            meta: { meta in
                var words = [meta.project, meta.server, meta.agent].compactMap { $0 }
                if let chip = meta.chip { words.append(meta.saysEffort ? "\(chip.name) \(chip.effort ?? "")" : chip.name) }
                return Double(words.joined(separator: " · ").count)
            },
            figure: Double(age.count + 2), projectFloor: 6)
    }

    @Test("Detailed says every fact; Two lines keeps the news and the place and gives up the chrome")
    func presets() {
        let standard = plan(.standard)
        #expect(standard.marks == [.pinned, .saved])
        #expect(standard.chip == chip)
        #expect(standard.agent == "Claude")
        #expect(standard.server == "studio")
        #expect(standard.news?.voice == .said)

        let compact = plan(.compact)
        #expect(compact.marks == [.pinned, .saved], "a preset never hides a pin, a bookmark or a schedule")
        #expect(compact.chip == nil)
        #expect(compact.agent == nil)
        #expect(compact.project == "pulse")
        #expect(compact.server == "studio")
        #expect(compact.news?.voice == .said, "the quote is the news Two lines exists to keep")
        let lines = compact.fitted(contentWidth: 400, largeType: false, measure: measure(compact)).newsLines
        #expect(lines == 1)
        #expect(standard.fitted(contentWidth: 400, largeType: false, measure: measure(standard)).newsLines == 2)

        let bare = F.row(F.entry("b", project: nil))
        let quiet = ChatListVocabulary(namesServer: false, namesBackend: true)
        let compactBare = plan(.compact, row: bare, vocabulary: quiet)
        #expect(compactBare.server == "studio", "a compact row with no project and no agent still says where it is")
    }

    @Test("The four looks are four shapes, and each is taller than the one before it")
    func shapes() {
        let order: [ChatRowPreset] = [.line, .compact, .standard, .roomy]
        #expect(ChatRowPreset.allCases == order)
        #expect(ChatRowPreset(rawValue: "standard") == .standard && ChatRowPreset(rawValue: "compact") == .compact)
        let faces = order.map(\.shape.face)
        #expect(faces == faces.sorted() && Set(faces).count == 4)
        func words(_ preset: ChatRowPreset, _ row: SessionRowModel) -> Int {
            let plan = plan(preset, row: row)
            let fitted = plan.fitted(contentWidth: 400, largeType: false, measure: measure(plan))
            return preset.shape.titleLines + fitted.newsLines + (fitted.drawsMeta ? 1 : 0)
        }
        let answered = F.row(F.entry("a", said: "Done."), unread: true)
        let read = F.row(F.entry("b"))
        #expect(order.map { words($0, answered) } == [1, 2, 4, 8])
        #expect(order.map { words($0, read) } == [1, 2, 2, 3])
    }

    @Test("One line keeps a question and a failure in words and nothing else")
    func oneLineNews() {
        func kept(_ voice: ChatRowNews.Voice) -> Bool {
            ChatRowPreset.line.keeps(ChatRowNews(lead: "x", voice: voice)) != nil
        }
        #expect(kept(.asking) && kept(.failed))
        #expect(!kept(.working) && !kept(.away) && !kept(.said))
        for preset in ChatRowPreset.allCases where preset != .line {
            #expect(preset.keeps(ChatRowNews(lead: "x", voice: .said)) != nil)
        }
    }

    @Test("One line says the project after the title only while both fit whole")
    func projectBeside() {
        let plan = plan(.line, row: F.row(F.entry("a")))
        let wide = plan.fitted(contentWidth: 60, largeType: false, measure: measure(plan))
        #expect(wide.projectBeside && wide.meta.project == "pulse" && !wide.drawsMeta)
        let tight = plan.fitted(contentWidth: 20, largeType: false, measure: measure(plan))
        #expect(!tight.projectBeside && tight.meta.project == nil && !tight.drawsMeta)
        let large = plan.fitted(contentWidth: 60, largeType: true, measure: measure(plan))
        #expect(large.drawsMeta && large.figureInline && large.meta.project == "pulse")
    }

    @Test("A look with one time says when a chat at rest moved and how long one at work has been at it")
    func oneTime() {
        let plain = F.entry("a")
        var session = plain.session
        session.workedSeconds = 3600
        let entry = SessionEntry(
            profileID: plain.profileID, profileName: plain.profileName, host: plain.host,
            backendType: plain.backendType, session: session)
        for preset in [ChatRowPreset.line, .compact] {
            let rest = plan(preset, row: F.row(entry))
            #expect(rest.figure == F.row(entry).time.moved && rest.moved == nil)
            let busy = F.row(entry, presence: .running("Editing"))
            #expect(plan(preset, row: busy).figure == busy.time.figure)
        }
        #expect(plan(.standard, row: F.row(entry)).figure == F.row(entry).time.worked)
    }

    @Test("A preview counts whole rows, its chats coming round again")
    func previewFits() {
        #expect(ChatLookPreview.fits([10, 20], in: 65) == 4)
        #expect(ChatLookPreview.fits([10], in: 9) == 0)
        #expect(ChatLookPreview.fits([], in: 90) == 0 && ChatLookPreview.fits([0], in: 90) == 0)
        #expect(ChatLookPreview.rows().count == 14, "every previewed chat is in the fixture")
        #expect(ChatLookPreview.rows().first?.news?.voice == .asking)
    }

    @Test("The chip is unsaid where the listing's dominant model says it")
    func dominantChip() {
        let rows = (0..<5).map { F.row(F.entry("o\($0)")) }
        let vocabulary = ChatListVocabulary(rows: rows)
        #expect(plan(row: rows[0], vocabulary: vocabulary).chip == nil)
        let odd = F.row(F.entry("odd", model: "claude-fable-5"))
        #expect(plan(row: odd, vocabulary: vocabulary).chip == chip)
    }

    @Test("A master's chat wears the mark where the agent and the model are said")
    func masterMark() {
        let row = F.row(F.entry("m", expertID: "release-captain"))
        #expect(plan(.standard, row: row).master)
        #expect(!plan(.compact, row: row).master)
    }

    @Test("A narrow row gives up whole facts in one order and never the age")
    func metaLadder() {
        let plan = plan()
        let ladder = plan.metaLadder
        #expect(ladder.count == 5)
        #expect(ladder[0].saysEffort && ladder[0].chip != nil)
        #expect(!ladder[1].saysEffort && ladder[1].chip != nil, "the effort goes first")
        #expect(ladder[2].chip == nil && ladder[2].agent != nil, "then the model")
        #expect(ladder[3].agent == nil && ladder[3].server != nil, "then the agent, keeping the machine")
        #expect(ladder[4].server == nil && ladder[4].project == "pulse", "then the machine, leaving the project")

        let wide = plan.fitted(contentWidth: 200, largeType: false, measure: measure(plan))
        #expect(wide.meta == ladder[0])
        let room = Double("pulse · studio · Claude".count + 5)
        let narrower = plan.fitted(contentWidth: room, largeType: false, measure: measure(plan))
        #expect(narrower.meta == ladder[2])
        let cut = plan.fitted(contentWidth: 12, largeType: false, measure: measure(plan))
        #expect(cut.meta == ladder[4], "the project is cut once nothing else is left to give up")
        let tiny = plan.fitted(contentWidth: 9, largeType: false, measure: measure(plan))
        #expect(
            tiny.meta.project == nil && tiny.meta.server == nil,
            "below a few letters the project is dropped whole rather than printed as two")
    }

    @Test("The marks after a title give way before the title drops under its floor; the pin never does")
    func titleLadder() {
        let entry = F.entry("t", title: String(repeating: "x", count: 200), scheduled: true, expertID: "captain")
        let row = F.row(entry, saved: true, pinned: true)
        let plan = plan(row: row)
        #expect(plan.titleLadder.map(\.marks) == [
            [.pinned, .saved, .scheduled], [.pinned, .saved, .scheduled], [.pinned, .scheduled], [.pinned],
        ])
        #expect(plan.titleLadder.map(\.master) == [true, false, false, false])
        let measure = measure(plan, title: entry.session.title)
        #expect(plan.fitted(contentWidth: 200, largeType: false, measure: measure).title == plan.titleLadder[0])
        #expect(plan.fitted(contentWidth: 100, largeType: false, measure: measure).title == plan.titleLadder[2])
        #expect(plan.fitted(contentWidth: 95, largeType: false, measure: measure).title.marks == [.pinned])
        #expect(plan.fitted(contentWidth: 20, largeType: false, measure: measure).title.marks == [.pinned])
    }

    @Test("At the largest type the chrome goes, the age joins the words and the quote may take four lines")
    func largeType() {
        let plan = plan()
        let fitted = plan.fitted(contentWidth: 120, largeType: true, measure: measure(plan))
        #expect(fitted.figureInline)
        #expect(fitted.meta.chip == nil)
        #expect(fitted.meta.project == "pulse" && fitted.meta.agent == "Claude")
        #expect(fitted.newsLines == 4)
        #expect(fitted.title == plan.titleLadder[0])
    }
}

@Suite("RECENT order and landmarks")
struct ChatListGroupingTests {
    typealias F = ChatListFixtures

    private var rows: [SessionRowModel] {
        [
            F.row(F.entry("now", ago: 60)), F.row(F.entry("hour", ago: 3600)),
            F.row(F.entry("week", ago: 4 * 86_400)), F.row(F.entry("asking", ago: 30), presence: .awaitingApproval),
        ]
    }

    @Test("Oldest first turns RECENT round and leaves the sections above it")
    func oldestFirst() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let newest = groupIntoListSections(rows, now: F.now, calendar: calendar)
        let oldest = groupIntoListSections(
            rows, now: F.now, calendar: calendar,
            grouping: ChatListGrouping(recentOrder: .oldestFirst, landmarks: true))
        #expect(newest.first?.0 == .needsYou && oldest.first?.0 == .needsYou)
        #expect(newest.dropFirst().flatMap { F.ids($0.1) } == ["now", "hour", "week"])
        #expect(oldest.dropFirst().flatMap { F.ids($0.1) } == ["week", "hour", "now"])
        #expect(oldest.last?.0 == .recent(.today) || oldest.last?.0 == .recent(.yesterday))
    }

    @Test("Without landmarks RECENT is one heading")
    func undivided() {
        let one = groupIntoListSections(
            rows, now: F.now, grouping: ChatListGrouping(recentOrder: .newestFirst, landmarks: false))
        #expect(one.map(\.0) == [.needsYou, .recent(.undivided)])
        #expect(one.last?.0.title == "RECENT")
        #expect(one.last?.0.key == "recent")
        #expect(one.last?.0.board == .recent)
        let reversed = groupIntoListSections(
            rows, now: F.now, grouping: ChatListGrouping(recentOrder: .oldestFirst, landmarks: false))
        #expect(F.ids(reversed.last?.1 ?? []) == ["week", "hour", "now"])
    }
}
