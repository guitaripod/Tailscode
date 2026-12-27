import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Chat list")
struct ChatListTests {
    private func entry(
        profileID: String = "one", sessionID: String = "s1", title: String = "chat",
        active: Bool? = nil, agents: Int? = nil, task: String? = nil,
        updated: Date = Date(timeIntervalSince1970: 0), carrying: BackgroundWork? = nil
    ) -> SessionEntry {
        SessionEntry(
            profileID: profileID, profileName: profileID, host: profileID,
            backendType: .claudeCode,
            session: AgentSession(
                id: sessionID, agentType: .claudeCode, title: title, directory: "/tmp/\(profileID)",
                createdAt: updated, updatedAt: updated, isActive: active, activeAgents: agents,
                agentTask: task, backgroundWork: carrying))
    }

    @Test("A listing whose process still carries work is in WORKING, wearing the work's own face")
    func carriedWorkIsLive() {
        let carrying = row(
            entry(active: false, carrying: BackgroundWork(tasks: 1, task: "until grep DONE; do sleep 60; done")))
        #expect(carrying.state == .background(tasks: 1))
        #expect(carrying.state.isInFlight)
        #expect(carrying.state.activity == .inBackground(tasks: 1))
        #expect(carrying.state.pill?.text == "BACKGROUND")
        #expect(carrying.snippet == "until grep DONE; do sleep 60; done")
        #expect(groupIntoSections([carrying]).first?.0 == .working)

        let turn = row(entry(active: true, carrying: BackgroundWork(tasks: 1)))
        #expect(turn.state == .live, "an open turn is the louder fact")

        let watched = row(
            entry(active: false, carrying: BackgroundWork(tasks: 2)), presence: .background(tasks: 2))
        #expect(watched.state == .background(tasks: 2))

        let gone = row(entry(active: false, carrying: BackgroundWork(tasks: 1)), unreachable: true)
        #expect(gone.state == .offline, "a server that stopped answering cannot vouch for its work")
    }

    /// A row carrying work says how long the machine has been at it, and work the server found
    /// stuck wears STALLED — attention rather than life — while staying with the live rows.
    @Test("Carried work says its age, and stuck work says so")
    func carriedWorkSaysItsAgeAndStall() {
        let began = Date().addingTimeInterval(-3 * 3600)
        let aged = row(
            entry(active: false, carrying: BackgroundWork(tasks: 1, task: "grep -rl x", since: began)))
        #expect(aged.state == .background(tasks: 1))
        #expect(aged.snippet == "grep -rl x · for 3h")

        let stuck = row(
            entry(
                active: false,
                carrying: BackgroundWork(tasks: 1, task: "grep -rl x", since: began, stalled: true)))
        #expect(stuck.state == .stalled(tasks: 1))
        #expect(stuck.state.isInFlight)
        #expect(stuck.state.carriesBackgroundWork)
        #expect(stuck.state.pill?.text == "STALLED")
        #expect(stuck.state.activity == .stalled(tasks: 1))
        #expect(stuck.state.icon.tone == .attention)
        #expect(stuck.state.icon.motion == .still)
        #expect(stuck.snippet == "grep -rl x · for 3h")
        #expect(groupIntoSections([stuck]).first?.0 == .needsYou)

        let watched = row(
            entry(active: false, carrying: BackgroundWork(tasks: 1)), presence: .stalled(tasks: 1))
        #expect(watched.state == .stalled(tasks: 1))

        let turn = row(entry(active: true, carrying: BackgroundWork(tasks: 1, stalled: true)))
        #expect(turn.state == .live, "an open turn is the louder fact")

        let several = row(entry(active: false, carrying: BackgroundWork(tasks: 2, since: began)))
        #expect(several.snippet == "for 3h")
    }

    private func row(
        _ entry: SessionEntry, unreachable: Bool = false, saved: Bool = false,
        presence: SessionPresence = .unobserved
    ) -> SessionRowModel {
        SessionRowModel(
            entry: entry, unreachable: unreachable, unread: false, saved: saved,
            presence: presence)
    }

