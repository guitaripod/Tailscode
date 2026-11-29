import CodingAgentKit
import Foundation

/// A repository read as layers of how far work has got, told by the conversations that did it.
///
/// A list of recent commits answers a question nobody is asking. What a person who works through
/// agents wants from a repository is where the work is: what is still only on disk and whose it
/// is, what is committed and has not left the machine, what a remote has, what shipped. Those are
/// layers, and the lines between them are the refs git already keeps: the working tree, the
/// upstream, each tag. So the panel is the layers top to bottom, nearest first, and inside each
/// one the unit is not a commit but a run of them by one conversation, under that conversation's
/// name. A hash is never the thing a row leads with.
public struct GitStrata: Sendable, Equatable {
    /// The conversation a commit or an uncommitted change belongs to.
    public struct Maker: Sendable, Hashable {
        public let profileID: String
        public let sessionID: String
        public let title: String
        /// The server the conversation lives on, as a person names it.
        public let place: String

        public var id: String { profileID + "/" + sessionID }

        public init(profileID: String, sessionID: String, title: String, place: String) {
            self.profileID = profileID
            self.sessionID = sessionID
            self.title = title
            self.place = place
        }
    }

    /// Where the panel is being read from: the conversation it was opened in.
    public struct Here: Sendable, Hashable {
        public let profileID: String
        public let sessionID: String

        public init(profileID: String, sessionID: String) {
            self.profileID = profileID
            self.sessionID = sessionID
        }
    }

    /// One conversation's uncommitted changes, or the changes no conversation's edits explain.
    public struct Group: Sendable, Hashable, Identifiable {
        public enum Whose: Sendable, Hashable {
            case here
            case chat(Maker, running: Bool)
            /// Looked for and not traced to a conversation: a person's edit, a build, an agent the
            /// server does not host. Not a claim that no conversation wrote it.
            case nobody
        }

        public let whose: Whose
        public let rows: [GitRow]

        public var id: String {
            switch whose {
            case .here: return "here"
            case .chat(let maker, _): return "chat:" + maker.id
            case .nobody: return "nobody"
            }
        }

        public var title: String {
            switch whose {
            case .here: return Localized.text("This chat")
            case .chat(let maker, let running):
                let name = Localized.text("“%@”", maker.title)
                return running ? name + " · " + Localized.text("running") : name
            case .nobody: return Localized.text("Not traced to a chat")
            }
        }

        /// A group that is another conversation's is the one a person must not commit over.
        public var tone: GitTone {
            switch whose {
            case .here: return .added
            case .chat: return .conflict
            case .nobody: return .untracked
            }
        }

        public var count: String {
            rows.count == 1 ? Localized.text("1 file") : Localized.text("%d files", rows.count)
        }

        /// The conversation a press on the heading opens, when it is another one.
        public var opens: Maker? {
            if case .chat(let maker, _) = whose { return maker }
            return nil
        }
    }

    /// One conversation's consecutive commits, or one commit nobody's conversation is known for.
    public struct Run: Sendable, Hashable, Identifiable {
        public static let shownAtRest = 3

        public let maker: Maker?
        public let commits: [GitCommitRow]
        public let isHere: Bool
        /// What the row leads with: the conversation's title, or the commit's own first clause.
        public let title: String
        /// The quiet fact at the row's end: this chat, where and how long ago, or who and when.
        public let trailing: String

        public var id: String { (maker?.id ?? "none") + ":" + (commits.first?.hash ?? "") }

        /// The commits drawn before a person asks for all of them.
        public var atRest: [GitCommitRow] {
            commits.count > Self.shownAtRest ? Array(commits.prefix(Self.shownAtRest - 1)) : commits
        }

        public var hiddenCount: Int { commits.count - atRest.count }

        public var more: String? {
            hiddenCount > 0 ? Localized.text("… %d more", hiddenCount) : nil
        }

