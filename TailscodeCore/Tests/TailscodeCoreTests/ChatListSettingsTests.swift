import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Chat list settings and saved views", .serialized)
struct ChatListSettingsTests {
    private func fresh() {
        UserDefaults.standard.removeObject(forKey: ChatListSettingsStore.key)
        ChatListSettingsStore.reload()
    }

    @Test("A value with fields missing, unknown or newer still reads, field by field")
    func fieldWise() throws {
        let partial = Data(#"{"preset":"compact"}"#.utf8)
        let read = try JSONDecoder().decode(ChatListSettings.self, from: partial)
        #expect(read.preset == .compact)
        #expect(read.landmarks && read.keepFilterWhileReading && read.hoverActions)
        #expect(read.recentOrder == .newestFirst)

        let newer = Data(
            #"{"preset":"rich","recentOrder":"oldestFirst","landmarks":false,"futureField":3,"views":[{"id":"a","name":"Inbox","states":["needsYou"],"unreadOnly":true},{"id":"b","name":"Odd","states":["someday"],"unreadOnly":false},{"id":"c","name":"Mine","states":[],"unreadOnly":false,"scope":{"machine":{"profileID":"studio"}},"scopeTitle":"studio"}]}"#
                .utf8)
        let later = try JSONDecoder().decode(ChatListSettings.self, from: newer)
        #expect(later.preset == .standard, "a preset this build does not know reads as the standard one")
        #expect(later.recentOrder == .oldestFirst)
        #expect(!later.landmarks)
        #expect(later.views.map(\.name) == ["Inbox", "Mine"], "a view this build cannot read is skipped, not the rest")
        #expect(later.views.last?.scope == .machine(profileID: "studio"))

        let empty = try JSONDecoder().decode(ChatListSettings.self, from: Data("{}".utf8))
        #expect(empty == .standard)
    }

    @Test("The store holds one value, tells every list once, and round-trips")
    func store() {
        fresh()
        defer { fresh() }
        #expect(ChatListSettingsStore.current == .standard)
        ChatListSettingsStore.update { $0.preset = .compact }
        #expect(ChatListSettingsStore.current.preset == .compact)
        ChatListSettingsStore.reload()
        #expect(ChatListSettingsStore.current.preset == .compact, "written through to the defaults")
        ChatListSettingsStore.update { $0.landmarks = false }
        ChatListSettingsStore.saveView(name: "Inbox", lens: ChatListLens(filter: ChatListFilter(unreadOnly: true)), scopeTitle: nil)
        ChatListSettingsStore.reset()
        let reset = ChatListSettingsStore.current
        #expect(reset.preset == .standard && reset.landmarks)
        #expect(reset.views.map(\.name) == ["Inbox"], "a reset keeps the person's views")
    }

    @Test("Six views at most; one view to a list; a kept name is replaced; rename and delete")
    func views() {
        fresh()
        defer { fresh() }
        for index in 1...6 {
            let saved = ChatListSettingsStore.saveView(
                name: "View \(index)", lens: ChatListLens(filter: ChatListFilter(text: "word\(index)")),
                scopeTitle: nil)
            #expect(saved.view != nil)
            #expect(saved.view?.scope == nil, "all chats is no scope at all")
        }
        let seventh = ChatListLens(filter: ChatListFilter(states: [.working]))
        #expect(!ChatListSettingsStore.canSave(name: "Seventh", lens: seventh))
        #expect(ChatListSettingsStore.saveView(name: "Seventh", lens: seventh, scopeTitle: nil) == .full)
        #expect(ChatListSettingsStore.canSave(name: "view 3", lens: seventh))
        let studio = ChatListLens(
            scope: .machine(profileID: "studio"), filter: ChatListFilter(unreadOnly: true, text: "  Crucible "))
        let replaced = ChatListSettingsStore.saveView(name: "view 3", lens: studio, scopeTitle: "Studio").view
        #expect(replaced?.unreadOnly == true && replaced?.states.isEmpty == true)
        #expect(replaced?.text == "Crucible", "a view keeps the words it narrows by")
        #expect(replaced?.scopeTitle == "Studio")
        #expect(ChatListSettingsStore.current.views.count == 6)

        let again = ChatListLens(
            scope: .machine(profileID: "studio"), filter: ChatListFilter(unreadOnly: true, text: "crucible"))
        let renamed = ChatListSettingsStore.saveView(name: "Crucible mail", lens: again, scopeTitle: "Studio").view
        #expect(renamed?.id == replaced?.id, "saving a list a view already shows renames that view")
        #expect(ChatListSettingsStore.current.views.count == 6)
        #expect(ChatListSettingsStore.current.views.filter { $0.lens.reads(like: again) }.count == 1)

        let id = ChatListSettingsStore.current.views[0].id
        ChatListSettingsStore.renameView(id: id, to: "  Zebra ")
        #expect(ChatListSettingsStore.current.sortedViews.last?.name == "Zebra")
        ChatListSettingsStore.deleteView(id: id)
        #expect(ChatListSettingsStore.current.views.count == 5)
        #expect(ChatListSettingsStore.saveView(name: "   ", lens: seventh, scopeTitle: nil) == .unnamed)
        #expect(ChatListSettingsStore.saveView(name: "All", lens: .everything, scopeTitle: nil) == .nothingNarrows)
        #expect(!ChatListSettingsStore.canSave(name: "All", lens: .everything), "a list of every chat needs no view")
    }

    @Test("A view saved by the build before words were kept still reads, with no words")
    func olderView() throws {
        let older = Data(
            #"{"views":[{"id":"a","name":"Inbox","states":["needsYou"],"unreadOnly":true}]}"#.utf8)
        let read = try JSONDecoder().decode(ChatListSettings.self, from: older)
        #expect(read.views.first?.text == "")
        let written = try JSONEncoder().encode(read)
        #expect(!String(decoding: written, as: UTF8.self).contains("\"text\""), "no words, no key")
        let worded = SavedChatView(name: "C", states: [], unreadOnly: false, text: "crucible", scope: nil, scopeTitle: nil)
        let back = try JSONDecoder().decode(SavedChatView.self, from: JSONEncoder().encode(worded))
        #expect(back == worded)
    }

    @Test("A view whose machine or project is gone says why")
    func unavailable() {
        let project = ProjectScope(profileID: "studio", directory: "/Users/demo/dev/pulse")
        let mine = SavedChatView(
            name: "Mine", states: [], unreadOnly: true, scope: .machine(profileID: "studio"), scopeTitle: "Studio")
        #expect(mine.unavailable(profiles: ["studio"], projects: []) == nil)
        #expect(mine.unavailable(profiles: [], projects: []) == "Studio is no longer set up")
        let pulse = SavedChatView(
            name: "Pulse", states: [.needsYou], unreadOnly: false, scope: .project(project), scopeTitle: "pulse on Studio")
        #expect(pulse.unavailable(profiles: ["studio"], projects: [project]) == nil)
        #expect(pulse.unavailable(profiles: ["studio"], projects: []) == "No chats are left in pulse")
        let anywhere = SavedChatView(name: "Any", states: [.working], unreadOnly: false, scope: nil, scopeTitle: nil)
        #expect(anywhere.unavailable(profiles: [], projects: []) == nil)
    }
}
