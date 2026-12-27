import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

enum ChatListFixtures {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func entry(
        _ id: String, on machine: String = "studio", title: String? = nil, project: String? = "pulse",
        ago: TimeInterval = 600, active: Bool = false, said: String? = nil, model: String? = "claude-opus-5",
        effort: String? = "xhigh", agentID: String? = nil, task: String? = nil, scheduled: Bool? = nil,
        expertID: String? = nil
    ) -> SessionEntry {
        SessionEntry(
            profileID: machine, profileName: machine, host: machine, backendType: .claudeCode,
            session: AgentSession(
                id: id, agentType: .claudeCode, title: title ?? "chat \(id)",
                directory: project.map { "/Users/demo/dev/\($0)" }, createdAt: now.addingTimeInterval(-ago - 60),
                updatedAt: now.addingTimeInterval(-ago), isActive: active, model: model,
                reasoningEffort: effort, agentTask: task, agentID: agentID, isScheduled: scheduled,
                lastWords: said, expertID: expertID))
    }

    static func row(
        _ entry: SessionEntry, presence: SessionPresence = .unobserved, unread: Bool = false,
        saved: Bool = false, pinned: Bool = false, unreachable: Bool = false, observedAt: Date? = nil,
        at moment: Date = now
    ) -> SessionRowModel {
        SessionRowModel(
            entry: entry, unreachable: unreachable, unread: unread, saved: saved, pinned: pinned,
            presence: presence, observedAt: observedAt, now: moment)
    }

    static func ids(_ rows: [SessionRowModel]) -> [String] { rows.map(\.entry.session.id) }
}

@Suite("Chat list filter, scope and matcher")
struct ChatListFilterTests {
    typealias F = ChatListFixtures

    private var fleet: [SessionRowModel] {
        [
            F.row(F.entry("asking"), presence: .awaitingApproval),
            F.row(F.entry("stuck", project: "infra"), presence: .stalled(tasks: 1)),
            F.row(F.entry("working", active: true)),
            F.row(F.entry("carrying"), presence: .background(tasks: 1)),
            F.row(F.entry("unread", said: "Done."), unread: true),
            F.row(F.entry("failed-unread"), presence: .failed, unread: true),
            F.row(F.entry("read")),
            F.row(F.entry("away", on: "workshop"), unread: true, unreachable: true, observedAt: F.now),
            F.row(F.entry("other", on: "workshop", project: "acme")),
        ]
    }

    @Test("A state bucket is the section a row is filed under")
    func buckets() {
        #expect(ChatStateBucket.of(.awaitingApproval) == .needsYou)
        #expect(ChatStateBucket.of(.stalled(tasks: 1)) == .needsYou)
        #expect(ChatStateBucket.of(.live) == .working)
        #expect(ChatStateBucket.of(.background(tasks: 2)) == .working)
        for state in [SessionRowState.idle, .failed, .offline] {
            #expect(ChatStateBucket.of(state) == nil)
        }
    }

    @Test("No facet keeps every row; the facets admit a row that is any of them")
    func facetsAreAUnion() {
        let all = ChatListNarrowing.apply(fleet, scope: .all, filter: .none)
        #expect(all.rows.count == fleet.count)
        #expect(all.candidates == fleet.count)

        let needs = ChatListNarrowing.apply(fleet, scope: .all, filter: ChatListFilter(states: [.needsYou]))
        #expect(F.ids(needs.rows) == ["asking", "stuck"])

        let working = ChatListNarrowing.apply(fleet, scope: .all, filter: ChatListFilter(states: [.working]))
        #expect(F.ids(working.rows) == ["working", "carrying"])

        let unread = ChatListNarrowing.apply(fleet, scope: .all, filter: ChatListFilter(unreadOnly: true))
        #expect(
            F.ids(unread.rows) == ["unread"],
            "unread is the dot: a failed or offline row is counted by the state in its column")