        public var spoken: String {
            var parts = [title, trailing]
            if maker != nil {
                parts.append(
                    commits.count == 1
                        ? Localized.text("1 commit") : Localized.text("%d commits", commits.count))
            }
            return parts.filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    /// One layer: everything between two of the lines git keeps.
    public struct Stratum: Sendable, Hashable, Identifiable {
        public enum Layer: Sendable, Hashable {
            /// Committed here, on no remote.
            case local
            /// On the upstream, in no tag yet.
            case pushed(String)
            /// In a tag.
            case released(String)
            /// A branch with no upstream, where there is no line to draw.
            case committed
        }

        public let layer: Layer
        public let runs: [Run]
        /// How long ago the layer's line was drawn, for a tag.
        public let age: String?

        public var id: String {
            switch layer {
            case .local: return "local"
            case .pushed(let name): return "pushed:" + name
            case .released(let tag): return "tag:" + tag
            case .committed: return "committed"
            }
        }

        public var commitCount: Int { runs.reduce(0) { $0 + $1.commits.count } }

        public var title: String {
            switch layer {
            case .local: return Localized.text("Not pushed · %d", commitCount)
            case .pushed(let name): return name
            case .released(let tag):
                return age.map { tag + " · " + $0 } ?? tag
            case .committed: return Localized.text("Committed")
            }
        }

        /// Work that has left nobody's machine is the layer that asks to be seen.
        public var tone: GitTone {
            switch layer {
            case .local: return .conflict
            case .pushed: return .added
            case .released, .committed: return .untracked
            }
        }
    }

    public let now: [Group]
    /// Whether the server said whose any change is. Without that the working tree is drawn by
    /// what git says of it, as it always was.
    public let knowsOwners: Bool
    public let strata: [Stratum]

    public var isEmpty: Bool { strata.isEmpty }

    /// The repository in one line under the branch: what it is behind and when it was last
    /// fetched, which is all of the header's old table most readers ever needed.
    public static func provenance(_ state: GitState) -> String {
        var parts: [String] = []
        if let upstream = state.snapshot.upstream { parts.append(upstream) }
        if let fetched = state.snapshot.fetchedAt {
            parts.append(Localized.text("fetched %@", GitState.age(fetched)))
        }
        return parts.joined(separator: " · ")
    }

    /// - Parameters:
    ///   - makers: the conversation that made each commit, by the commit's full hash.
    ///   - here: the conversation the panel was opened in.
    public init(
        state: GitState, makers: [String: Maker] = [:], here: Here? = nil, herePlace: String = ""
    ) {
        let owned = state.snapshot.ownersTraced && !state.snapshot.changes.isEmpty
        knowsOwners = owned
        now = owned ? Self.groups(state, here: here, herePlace: herePlace) : []
        strata = Self.strata(state, makers: makers, here: here)
    }

    /// The working tree by whose it is: this conversation first, then every other conversation
    /// with a change here, then what no conversation's edit explains.
    static func groups(_ state: GitState, here: Here?, herePlace: String) -> [Group] {
        let owners = Dictionary(
            state.snapshot.changes.map { ($0.path, $0.owner) }, uniquingKeysWith: { first, _ in first })
        var mine: [GitRow] = []
        var theirs: [String: (maker: Maker, running: Bool, rows: [GitRow])] = [:]
        var order: [String] = []
        var loose: [GitRow] = []
        for row in state.sections.flatMap(\.rows) {
            guard let owner = owners[row.path] ?? nil else {
                loose.append(row)
                continue
            }
            if let here, owner.sessionID == here.sessionID {
                mine.append(row)
                continue
            }
            if theirs[owner.sessionID] == nil {
                order.append(owner.sessionID)
                theirs[owner.sessionID] = (
                    Maker(
                        profileID: here?.profileID ?? "", sessionID: owner.sessionID,
                        title: owner.title, place: herePlace), owner.active, []
                )
            }
            theirs[owner.sessionID]?.rows.append(row)
        }
        var groups: [Group] = []
        if !mine.isEmpty { groups.append(Group(whose: .here, rows: mine)) }
        for id in order {
            guard let held = theirs[id] else { continue }
            groups.append(Group(whose: .chat(held.maker, running: held.running), rows: held.rows))
        }
        if !loose.isEmpty { groups.append(Group(whose: .nobody, rows: loose)) }
        return groups
    }

    static func strata(_ state: GitState, makers: [String: Maker], here: Here?) -> [Stratum] {
        let snapshot = state.snapshot
        guard !state.commits.isEmpty else { return [] }
        var layers: [(layer: Stratum.Layer, age: String?, commits: [GitCommitRow])] = []
        var current: Stratum.Layer =
            snapshot.upstream == nil
            ? .committed : (snapshot.ahead > 0 ? .local : .pushed(snapshot.upstream ?? ""))
        var age: String?
        var held: [GitCommitRow] = []
        func close() {
            if !held.isEmpty { layers.append((current, age, held)) }
            held = []
        }
        for (index, commit) in state.commits.enumerated() {
            let raw = index < snapshot.commits.count ? snapshot.commits[index].refs : []
            if case .local = current, index >= snapshot.ahead {
                close()
                current = .pushed(snapshot.upstream ?? "")
                age = nil
            }
            if let tag = raw.first(where: { $0.hasPrefix("tag: ") }).map({ String($0.dropFirst(5)) }),
                index >= snapshot.ahead || snapshot.upstream == nil
            {
                close()
                current = .released(tag)
                age = commit.age
            }
            held.append(commit)
        }
        close()
        return layers.map { layer in
            Stratum(layer: layer.layer, runs: runs(layer.commits, makers: makers, here: here), age: layer.age)
        }
    }

    /// Consecutive commits by one conversation are one run. A commit with no known conversation
    /// stands alone under its own words, because nothing ties it to its neighbours.
    static func runs(_ commits: [GitCommitRow], makers: [String: Maker], here: Here?) -> [Run] {
        var runs: [(maker: Maker?, commits: [GitCommitRow])] = []
        for commit in commits {
            let maker = makers[commit.hash]
            if let maker, let last = runs.last, last.maker?.id == maker.id {
                runs[runs.count - 1].commits.append(commit)
            } else {
                runs.append((maker, [commit]))
            }
        }
        return runs.map { run in
            guard let maker = run.maker else {
                let commit = run.commits[0]
                return Run(
                    maker: nil, commits: run.commits, isHere: false,
                    title: ShippedWords.label(commit.subject, limit: 64),
                    trailing: [commit.author, commit.age].filter { !$0.isEmpty }
                        .joined(separator: " · "))
            }
            let isHere = here.map { $0.profileID == maker.profileID && $0.sessionID == maker.sessionID } ?? false
            let elsewhere = here.map { $0.profileID != maker.profileID } ?? false
            let age = run.commits.first?.age ?? ""
            let trailing =
                isHere
                ? Localized.text("this chat")
                : (elsewhere && !maker.place.isEmpty ? maker.place + " · " + age : age)
            return Run(
                maker: maker, commits: run.commits, isHere: isHere,
                title: maker.title.isEmpty ? Localized.text("Conversation") : maker.title,
                trailing: trailing)
        }
    }

    /// The conversations that made a repository's commits, from every server's ledger.
    public static func makers(in index: ShippedSearch.Index?) -> [String: Maker] {
        guard let index else { return [:] }
        var found: [String: Maker] = [:]
        for entry in index.entries {
            found[entry.commit.hash] = Maker(
                profileID: entry.profileID, sessionID: entry.commit.sessionID,
                title: entry.commit.title, place: entry.profileName)
        }
        return found
    }

    /// A commit's own line under its run: what it changed, in the subject's first clause.
    public static func line(_ commit: GitCommitRow) -> String {
        ShippedWords.label(commit.subject, limit: 72)
    }
}

/// A repository with nothing real in it that has every layer and every kind of row, for a
/// fixture, a check and a picture.
public enum GitStrataDemo {
    public static let here = GitStrata.Here(profileID: "desk", sessionID: "demo-reconnect")
    public static let hereTitle = "Fix the flaky WebSocket reconnect test"