    @Test("The archive may not hide a conversation that is still going")
    func archiveKeepsUnfinishedChats() {
        let filed = row(entry(active: false, carrying: BackgroundWork(tasks: 2, task: "mbench")))
        #expect(filed.isUnfinished)
        #expect(!filed.mayBeFiledAway, "background work will speak again on its own")

        let turn = row(entry(active: true))
        #expect(turn.isUnfinished)
        let asked = row(entry(active: true), presence: .awaitingApproval)
        #expect(asked.isUnfinished)

        let over = row(entry(active: false))
        #expect(over.mayBeFiledAway)
        let failed = row(entry(active: false), presence: .failed)
        #expect(failed.mayBeFiledAway, "a turn that ended in an error has ended")

        let unreachable = row(
            entry(active: false, carrying: BackgroundWork(tasks: 1)), unreachable: true)
        #expect(unreachable.state == .offline)
        #expect(
            unreachable.isUnfinished,
            "a server that missed a listing cannot make the archive swallow what was working")
    }

    @Test("The same reading is available before a row is built")
    func unfinishedFromPresenceAndSession() {
        let working = entry(active: false, carrying: BackgroundWork(tasks: 1)).session
        #expect(ChatArchiveRule.isUnfinished(presence: .unobserved, session: working))
        #expect(!ChatArchiveRule.mayHide(presence: .unobserved, session: working))
        let quiet = entry(active: false).session
        #expect(ChatArchiveRule.mayHide(presence: .unobserved, session: quiet))
        #expect(!ChatArchiveRule.mayHide(presence: .running(nil), session: quiet))
    }

    @Test("Filing a chat says what happened, and says when it stays listed")
    func archiveSaysWhatItDid() {
        let away = ChatArchiveRule.word(filed: true, title: "mbench", unfinished: false)
        #expect(away.contains("mbench"))
        #expect(away.contains("archive"))
        let kept = ChatArchiveRule.word(filed: true, title: "mbench", unfinished: true)
        #expect(kept != away, "a chat that stays listed cannot be announced as filed away")
        #expect(kept.contains("working"))
        let back = ChatArchiveRule.word(filed: false, title: "mbench", unfinished: false)
        #expect(back.contains("mbench"))
        #expect(!back.lowercased().contains("archived"))

        #expect(ChatArchiveRule.door(count: 36).contains("36"), "a door states what is behind it")
        #expect(!ChatArchiveRule.doorSubtitle.isEmpty)
    }

    @Test("A listing that reports a turn open is live")
    func listingLiveness() {
        #expect(row(entry(active: true)).state == .live)
        #expect(row(entry(active: false)).state == .idle)
        #expect(row(entry()).state == .idle)
    }

    @Test("Subagents still out count as a turn in flight")
    func subagentsAreLive() {
        #expect(row(entry(active: false, agents: 2)).state == .live)
    }

    @Test("What this device watches beats what the listing remembered")
    func presenceWins() {
        #expect(row(entry(active: false), presence: .running(nil)).state == .live)
        #expect(row(entry(active: true), presence: .awaitingApproval).state == .awaitingApproval)
        #expect(row(entry(active: false), presence: .failed).state == .failed)
    }

    @Test("A conversation streaming here cannot be shown as offline")
    func presenceOutranksUnreachable() {
        #expect(row(entry(), unreachable: true, presence: .running(nil)).state == .live)
        #expect(row(entry(), unreachable: true, presence: .awaitingApproval).state == .awaitingApproval)
        #expect(row(entry(active: true), unreachable: true).state == .offline)
        #expect(row(entry(), unreachable: true, presence: .failed).state == .offline)
    }

    @Test("The busy line prefers the step this device is watching")
    func snippet() {
        #expect(row(entry(active: true, task: "Edit"), presence: .unobserved).snippet == "Edit")
        #expect(row(entry(active: true, task: "Edit"), presence: .running("Running Bash")).snippet == "Running Bash")
        #expect(row(entry(active: false, task: "Edit")).snippet == nil)
    }

    @Test("One machine answering is a word every row can stop saying")
    func vocabularyDropsWhatEveryRowShares() {
        let alone = [row(entry(sessionID: "a")), row(entry(sessionID: "b"))]
        let one = ChatListVocabulary(rows: alone)
        #expect(!one.namesServer)
        #expect(!one.namesBackend)
        #expect(alone[0].facets(one).origin == nil)
        #expect(alone[0].facets(one).project == "one")

        let fleet = alone + [row(entry(profileID: "two", sessionID: "c"))]
        let many = ChatListVocabulary(rows: fleet)
        #expect(many.namesServer)
        #expect(!many.namesBackend)
        #expect(fleet[0].facets(many).origin == "one")
    }

    @Test("The agent is named only when its machine does not already imply it")
    func backendNamedOnlyWhenAmbiguous() {
        let mixedFleet = [
            row(entry(profileID: "one", sessionID: "a")),
            row(openCode(profileID: "two", sessionID: "b")),
        ]
        #expect(!ChatListVocabulary(rows: mixedFleet).namesBackend)

        let mixedServer = [
            row(entry(profileID: "one", sessionID: "a")),
            row(openCode(profileID: "one", sessionID: "b")),
        ]
        let vocabulary = ChatListVocabulary(rows: mixedServer)
        #expect(vocabulary.namesBackend)
        #expect(!vocabulary.namesServer)
        #expect(mixedServer[0].facets(vocabulary).origin == "Claude")
    }

    @Test("Two agents one server hosts are told apart by a row's origin, not by its model")
    func hostedAgentsNamedInTheOrigin() {
        let hosted = SessionEntry(
            profileID: "one", profileName: "one", host: "one", backendType: .claudeCode,
            session: AgentSession(
                id: "b", agentType: .claudeCode, title: "chat", directory: "/tmp/one",
                createdAt: Date(), updatedAt: Date(), agentID: "hermes", agentName: "Hermes"))
        let rows = [row(entry(profileID: "one", sessionID: "a")), row(hosted)]
        let vocabulary = ChatListVocabulary(rows: rows)
        #expect(vocabulary.namesAgent)
        #expect(!vocabulary.namesBackend)
        #expect(!vocabulary.namesServer)
        #expect(rows[0].facets(vocabulary).origin == nil, "the server's own agent goes unsaid")
        #expect(rows[1].facets(vocabulary).origin == "Hermes")
        let alike = [row(hosted), row(hosted)]
        #expect(!ChatListVocabulary(rows: alike).namesAgent)
        #expect(alike[0].facets(ChatListVocabulary(rows: alike)).origin == nil)
    }

    private func openCode(profileID: String, sessionID: String) -> SessionEntry {
        SessionEntry(
            profileID: profileID, profileName: profileID, host: profileID, backendType: .openCode,
            session: AgentSession(
                id: sessionID, agentType: .openCode, title: "chat", directory: "/tmp/\(profileID)",
                createdAt: Date(), updatedAt: Date()))
    }

    @Test("A row left with nothing to say names its server rather than going blank")
    func facetsNeverGoSilent() {
        let noProject = SessionEntry(
            profileID: "one", profileName: "macbook", host: "one", backendType: .claudeCode,
            session: AgentSession(
                id: "s1", agentType: .claudeCode, title: "chat", directory: nil,
                createdAt: Date(), updatedAt: Date()))
        let facets = row(noProject).facets(ChatListVocabulary(namesServer: false, namesBackend: false))
        #expect(facets.project == nil)
        #expect(facets.origin == "macbook")
    }

    @Test("The age is its own fact, not the tail of a sentence")
    func facetsCarryTheAge() {
        let recent = row(entry(updated: Date(timeIntervalSinceNow: -7200)))
        #expect(recent.facets().figure == "2h ago")
        #expect(recent.figure == recent.facets().figure)
    }

    @Test("A server that already names its agent does not say it twice")
    func originDoesNotRepeatTheAgent() {
        let named = SessionEntry(
            profileID: "one", profileName: "Claude Code", host: "one", backendType: .claudeCode,
            session: AgentSession(
                id: "s1", agentType: .claudeCode, title: "chat", directory: "/tmp/p",
                createdAt: Date(), updatedAt: Date()))
        #expect(row(named).facets(.full).origin == "Claude Code")
    }

    @Test("A turn stopped for an approval is in flight, and leads the list")
    func inFlight() {
        #expect(SessionRowState.live.isInFlight)
        #expect(SessionRowState.awaitingApproval.isInFlight)
        #expect(!SessionRowState.idle.isInFlight)
        #expect(!SessionRowState.offline.isInFlight)
        #expect(!SessionRowState.failed.isInFlight)
    }

    @Test("Sections drop what is empty and never repeat a row")
    func sections() {
        let live = row(entry(sessionID: "a", active: true))
        let saved = row(entry(sessionID: "b"), saved: true)
        let plain = row(entry(sessionID: "c"))
        let grouped = groupIntoSections([live, saved, plain])
        #expect(grouped.map(\.0) == [.working, .saved, .recent])
        #expect(grouped[0].1.map(\.entry.session.id) == ["a"])
        #expect(grouped[1].1.map(\.entry.session.id) == ["b"])
        #expect(grouped[2].1.map(\.entry.session.id) == ["c"])
    }

    @Test("WORKING holds still while its rows work")
    func liveOrderDoesNotFollowActivity() {
        let older = entry(sessionID: "a", active: true, updated: Date(timeIntervalSince1970: 100))
        let newer = entry(sessionID: "b", active: true, updated: Date(timeIntervalSince1970: 200))
        let settled = groupIntoSections([row(older), row(newer)])[0].1
        #expect(settled.map(\.entry.session.id) == ["b", "a"])

        let ticked = SessionEntry(
            profileID: "one", profileName: "one", host: "one", backendType: .claudeCode,
            session: AgentSession(
                id: "a", agentType: .claudeCode, title: "chat", directory: "/tmp/one",
                createdAt: Date(timeIntervalSince1970: 100),
                updatedAt: Date(timeIntervalSince1970: 9999), isActive: true))
        let afterATokenLanded = groupIntoSections([row(ticked), row(newer)])[0].1
        #expect(
            afterATokenLanded.map(\.entry.session.id) == ["b", "a"],
            "a token landing in one live chat moved it past the other")

        let reversed = groupIntoSections([row(newer), row(older)])[0].1
        #expect(reversed.map(\.entry.session.id) == ["b", "a"])
    }

    @Test("A saved chat that goes live is listed once, in WORKING")
    func savedAndLive() {
        let both = row(entry(sessionID: "a", active: true), saved: true)
        let grouped = groupIntoSections([both])
        #expect(grouped.map(\.0) == [.working])
    }

    @Test("The same session id on two servers is two rows, not one")
    func sameIDOnTwoServers() {
        let here = row(entry(profileID: "one", sessionID: "s1", active: true))
        let there = row(entry(profileID: "two", sessionID: "s1"))
        let grouped = groupIntoSections([here, there])
        #expect(grouped.map(\.0) == [.working, .recent])
        #expect(grouped[1].1.map(\.entry.profileID) == ["two"])
    }

    @Test("Self-check of the selection stays clean")
    func selectionCheck() {
        let issues = ChatSelectionCheck.run()
        #expect(issues.isEmpty, "ChatSelectionCheck: \(issues)")
    }

    @Test("Self-check of the new-conversation modal stays clean")
    func newChatCheck() {
        let issues = NewChatChooserCheck.run()
        #expect(issues.isEmpty, "NewChatChooserCheck: \(issues)")
    }

    @Test("Self-check of the folder browser stays clean")
    func folderBrowserCheck() {
        let issues = FolderBrowserCheck.run()
        #expect(issues.isEmpty, "FolderBrowserCheck: \(issues)")
    }

    @Test("Paths are found the way command names are")
    func fuzzyPaths() {
        #expect(FuzzyRank.hit("kontu", in: "/home/m/Dev/kontu", separators: ["/"])?.tier == .segment)
        #expect(FuzzyRank.hit("/home", in: "/home/m")?.tier == .prefix)
        #expect(FuzzyRank.hit("/home/m", in: "/home/m")?.tier == .exact)
        #expect(FuzzyRank.hit("ome", in: "/home/m")?.tier == .inner)
        #expect(FuzzyRank.hit("hm", in: "/home/m")?.tier == .scattered)
        #expect(FuzzyRank.hit("zz", in: "/home/m") == nil)
        #expect(FuzzyRank.hit("", in: "/home/m")?.highlight.isEmpty == true)
    }

    @Test("A path splits into the folder to list and the name to finish")
    func pathCompletionParts() {
        #expect(PathCompletion.parent(of: "/home/m/De") == "/home/m")
        #expect(PathCompletion.component(of: "/home/m/De") == "De")
        #expect(PathCompletion.parent(of: "/home/m/") == "/home/m")
        #expect(PathCompletion.component(of: "/home/m/") == "")
        #expect(PathCompletion.parent(of: "~/De") == "~")
        #expect(PathCompletion.parent(of: "~") == "~")
        #expect(PathCompletion.component(of: "~") == "")
        #expect(PathCompletion.parent(of: "/ho") == "/")
        #expect(PathCompletion.parent(of: "/") == "/")
        #expect(PathCompletion.parent(of: "dev") == nil)
        #expect(PathCompletion.joined(parent: "/", name: "srv") == "/srv")
        #expect(PathCompletion.joined(parent: "~", name: "Dev") == "~/Dev")
    }

    @Test("Tab finishes what the disk can vouch for, spelled the disk's way")
    func pathCompletionTab() {
        let listing = NewChatListing(
            profileID: "a", parent: "/home/m",
            folders: ["Desktop", "Dev", "Documents", "notes"])
        #expect(PathCompletion.completed(query: "/home/m/dev", listing: listing) == "/home/m/Dev/")
        #expect(PathCompletion.completed(query: "/home/m/De", listing: listing) == nil)
        #expect(PathCompletion.completed(query: "/home/m/D", listing: listing) == nil)
        #expect(
            PathCompletion.completed(
                query: "/home/m/De",
                listing: NewChatListing(
                    profileID: "a", parent: "/home/m", folders: ["Desktop", "Destined"]))
                == "/home/m/Des")
        #expect(PathCompletion.completed(query: "/home/m/n", listing: listing) == "/home/m/notes/")
        #expect(PathCompletion.completed(query: "/home/m/zz", listing: listing) == nil)
        #expect(PathCompletion.completed(query: "/other/D", listing: listing) == nil)
        #expect(
            PathCompletion.completed(
                query: "/home/m/x",
                listing: NewChatListing(
                    profileID: "a", parent: "/home/m", folders: [], failed: true)) == nil)
        let root = NewChatListing(profileID: "a", parent: "/", folders: ["srv", "opt"])
        #expect(PathCompletion.completed(query: "/s", listing: root) == "/srv/")
        let home = NewChatListing(profileID: "a", parent: "~", folders: ["Dev"])
        #expect(PathCompletion.completed(query: "~/d", listing: home) == "~/Dev/")
        #expect(PathCompletion.commonPrefix(of: ["Tailscode", "tailscale"]) == "Tailsc")
        #expect(PathCompletion.commonPrefix(of: ["one"]) == "one")
        #expect(PathCompletion.commonPrefix(of: []) == "")
    }

    @Test("The disk's folders rank case-blind with their letters marked")
    func pathCompletionMatches() {
        let listing = NewChatListing(
            profileID: "a", parent: "/home/m", folders: ["Dev", "notes", "media"])
        let all = PathCompletion.matches(query: "/home/m/", listing: listing)
        #expect(all.map(\.name) == ["Dev", "media", "notes"])
        let some = PathCompletion.matches(query: "/home/m/dE", listing: listing)
        #expect(some.map(\.name) == ["Dev"])
        #expect(some.first?.highlight == [8, 9])
        #expect(some.first?.path == "/home/m/Dev")
        #expect(PathCompletion.matches(query: "kontu", listing: listing).isEmpty)
    }

    @Test("A folder name is read off the path, parent and all")
    func pathParts() {
        #expect(NewChatChooser.name(of: "/home/m/Dev/thing") == "thing")
        #expect(NewChatChooser.parent(of: "/home/m/Dev/thing") == "/home/m/Dev")
        #expect(NewChatChooser.name(of: "/home/m/Dev/thing/") == "thing")
        #expect(NewChatChooser.parent(of: "/thing") == "/")
        #expect(NewChatChooser.name(of: "thing") == "thing")
        #expect(NewChatChooser.isPathLike("~/Dev"))
        #expect(NewChatChooser.isPathLike("/srv"))
        #expect(NewChatChooser.isPathLike("./here"))
        #expect(!NewChatChooser.isPathLike("dev"))
        #expect(!NewChatChooser.isPathLike(""))
    }

    @Test("Marking and deleting are bound, and delete still answers x")
    func shortcuts() {
        let set = ShortcutSet.build(overrides: [:])
        #expect(set.issues.isEmpty, "shortcut issues: \(set.issues)")
        guard let space = KeyChord.canonical(keyval: 0x20, state: 0),
            let x = KeyChord.canonical(keyval: UInt32(UnicodeScalar("x").value), state: 0),
            let all = KeyChord.canonical(
                keyval: UInt32(UnicodeScalar("a").value), state: KeyChord.controlMask)
        else {
            Issue.record("chords do not canonicalize")
            return
        }
        #expect(set.resolve(space, context: .normal, pending: [], awaitingApproval: false) == .run(.toggleMarked))
        #expect(set.resolve(all, context: .normal, pending: [], awaitingApproval: false) == .run(.toggleMarkAll))
        #expect(set.resolve(x, context: .normal, pending: [], awaitingApproval: false) == .run(.deleteSelected))
    }
}