        let wants = ChatListNarrowing.apply(
            fleet, scope: .all, filter: ChatListFilter(states: [.needsYou], unreadOnly: true))
        #expect(F.ids(wants.rows) == ["asking", "stuck", "unread"])
    }

    @Test("A scope is where the list is, and counts are out of it")
    func scopes() {
        let machine = ChatListNarrowing.apply(fleet, scope: .machine(profileID: "workshop"), filter: .none)
        #expect(F.ids(machine.rows) == ["away", "other"])
        #expect(machine.candidates == 2)
        #expect(!machine.vocabulary.namesServer, "a list on one machine never names it on every row")

        let project = ProjectScope(profileID: "studio", directory: "/Users/demo/dev/infra")
        let scoped = ChatListNarrowing.apply(fleet, scope: .project(project), filter: .none)
        #expect(F.ids(scoped.rows) == ["stuck"])

        let narrowed = ChatListNarrowing.apply(
            fleet, scope: .machine(profileID: "studio"), filter: ChatListFilter(unreadOnly: true))
        #expect(narrowed.rows.count == 1)
        #expect(narrowed.candidates == 7)
        #expect(narrowed.outsideNeedsYou == 2, "the two waiting chats on studio are outside Unread")
    }

    @Test("The words find the title, project, machine, agent and step, folded")
    func matcherFields() {
        let rows = [
            F.row(F.entry("a", title: "Résumé parser", project: "Café-app")),
            F.row(F.entry("b", on: "Work-Mac", title: "Plain")),
            F.row(F.entry("c", title: "Busy", active: true, task: "Running swift test")),
            F.row(F.entry("d", title: "Quiet", said: "Shipped the tokenizer"), unread: true),
            F.row(F.entry("e", title: "Ten minutes", ago: 300)),
        ]
        func found(_ text: String) -> [String] {
            F.ids(ChatListNarrowing.apply(rows, scope: .all, filter: ChatListFilter(text: text)).rows)
        }
        #expect(found("resume") == ["a"], "accents are set aside")
        #expect(found("CAFE") == ["a"], "case is set aside")
        #expect(found("work-mac") == ["b"])
        #expect(found("swift test") == ["c"], "a working turn's step is searched")
        #expect(found("tokenizer").isEmpty, "the last answer goes when the chat is read, so it is never searched")
        #expect(found("5m").isEmpty, "the age is never searched")
        #expect(found("dev").isEmpty, "the folder path is never searched")
        #expect(found("claude code").count == rows.count, "the agent is searched")
        #expect(found("plain work").count == 1, "every word must be found, in any field")
        #expect(found("   ") == F.ids(rows), "blank words are no filter")
        #expect(found("parsercafe").isEmpty, "a needle never spans the end of one field and the start of the next")
    }

    @Test("A chat being read stays in the list whatever the facets say, but not past the words")
    func heldRows() {
        let key = SessionPinStore.key("studio", "read")
        let kept = ChatListNarrowing.apply(
            fleet, scope: .all, filter: ChatListFilter(unreadOnly: true), held: [key])
        #expect(F.ids(kept.rows) == ["unread", "read"])
        let typed = ChatListNarrowing.apply(
            fleet, scope: .all, filter: ChatListFilter(unreadOnly: true, text: "nothing like it"), held: [key])
        #expect(typed.rows.isEmpty)
    }

    @Test("The status line names the filter and counts matched of candidates")
    func statusLine() {
        let narrowed = ChatListNarrowing.apply(
            fleet, scope: .machine(profileID: "studio"), filter: ChatListFilter(unreadOnly: true))
        let status = ChatListStatus.reading(
            filter: ChatListFilter(unreadOnly: true), scopeTitle: "studio", narrowed: narrowed)
        #expect(status?.line == "Unread · studio · 1 of 7")
        #expect(status?.outsideLine == "2 need you outside this filter")
        #expect(status?.emptyLine == "Nothing matches Unread · studio")
        #expect(ChatListStatus.reading(filter: .none, scopeTitle: "studio", narrowed: narrowed) == nil)

        let typed = ChatListStatus.reading(
            filter: ChatListFilter(states: [.needsYou, .working], unreadOnly: true, text: " auth "),
            scopeTitle: nil, matched: 3, candidates: 1204, outsideNeedsYou: 1)
        #expect(typed?.line == "Needs you, working or unread · “auth” · 3 of 1,204")
        #expect(typed?.outsideLine == "1 needs you outside this filter")
    }

    @Test("A filter toggles a facet and keeps its words apart from what a view saves")
    func toggling() {
        var filter = ChatListFilter(text: "auth")
        filter.toggle(.needsYou)
        #expect(filter.states == [.needsYou])
        filter.toggle(.needsYou)
        #expect(filter.states.isEmpty)
        #expect(filter.isActive)
        #expect(!filter.narrows)
        #expect(filter.facets == ChatListFilter())
        #expect(!ChatListFilter(text: "  ").isActive)
    }

    @Test("A scope says where it is, and a gone machine says so")
    func scopeTitles() {
        let names = ["studio": "Studio"]
        #expect(ChatListScope.all.title { names[$0] } == "All chats")
        #expect(ChatListScope.machine(profileID: "studio").title { names[$0] } == "Studio")
        #expect(ChatListScope.machine(profileID: "gone").title { names[$0] } == "A machine that is gone")
        let project = ProjectScope(profileID: "studio", directory: "/Users/demo/dev/pulse")
        #expect(ChatListScope.project(project).title { names[$0] } == "pulse on Studio")
        let data = try? JSONEncoder().encode(ChatListScope.project(project))
        #expect(data.flatMap { try? JSONDecoder().decode(ChatListScope.self, from: $0) } == .project(project))
    }
}

@Suite("Chat list vocabulary over the matched rows")
struct ChatListVocabularyTests {
    typealias F = ChatListFixtures

    @Test("The model most rows run is unsaid on them and said on every other row")
    func dominantModel() {
        var rows = (0..<9).map { F.row(F.entry("o\($0)")) }
        rows.append(F.row(F.entry("s", model: "claude-sonnet-5", effort: "high")))
        rows.append(F.row(F.entry("e", effort: "high")))
        let vocabulary = ChatListVocabulary(rows: rows)
        #expect(vocabulary.dominant == .init(model: "claude-opus-5", effort: "xhigh"))
        #expect(!vocabulary.namesModel(of: rows[0]))
        #expect(vocabulary.namesModel(of: rows[9]), "another model says itself")
        #expect(vocabulary.namesModel(of: rows[10]), "the same model at another effort says itself")
    }