    public static func snapshot(now: Date = Date(), owners: Bool = true) -> GitSnapshot {
        func commit(_ index: Int, _ subject: String, hours: Double, refs: [String] = []) -> GitCommitSummary {
            GitCommitSummary(
                hash: "strata-commit-\(index)", short: String(format: "%08x", 0x9f3a21c8 &- index &* 977),
                subject: subject, author: "you", at: now.addingTimeInterval(-hours * 3600), refs: refs)
        }
        let mine = owners ? GitOwner(sessionID: here.sessionID, title: hereTitle, active: true) : nil
        let other = owners ? GitOwner(sessionID: "demo-ci", title: "Tests time out on CI", active: true) : nil
        return GitSnapshot(
            root: "/home/you/dev/pulse-server", branch: "reconnect-backoff", head: "9f3a21c8",
            upstream: "origin/reconnect-backoff", ahead: 2, behind: 0, stashes: 1,
            remote: "git@github.com:demo/pulse.git", fetchedAt: now.addingTimeInterval(-2_400),
            changes: [
                GitChange(
                    path: "Sources/Pulse/Socket/Reconnect.swift", index: "M", stagedInsertions: 7,
                    stagedDeletions: 2, owner: mine),
                GitChange(
                    path: "Sources/Pulse/Socket/Backoff.swift", worktree: "M", insertions: 2,
                    deletions: 1, owner: mine),
                GitChange(
                    path: "Tests/PulseTests/ReconnectTests.swift", worktree: "M", insertions: 8,
                    deletions: 2, owner: other),
                GitChange(
                    path: "Sources/Pulse/Socket/Jitter.swift", worktree: "?", untracked: true,
                    insertions: 17, owner: mine),
                GitChange(path: "Package.resolved", worktree: "M", insertions: 3, deletions: 3),
            ],
            commits: [
                commit(0, "Hold the socket open across a suspend: the reconnect raced the wake", hours: 0.25, refs: ["HEAD -> reconnect-backoff"]),
                commit(1, "Give the reconnect its own clock", hours: 7),
                commit(2, "Log every drop with the reason the peer gave", hours: 26, refs: ["origin/reconnect-backoff"]),
                commit(3, "Merge branch 'main' into reconnect-backoff", hours: 49),
                commit(4, "Take the jitter source as a parameter", hours: 74, refs: ["tag: v2.3"]),
                commit(5, "Pin the jitter in tests", hours: 75),
                commit(6, "Name the backoff's ceiling", hours: 76),
                commit(7, "Count a retry once", hours: 77),
                commit(8, "Read the peer's close code", hours: 78),
                commit(9, "Bump the protocol", hours: 200, refs: ["tag: v2.2"]),
            ], changedTotal: 5, ownersTraced: owners)
    }

    /// A change to read when a fixture's row is opened.
    public static var patch: String { DemoWorld.demoReconnectPatch }

    public static func makers() -> [String: GitStrata.Maker] {
        let mine = GitStrata.Maker(
            profileID: here.profileID, sessionID: here.sessionID, title: hereTitle, place: "desk")
        let drops = GitStrata.Maker(
            profileID: "laptop", sessionID: "demo-drops", title: "Why do drops say nothing", place: "laptop")
        let jitter = GitStrata.Maker(
            profileID: "desk", sessionID: "demo-jitter", title: "Pin the jitter in tests", place: "desk")
        var found: [String: GitStrata.Maker] = [:]
        for index in [0, 1] { found["strata-commit-\(index)"] = mine }
        found["strata-commit-2"] = drops
        for index in 4...8 { found["strata-commit-\(index)"] = jitter }
        return found
    }

    public static func state(now: Date = Date(), owners: Bool = true) -> GitState {
        GitState(snapshot: snapshot(now: now, owners: owners), now: now)
    }

    public static func strata(now: Date = Date(), owners: Bool = true) -> GitStrata {
        GitStrata(state: state(now: now, owners: owners), makers: makers(), here: here, herePlace: "desk")
    }
}
