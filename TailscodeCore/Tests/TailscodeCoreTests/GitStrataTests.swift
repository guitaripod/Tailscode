import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let noon = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("A repository read as layers of how far work has got")
struct GitStrataTests {
    @Test("the layers are the lines git keeps: not pushed, the upstream, each tag")
    func layers() {
        let strata = GitStrataDemo.strata(now: noon)
        #expect(strata.strata.map(\.id) == ["local", "pushed:origin/reconnect-backoff", "tag:v2.3", "tag:v2.2"])
        #expect(strata.strata.map(\.title) == ["Not pushed · 2", "origin/reconnect-backoff", "v2.3 · 3d ago", "v2.2 · 8d ago"])
        #expect(strata.strata.map(\.tone) == [.conflict, .added, .untracked, .untracked])
        #expect(strata.strata.map(\.commitCount) == [2, 2, 5, 1])
    }

    @Test("inside a layer the unit is one conversation's run of commits, under its name")
    func runs() {
        let strata = GitStrataDemo.strata(now: noon)
        let local = strata.strata[0].runs
        #expect(local.count == 1)
        #expect(local[0].title == "Fix the flaky WebSocket reconnect test")
        #expect(local[0].trailing == "this chat" && local[0].isHere)
        #expect(local[0].commits.map(GitStrata.line) == ["Hold the socket open across a suspend", "Give the reconnect its own clock"])
        let pushed = strata.strata[1].runs
        #expect(pushed.map(\.title) == ["Why do drops say nothing", "Merge branch 'main' into reconnect-backoff"])
        #expect(pushed[0].trailing == "laptop · 1d ago")
        #expect(pushed[1].maker == nil && pushed[1].trailing == "you · 2d ago")
        let released = strata.strata[2].runs
        #expect(released.count == 1 && released[0].commits.count == 5)
        #expect(released[0].trailing == "3d ago")
        #expect(released[0].atRest.count == 2 && released[0].more == "… 3 more")
        #expect(local[0].more == nil && local[0].atRest.count == 2)
        #expect(released[0].spoken == "Pin the jitter in tests, 3d ago, 5 commits")
    }

    @Test("a branch with no upstream has no line to draw, and one that is level starts at the upstream")
    func edges() {
        var snapshot = GitStrataDemo.snapshot(now: noon)
        snapshot.upstream = nil
        snapshot.ahead = 0
        snapshot.commits = Array(snapshot.commits.prefix(3))
        #expect(GitStrata(state: GitState(snapshot: snapshot, now: noon)).strata.map(\.title) == ["Committed"])
        var level = GitStrataDemo.snapshot(now: noon)
        level.ahead = 0
        #expect(GitStrata(state: GitState(snapshot: level, now: noon)).strata.first?.id == "pushed:origin/reconnect-backoff")
        var tagged = GitStrataDemo.snapshot(now: noon)
        tagged.commits[0].refs.append("tag: nightly")
        #expect(GitStrata(state: GitState(snapshot: tagged, now: noon)).strata.first?.id == "local")
        var empty = GitStrataDemo.snapshot(now: noon)
        empty.commits = []
        #expect(GitStrata(state: GitState(snapshot: empty, now: noon)).isEmpty)
    }

    @Test("the working tree is read by whose it is: this chat, each other chat, then what no chat's edit explains")
    func owners() {
        let strata = GitStrataDemo.strata(now: noon)
        #expect(strata.knowsOwners)
        #expect(strata.now.map(\.title) == ["This chat", "“Tests time out on CI” · running", "Not traced to a chat"])
        #expect(strata.now.map(\.count) == ["3 files", "1 file", "1 file"])
        #expect(strata.now.map(\.tone) == [.added, .conflict, .untracked])
        #expect(strata.now[0].rows.map(\.name) == ["Reconnect.swift", "Backoff.swift", "Jitter.swift"])
        #expect(strata.now[1].opens?.sessionID == "demo-ci" && strata.now[0].opens == nil)
        let silent = GitStrataDemo.strata(now: noon, owners: false)
        #expect(!silent.knowsOwners && silent.now.isEmpty)
        var untraced = GitStrataDemo.snapshot(now: noon)
        untraced.changes = untraced.changes.map {
            var change = $0
            change.owner = nil
            return change
        }
        let looked = GitStrata(state: GitState(snapshot: untraced, now: noon), here: GitStrataDemo.here)
        #expect(looked.knowsOwners)
        #expect(looked.now.map(\.title) == ["Not traced to a chat"])
        #expect(looked.now[0].rows.count == 5)
    }

    @Test("the makers come from every server's ledger, and the header's table is one line")
    func sources() {
        let commit = WorkCommit(
            hash: "abc123", short: "abc123", subject: "Fix it", at: noon, root: "/r", sessionID: "s9",
            title: "the fix")
        let index = ShippedSearch.Index(
            entries: [ShippedSearch.Entry(profileID: "arch", profileName: "arch", commit: commit)], outcomes: [])
        let makers = GitStrata.makers(in: index)
        #expect(makers["abc123"] == GitStrata.Maker(profileID: "arch", sessionID: "s9", title: "the fix", place: "arch"))
        #expect(GitStrata.makers(in: nil).isEmpty)
        #expect(GitStrata.provenance(GitStrataDemo.state()).hasPrefix("origin/reconnect-backoff · fetched 40m ago"))
    }
}