    @Test("One chat on another model brings back its own chip, not everyone's")
    func oneOutlier() {
        var rows = (0..<1799).map { F.row(F.entry("o\($0)")) }
        rows.append(F.row(F.entry("odd", model: "claude-fable-5")))
        let vocabulary = ChatListVocabulary(rows: rows)
        #expect(rows.filter { vocabulary.namesModel(of: $0) }.count == 1)
    }

    @Test("Without a majority every chip is said")
    func noMajority() {
        let rows = [
            F.row(F.entry("a")), F.row(F.entry("b", model: "claude-sonnet-5")),
            F.row(F.entry("c", model: "claude-fable-5")), F.row(F.entry("d", model: nil)),
        ]
        let vocabulary = ChatListVocabulary(rows: rows)
        #expect(vocabulary.dominant == nil)
        #expect(rows.allSatisfy { vocabulary.namesModel(of: $0) })
        #expect(ChatListVocabulary.full.namesModel(of: rows[0]))
    }

    @Test("A filtered list on one machine drops the machine; the fleet would name it")
    func matchedSet() {
        let rows = [F.row(F.entry("a")), F.row(F.entry("b", on: "workshop"))]
        #expect(ChatListVocabulary(rows: rows).namesServer)
        let narrowed = ChatListNarrowing.apply(rows, scope: .all, filter: ChatListFilter(text: "workshop"))
        #expect(!narrowed.vocabulary.namesServer)
    }
}

@Suite("What a row says when it has news")
struct ChatRowNewsTruthTests {
    typealias F = ChatListFixtures

    @Test("An unread finish with nothing to quote has no news line")
    func noFinished() {
        #expect(ChatRowNews.reading(for: F.row(F.entry("a"), unread: true)) == nil)
        #expect(ChatRowNews.reading(for: F.row(F.entry("a", said: "Done."), unread: true))?.voice == .said)
    }

    @Test("Offline says when the machine was last heard, and the figure keeps growing")
    func lastHeard() {
        let heard = F.now.addingTimeInterval(-300)
        let entry = F.entry("away", ago: 7200)
        let row = F.row(entry, unreachable: true, observedAt: heard, at: F.now)
        #expect(row.figure == "1h ago", "the age column freezes at the last reading")
        #expect(row.lastHeard == "5m")
        #expect(ChatRowNews.reading(for: row)?.lead == "Last heard 5m ago")

        var cache = SessionRowModelCache()
        cache.beginPass()
        let first = cache.model(
            for: entry, unreachable: true, unread: false, saved: false, pinned: false,
            presence: .unobserved, observedAt: heard, now: F.now)
        cache.beginPass()
        let later = cache.model(
            for: entry, unreachable: true, unread: false, saved: false, pinned: false,
            presence: .unobserved, observedAt: heard, now: F.now.addingTimeInterval(3600))
        #expect(first.lastHeard == "5m")
        #expect(later.lastHeard == "1h", "a cached row must not say 5m ago for good")
        #expect(later.figure == first.figure)

        let unknown = F.row(entry, unreachable: true, observedAt: nil)
        #expect(unknown.lastHeard == nil)
        #expect(ChatRowNews.reading(for: unknown)?.voice == .away)
        #expect(F.row(entry).lastHeard == nil, "a machine that answers was heard just now")
    }

    @Test("The machine and the agent are two facts, so a narrow row can drop the agent alone")
    func originSplit() {
        let row = F.row(F.entry("a"))
        let facets = row.facets(.full)
        #expect(facets.server == "studio")
        #expect(facets.agent == "Claude")
        #expect(facets.origin == "studio · Claude")
        let quiet = row.facets(ChatListVocabulary(namesServer: false, namesBackend: false))
        #expect(quiet.server == nil && quiet.agent == nil)
        let bare = F.row(F.entry("b", project: nil)).facets(ChatListVocabulary(namesServer: false, namesBackend: false))
        #expect(bare.server == "studio", "a row with nothing on its left names its machine")
    }

    @Test("A pick written on this device is read by the next walk, kept or not")
    func picksAreKept() {
        let entry = F.entry("pick-kept", model: "claude-opus-5", effort: "xhigh")
        let key = "\(entry.profileID)/\(entry.session.id)"
        defer { EffortPreferenceStore.setEffort(nil, forKey: key) }
        #expect(ChatListVocabulary.ModelRun.reading(entry)?.effort == "xhigh")
        EffortPreferenceStore.setEffort("ultracode", forKey: key)
        #expect(ChatListVocabulary.ModelRun.reading(entry)?.effort == "ultracode")
        ChatPicks.forget()
        #expect(ChatListVocabulary.ModelRun.reading(entry)?.effort == "ultracode")
    }
}