@Suite("A chat row's compact agent names")
struct ChatListCompactAgentTests {
    typealias F = ChatListFixtures

    @Test("Every hosted source has a short row name while the full one stays elsewhere")
    func compactNames() {
        #expect(ServerLabel.compactHosted(id: "deepseek-harness", name: "DeepSeek Harness") == "DeepSeek")
        #expect(ServerLabel.compactHosted(id: "gemini", name: "Gemini CLI") == "Gemini")
        #expect(ServerLabel.compactHosted(id: "github-copilot-cli", name: "GitHub Copilot") == "Copilot")
        #expect(ServerLabel.compactHosted(id: "qwen-code", name: "Qwen Code") == "Qwen")
        #expect(ServerLabel.compactHosted(id: "kimi", name: "Kimi CLI") == "Kimi")
        #expect(ServerLabel.compactHosted(id: "hermes", name: "Hermes") == "Hermes")
        #expect(ServerLabel.compactHosted(id: "custom", name: "My Agent") == "My Agent")
        #expect(ServerLabel.compactAgent(.claudeCode) == "Claude")
        #expect(ServerLabel.compactAgent(.openCode) == "opencode")
        #expect(ServerLabel.compactAgent(.omp) == "omp")
    }

    @Test("A DeepSeek Harness row does not repeat DeepSeek and keeps the full name spoken and searchable")
    func deepseekRow() {
        let id = #"["deepseek-official","deepseek-flash"]"#
        let entry = SessionEntry(
            profileID: "macbook", profileName: "macbook", host: "macbook", backendType: .claudeCode,
            session: AgentSession(
                id: "s", agentType: .claudeCode, title: "Chat", directory: "/tmp/Tailscode",
                createdAt: F.now, updatedAt: F.now, model: id,
                reasoningEffort: "high", agentID: "deepseek-harness", agentName: "DeepSeek Harness"))
        let row = F.row(entry)
        let plan = SessionRowPlan.eligible(
            row, preset: .standard, vocabulary: .full, section: .recent, news: nil,
            chip: ModelChip(name: "DeepSeek-V4.1-Flash", family: .deepseek, effort: "high"))
        #expect(row.facets(.full).agent == "DeepSeek")
        #expect(plan.chip?.name == "V4.1-Flash")
        #expect(plan.chipSpoken == "DeepSeek-V4.1-Flash")
        let said = SessionRowSpoken(row: row, plan: plan, master: nil).sentence(now: F.now)
        #expect(said.contains("DeepSeek Harness"))
        #expect(said.contains("DeepSeek-V4.1-Flash"))
        #expect(row.haystack.contains("deepseek harness"))
        #expect(row.haystack.contains("deepseek"))
    }

