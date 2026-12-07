import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Chat list lens, views, facet counts and places")
struct ChatListLensTests {
    typealias F = ChatListFixtures

    private var fleet: [SessionRowModel] {
        [
            F.row(F.entry("asking", project: "crucible", ago: 60), presence: .awaitingApproval),
            F.row(F.entry("working", project: "crucible", ago: 120, active: true)),
            F.row(F.entry("unread", title: "Crucible store", project: "pulse", ago: 300, said: "Done."), unread: true),
            F.row(F.entry("read", project: "pulse", ago: 900)),
            F.row(F.entry("loose", project: nil, ago: 30)),
            F.row(F.entry("away", on: "workshop", project: "acme", ago: 40), unread: true),
            F.row(F.entry("tonight", on: "workshop", project: "tonight", ago: 4000), presence: .stalled(tasks: 1)),
        ]
    }

    private func name(_ id: String) -> String? { ["studio": "Studio", "workshop": "Workshop"][id] }

    @Test("Two lenses read alike when the words differ only in case, accents and spacing")
    func readsLike() {
        let a = ChatListLens(scope: .machine(profileID: "studio"), filter: ChatListFilter(states: [.working], text: "Crücible  store"))
        let b = ChatListLens(scope: .machine(profileID: "studio"), filter: ChatListFilter(states: [.working], text: " crucible store "))
        #expect(a.reads(like: b))
        #expect(!a.reads(like: b.placed(.all)))
        #expect(!a.reads(like: b.togglingUnread()))
        #expect(!a.reads(like: b.toggling(.needsYou)))
        #expect(ChatListLens.everything.reads(like: ChatListLens(filter: ChatListFilter(text: "   "))))
        #expect(!ChatListLens.everything.narrows)
        #expect(a.cleared == ChatListLens(scope: .machine(profileID: "studio")))
    }

    @Test("One view reads as on at a time, and pressing the view on is the way back to every chat")
    func activeAndPressing() {
        let words = SavedChatView(name: "crucible", states: [], unreadOnly: false, text: "crucible", scope: nil, scopeTitle: nil)
        let triage = SavedChatView(
            name: "Triage", states: [.needsYou], unreadOnly: true, scope: .machine(profileID: "studio"), scopeTitle: "Studio")
        let views = [words, triage]
        #expect(ChatListViews.active(views, lens: .everything) == nil, "a list of every chat shows no view")
        let typed = ChatListLens(filter: ChatListFilter(text: "Crucible"))
        #expect(ChatListViews.active(views, lens: typed)?.id == words.id, "typing a view's words is showing it")
        #expect(ChatListViews.pressing(words, from: .everything).reads(like: words.lens))
        #expect(ChatListViews.pressing(words, from: typed) == .everything)
        #expect(ChatListViews.pressing(triage, from: typed).reads(like: triage.lens), "another view replaces the one on")
        #expect(ChatListViews.controlTitle(views, lens: triage.lens) == "Triage")
        #expect(ChatListViews.controlTitle(views, lens: ChatListLens(filter: ChatListFilter(unreadOnly: true))) == "Unread")
        #expect(ChatListViews.controlTitle(views, lens: .everything) == "Filter")
    }