    @Test("A row whose agent and model share no brand keeps the model name whole")
    func otherBrandsStayWhole() {
        let chip = ModelChip(name: "Optimus Crime", family: nil, effort: "high")
        #expect(SessionRowPlan.rowChip(chip, agent: "omp") == chip)
        #expect(
            SessionRowPlan.rowChip(
                ModelChip(name: "Gemini 4 Neon", family: .gemini, effort: nil), agent: "Gemini").name
                == "4 Neon")
        #expect(SessionRowPlan.rowChip(chip, agent: nil) == chip)
    }
}

@Suite("A sidebar row's shared project")
struct ChatListSharedProjectTests {
    typealias F = ChatListFixtures

    @Test("A project every row shares is left off when the machine or agent already says where")
    func sharedProjectIsOmitted() {
        let rows = [
            F.row(F.entry("a", on: "macbook", project: "Tailscode")),
            F.row(F.entry("b", on: "macbook", project: "Tailscode", agentID: "hermes")),
            F.row(F.entry("c", on: "arch", project: "Tailscode")),
        ]
        let vocabulary = ChatListVocabulary(rows: rows)
        #expect(!vocabulary.namesProject)
        #expect(vocabulary.namesServer && vocabulary.namesAgent)
        #expect(rows[0].facets(vocabulary).project == nil)
        #expect(rows[0].facets(vocabulary).origin == "macbook")
        #expect(rows[1].facets(vocabulary).origin == "macbook · Hermes")
        #expect(rows[2].facets(vocabulary).origin == "arch")
        #expect(rows[0].haystack.contains("tailscode"), "search still finds the project")
    }

    @Test("One row, or several projects, keeps the project on the row")
    func projectKeptWhenItDistinguishes() {
        let one = [F.row(F.entry("a", project: "Tailscode"))]
        #expect(ChatListVocabulary(rows: one).namesProject)
        #expect(one[0].facets(ChatListVocabulary(rows: one)).project == "Tailscode")

        let mixed = [
            F.row(F.entry("a", project: "Tailscode")),
            F.row(F.entry("b", project: "Embr")),
        ]
        let vocabulary = ChatListVocabulary(rows: mixed)
        #expect(vocabulary.namesProject)
        #expect(mixed[0].facets(vocabulary).project == "Tailscode")
    }

    @Test("A single-machine single-agent listing keeps its project rather than falling back to the machine")
    func projectStaysWhenAlone() {
        let rows = [
            F.row(F.entry("a", on: "studio", project: "Tailscode")),
            F.row(F.entry("b", on: "studio", project: "Tailscode")),
        ]
        let vocabulary = ChatListVocabulary(rows: rows)
        #expect(!vocabulary.namesProject && !vocabulary.namesServer && !vocabulary.namesAgent)
        #expect(rows[0].facets(vocabulary).project == "Tailscode")
    }
}