    @Test("A view says what it narrows by, and names a machine that went by the name it had")
    func detail() {
        let project = ProjectScope(profileID: "studio", directory: "/Users/demo/dev/crucible")
        let view = SavedChatView(
            name: "C", states: [.needsYou], unreadOnly: false, text: "store", scope: .project(project),
            scopeTitle: "crucible on Studio")
        #expect(
            ChatListViews.detail(view, profiles: ["studio"], projects: [project], serverName: name)
                == "Needs you · “store” · crucible on Studio")
        let gone = SavedChatView(
            name: "W", states: [], unreadOnly: true, scope: .machine(profileID: "old"), scopeTitle: "Old Mac")
        #expect(ChatListViews.detail(gone, profiles: ["studio"], projects: [], serverName: name) == "Old Mac is no longer set up")
        #expect(gone.lens.summary(serverName: name, scopeTitle: gone.scopeTitle) == "Unread · Old Mac")
    }

    @Test("A new view is offered a name from its words, facets and place")
    func suggestedName() {
        let project = ProjectScope(profileID: "studio", directory: "/Users/demo/dev/crucible")
        #expect(ChatListLens(filter: ChatListFilter(text: " crucible ")).suggestedName(serverName: name) == "crucible")
        #expect(
            ChatListLens(scope: .machine(profileID: "studio"), filter: ChatListFilter(states: [.needsYou]))
                .suggestedName(serverName: name) == "Needs you · Studio")
        #expect(
            ChatListLens(scope: .project(project), filter: ChatListFilter(unreadOnly: true))
                .suggestedName(serverName: name) == "Unread · crucible")
    }

    @Test("Each facet is counted in the place with the words typed, whatever facets are on")
    func counts() {
        let all = ChatListNarrowing.apply(fleet, scope: .all, filter: .none)
        #expect(all.counts.states == ChatListFacetCounts(needsYou: 2, working: 1, unread: 2))
        let studio = ChatListNarrowing.apply(
            fleet, scope: .machine(profileID: "studio"), filter: ChatListFilter(unreadOnly: true))
        #expect(studio.counts.states == ChatListFacetCounts(needsYou: 1, working: 1, unread: 1))
        #expect(F.ids(studio.rows) == ["unread"])
        #expect(studio.outsideNeedsYou == 1)
        let worded = ChatListNarrowing.apply(fleet, scope: .all, filter: ChatListFilter(text: "crucible"))
        #expect(worded.counts.states == ChatListFacetCounts(needsYou: 1, working: 1, unread: 1))
        #expect(F.ids(worded.rows) == ["asking", "working", "unread"])
        #expect(all.counts.models == ["Opus": 7] && all.counts.efforts == ["xhigh": 7])
    }

    @Test("Places count what the filter keeps there, and offer the most recently busy projects of the machine")
    func places() {
        let unread = ChatListLens(filter: ChatListFilter(unreadOnly: true))
        let everywhere = ChatListPlaces.reading(fleet, lens: unread)
        #expect(everywhere.all == 2)
        #expect(everywhere.machines == ["studio": 1, "workshop": 1])
        #expect(everywhere.projects.map(\.scope.name) == ["acme", "crucible", "pulse", "tonight"])
        #expect(everywhere.projects.map(\.count) == [1, 0, 1, 0])

        let studio = ChatListPlaces.reading(fleet, lens: ChatListLens(scope: .machine(profileID: "studio")))
        #expect(studio.projects.map(\.scope.name) == ["crucible", "pulse"], "the machine's own projects, no loose chats")
        #expect(studio.projects.map(\.count) == [2, 2])

        let tonight = ProjectScope(profileID: "workshop", directory: "/Users/demo/dev/tonight")
        let held = ChatListPlaces.reading(fleet, lens: ChatListLens(scope: .project(tonight)), limit: 1)
        #expect(held.projects.map(\.scope) == [tonight], "the project the list is on is always offered")
    }

    private var runs: [SessionRowModel] {
        [
            F.row(F.entry("opus-x", active: true, model: "opus", effort: "xhigh")),
            F.row(F.entry("opus1m-high", model: "opus[1m]", effort: "high")),
            F.row(F.entry("opus48-max", model: "claude-opus-4-8", effort: "MAX"), unread: true),
            F.row(F.entry("sonnet-high", active: true, model: "sonnet", effort: "high")),
            F.row(F.entry("local", model: "llama-swap/pennyroyal", effort: "default")),
            F.row(F.entry("unknown", model: nil, effort: nil)),
            F.row(F.entry("server-pick", model: "default", effort: "think")),
        ]
    }

    @Test("A chat is filed by its model family and its level, and a level that names none is filed nowhere")
    func filedRuns() {
        #expect(runs.map(\.modelFacet) == ["Opus", "Opus", "Opus", "Sonnet", "pennyroyal", nil, nil])
        #expect(runs.map(\.effortFacet) == ["xhigh", "high", "max", "high", nil, nil, "think"])
        #expect(ChatModelFacet.ordered(efforts: ["ultracode", "high", "low", "xhigh", "max", "medium"])
            == ["low", "medium", "high", "xhigh", "max", "ultracode"])
    }

    @Test("Models and efforts narrow what the state facets keep, each kept value an either-or")
    func modelAndEffort() {
        let opus = ChatListNarrowing.apply(runs, scope: .all, filter: ChatListFilter(models: ["Opus"]))
        #expect(F.ids(opus.rows) == ["opus-x", "opus1m-high", "opus48-max"])
        #expect(opus.counts.models == ["Opus": 3, "Sonnet": 1, "pennyroyal": 1])
        #expect(opus.counts.efforts == ["xhigh": 1, "high": 2, "max": 1, "think": 1])
        let high = ChatListNarrowing.apply(
            runs, scope: .all, filter: ChatListFilter(models: ["Opus", "Sonnet"], efforts: ["high"]))
        #expect(F.ids(high.rows) == ["opus1m-high", "sonnet-high"])
        let working = ChatListNarrowing.apply(
            runs, scope: .all, filter: ChatListFilter(states: [.working], unreadOnly: true, models: ["Opus"]))
        #expect(F.ids(working.rows) == ["opus-x", "opus48-max"])
        let filter = ChatListFilter(states: [.working], models: ["Sonnet", "Opus"], efforts: ["xhigh", "high"])
        #expect(filter.facetTitle == "Working · Opus or Sonnet · high or xhigh")
        #expect(ChatListLens(filter: filter).suggestedName(serverName: name) == "Working · Opus or Sonnet · high or xhigh")
        #expect(!ChatListLens(filter: filter).reads(like: ChatListLens(filter: filter).toggling(model: "Opus")))
        #expect(ChatListLens(filter: filter).toggling(effort: "high").filter.efforts == ["xhigh"])
    }

    @Test("A control offers the busiest models first and keeps the ones on, and the efforts in order")
    func choices() {
        let counts = ChatListFacetCounts(
            models: ["Opus": 9, "Sonnet": 4, "Haiku": 1], efforts: ["max": 2, "low": 1, "think": 3, "typo": 1])
        let on = ChatListFilter(models: ["Fable"], efforts: ["ultracode"])
        #expect(counts.modelChoices(keeping: on, limit: 2) == ["Opus", "Sonnet", "Fable"])
        #expect(counts.effortChoices(keeping: on) == ["low", "max", "ultracode", "think"])
    }

    @Test("A view keeps its models and efforts, and one saved before them reads as having none")
    func viewKeepsRuns() throws {
        let view = SavedChatView(
            name: "Deep", states: [], unreadOnly: false, models: ["Opus"], efforts: ["max", "ultracode"],
            scope: nil, scopeTitle: nil)
        let back = try JSONDecoder().decode(SavedChatView.self, from: JSONEncoder().encode(view))
        #expect(back == view)
        #expect(back.lens.filter.narrows)
        let older = try JSONDecoder().decode(
            SavedChatView.self, from: Data(#"{"id":"a","name":"Old","states":[],"unreadOnly":true}"#.utf8))
        #expect(older.models.isEmpty && older.efforts.isEmpty)
    }
}

private extension ChatListFacetCounts {
    /// The three state counts alone, the model and effort tallies set aside.
    var states: ChatListFacetCounts { ChatListFacetCounts(needsYou: needsYou, working: working, unread: unread) }
}
