import AgentTestSupport
import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

private let noon = Date(timeIntervalSince1970: 1_800_000_000)
private let utc: RangeClock = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
    return RangeClock(calendar: calendar, locale: Locale(identifier: "en_GB"))
}()

private func commit(
    _ hash: String, _ subject: String, minutesAgo: Double, session: String = "s1",
    title: String = "the model selector", paths: [String] = [], pushed: Bool? = true,
    release: String? = nil, sure: Bool = true, root: String = "/home/m/Tailscode"
) -> WorkCommit {
    WorkCommit(
        hash: hash, short: String(hash.prefix(8)), subject: subject,
        at: noon.addingTimeInterval(-minutesAgo * 60), root: root, sessionID: session,
        title: title, directory: root, files: paths.count, paths: paths, pushed: pushed,
        release: release, sure: sure)
}

private func index(_ commits: [WorkCommit], profile: String = "arch") -> ShippedSearch.Index {
    ShippedSearch.Index(
        entries: ShippedSearch.merged(
            commits.map { ShippedSearch.Entry(profileID: profile, profileName: profile, commit: $0) }),
        outcomes: [.init(profileID: profile, name: profile, coverage: .read(complete: true))])
}

private let history = [
    commit(
        "a48f882b11", "Take a party slot through the provider it names and say which one: a slot saved for OpenCode Go", minutesAgo: 30,
        paths: ["TailscodeCore/Sources/TailscodeCore/ModelDial.swift", "TailscodeMac/PartyCardView.swift"], release: "v1.84"),
    commit(
        "51a3471622", "Hold a chat at 120 Hz while it scrolls and its turn streams", minutesAgo: 20, session: "s2",
        title: "scrolling drops frames", paths: ["Tailscode/Chat/ChatViewController.swift"]),
    commit(
        "e8fce60833", "Make the sidebar chat menu compact: hints move to tooltips", minutesAgo: 10, session: "s3",
        title: "menu is too tall", paths: ["TailscodeLinux/Sources/TailscodeLinux/SidebarMenu.swift"], pushed: false),
    commit(
        "0f4e4df844", "Read a call split across lines when gating on new strings", minutesAgo: 600, session: "s4",
        title: "party of models", paths: ["scripts/lib/gating.awk"], pushed: nil),
]

@Suite("A chat is found by what it shipped")
struct ShippedSearchTests {
    @Test("every word is required, and a word in the subject outranks one in a path or a title")
    func matching() {
        let found = ShippedSearch.match("party slot", in: index(history))
        #expect(found.rows.map(\.commit.short) == ["a48f882b"])
        #expect(found.total == 1)
        let loose = ShippedSearch.match("party", in: index(history))
        #expect(loose.rows.map(\.commit.short) == ["a48f882b", "0f4e4df8"])
        #expect(!found.closest && !loose.closest)
        #expect(ShippedSearch.match("zebra", in: index(history)).rows.isEmpty)
        #expect(ShippedSearch.match("   ", in: index(history)).total == 0)
    }

    @Test("a person types the complaint and a commit states the fix: endings and filler words do not keep them apart")
    func stems() {
        #expect(ShippedSearch.terms(in: "the chat scrolls on my phone") == ["chat", "scroll", "phone"])
        #expect(ShippedSearch.terms(in: "it") == ["it"])
        #expect(ShippedSearch.stem("wraps") == "wrap" && ShippedSearch.stem("gating") == "gating" && ShippedSearch.stem("scrolling") == "scroll")
        #expect(ShippedSearch.stem("is") == "is" && ShippedSearch.stem("v1.84s") == "v1.84s")
        #expect(ShippedSearch.match("the chat scrolls", in: index(history)).rows.map(\.commit.short) == ["51a34716"])
        #expect(ShippedSearch.match("hints moved", in: index(history)).rows.map(\.commit.short) == ["e8fce608"])
    }

    @Test("when no commit says every word, the ones that say most of them are offered as the closest")
    func closest() {
        let found = ShippedSearch.match("party zebra", in: index(history))
        #expect(found.closest)
        #expect(found.rows.map(\.commit.short) == ["a48f882b", "0f4e4df8"])
        #expect(ShippedSearch.match("zebra quagga party", in: index(history)).rows.isEmpty)
        #expect(ShippedWords.header(count: 2, total: 2, closest: true) == "Shipped · closest")
        #expect(ShippedWords.header(count: 8, total: 31) == "Shipped · 8 of 31")
        #expect(ShippedDesk.board(query: "party zebra", index: index(history)).closest)
    }

    @Test("a file name finds the commits that touched it, and the row says which path matched")
    func paths() {
        let found = ShippedSearch.match("ModelDial", in: index(history))
        #expect(found.rows.count == 1)
        #expect(found.rows[0].path == "TailscodeCore/Sources/TailscodeCore/ModelDial.swift")
        let folder = ShippedSearch.match("tailscodelinux", in: index(history))
        #expect(folder.rows.map(\.commit.short) == ["e8fce608"])
        #expect(ShippedSearch.match("chat", in: index(history)).rows.first?.path == nil)
    }

    @Test("a word at the start of a word outranks the same letters inside one; recency breaks a tie")
    func ranking() {
        let commits = [
            commit("1111111a", "Rechat the sidebar", minutesAgo: 1),
            commit("2222222b", "Chat list keeps its place", minutesAgo: 50),
            commit("3333333c", "Chat rows fade", minutesAgo: 5),
        ]
        #expect(ShippedSearch.match("chat", in: index(commits)).rows.map(\.commit.short)
            == ["3333333c", "2222222b", "1111111a"])
    }

    @Test("most of a hash finds that commit, whatever else it says")
    func hashes() {
        #expect(ShippedSearch.match("a48f882", in: index(history)).rows.map(\.commit.short) == ["a48f882b"])
        #expect(ShippedSearch.isHash("51a34716"))
        #expect(!ShippedSearch.isHash("decade"))
        #expect(!ShippedSearch.isHash("a48f"))
        #expect(index(history).maker(of: "E8FCE6")?.commit.sessionID == "s3")
        #expect(index(history).maker(of: "e8f") == nil)
    }

    @Test("a commit two machines claim is one row, kept by the one whose command named it")
    func merged() {
        let guess = ShippedSearch.Entry(
            profileID: "macbook", profileName: "macbook",
            commit: commit("abcabc0011", "Fix it", minutesAgo: 3, session: "mac", sure: false))
        let named = ShippedSearch.Entry(
            profileID: "arch", profileName: "arch",
            commit: commit("abcabc0011", "Fix it", minutesAgo: 3, session: "arch", sure: true))
        #expect(ShippedSearch.merged([guess, named]).map(\.profileID) == ["arch"])
        #expect(ShippedSearch.merged([named, guess]).map(\.profileID) == ["arch"])
        #expect(index(history).commits(profileID: "arch", sessionID: "s2").map(\.short) == ["51a34716"])
    }

    @Test("a row's title is the subject's first clause, cut at a word when even that runs long")
    func labels() {
        #expect(ShippedWords.label(history[0].subject) == "Take a party slot through the provider it names and say which one")
        #expect(ShippedWords.label("Fix: the pill") == "Fix: the pill")
        #expect(ShippedWords.label("1.41.1: Stop a turn the CLI started") == "1.41.1: Stop a turn the CLI started")
        let long = ShippedWords.label(String(repeating: "word ", count: 40))
        #expect(long.count <= 79 && long.hasSuffix("\u{2026}"))
    }

    @Test("how far a commit got, and the line under a row")
    func words() {
        #expect(ShippedReach(history[0]) == .released("v1.84"))
        #expect(ShippedReach(history[1]) == .pushed)
        #expect(ShippedReach(history[2]) == .local && ShippedReach(history[2]).needsNotice)
        #expect(ShippedReach(history[3]) == .kept)
        let row = ShippedSearch.match("ModelDial", in: index(history)).rows[0]
        #expect(ShippedWords.detail(row, namesServer: false, now: noon)
            == "ModelDial.swift · 30m ago · the model selector · Tailscode")
        #expect(ShippedWords.detail(row, namesServer: true, now: noon).hasSuffix("· Tailscode · arch"))
        #expect(ShippedWords.tally([history[2], history[1]]) == "2 commits · 1 not pushed")
        #expect(ShippedWords.tally([history[0]]) == "1 commit · in v1.84")
        #expect(ShippedWords.tally([]) == nil)
    }

    @Test("a server still reading is named; one that cannot say is not, and a fleet of those has no section")
    func coverage() {
        let reading = ShippedSearch.Index(entries: [], outcomes: [
            .init(profileID: "a", name: "arch", coverage: .read(complete: false)),
            .init(profileID: "o", name: "opencode", coverage: .cannotSay),
        ])
        #expect(ShippedWords.caveat(reading) == "arch is still reading its history")
        #expect(reading.answers)
        let mute = ShippedSearch.Index(entries: [], outcomes: [.init(profileID: "o", name: "opencode", coverage: .cannotSay)])
        #expect(ShippedWords.caveat(mute) == nil)
        #expect(!mute.answers)
        #expect(!ShippedDesk.board(query: "x", index: mute).answers)
    }

    @Test("every server is asked at once, and one that cannot say is an outcome, not silence")
    func loading() async {
        let ledger = WorkLedger(commits: [history[0], history[1]], scanned: 9, complete: false)
        let loaded = await ShippedSearch.load(sources: [
            .init(profileID: "arch", name: "arch", backend: MockBackend(work: ledger)),
            .init(profileID: "old", name: "old", backend: MockBackend()),
        ])
        #expect(loaded.entries.map(\.commit.short) == ["51a34716", "a48f882b"])
        #expect(loaded.outcomes == [
            .init(profileID: "arch", name: "arch", coverage: .read(complete: false)),
            .init(profileID: "old", name: "old", coverage: .cannotSay),
        ])
    }
}

private final class ShippedTransport: NeuralGistTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [Data] = []
    let answer: String

    init(_ answer: String) { self.answer = answer }

    var sent: [Data] { lock.withLock { bodies } }

    func post(_ url: URL, body: Data) async throws -> Data {
        lock.withLock { bodies.append(body) }
        return try JSONSerialization.data(withJSONObject: [
            "choices": [["message": ["content": answer]]]
        ])
    }
}

@Suite("The person's own model picks the commit they mean")
struct ShippedRankingTests {
    private var rows: [ShippedSearch.Row] {
        ShippedSearch.match("a", in: index(history), limit: 14).rows
    }

    private let penny = ImageGenHelper(address: "http://127.0.0.1:8081", model: "pennyroyal", label: "Pennyroyal")

    private func desk(
        _ transport: ShippedTransport, helper: ImageGenHelper?, ready: Bool = true, on: Bool = true
    ) -> ShippedDesk {
        ShippedDesk(
            transport: transport, clock: { noon }, helper: { helper }, isOn: { on },
            isReady: { _ in ready })
    }

    @Test("the ask carries the person's words and each commit's subject, file names and title, and nothing else")
    func ask() throws {
        let ask = try #require(ShippedAsk.make(query: "pill wraps token=sk-abcdefghijklmnop1234", rows: rows, language: nil))
        #expect(ask.count == rows.count)
        #expect(ask.user.contains("They typed: pill wraps"))
        #expect(!ask.user.contains("sk-abcdefghijklmnop1234"))
        #expect(ask.user.contains("[files: ModelDial.swift, PartyCardView.swift]"))
        #expect(ask.user.contains("(session: the model selector)"))
        #expect(!ask.user.contains("/home/m"))
        #expect(ShippedAsk.make(query: "x", rows: Array(rows.prefix(1))) == nil)
        let body = try #require(try JSONSerialization.jsonObject(with: ask.body(model: "pennyroyal")) as? [String: Any])
        #expect(body["model"] as? String == "pennyroyal")
        #expect(body["reasoning_effort"] as? String == "none")
        #expect((body["chat_template_kwargs"] as? [String: Bool])?["enable_thinking"] == false)
    }

    @Test("its numbers are checked: a number that names no commit is dropped, and no pick changes nothing")
    func reading() throws {
        let ask = try #require(ShippedAsk.make(query: "x", rows: rows, language: nil))
        let verdict = try #require(ask.read("<think>hm</think>```json\n{\"best\": [3, 99, \"1\", 3], \"why\": \"it changed how the menu `folds`\"}\n```"))
        #expect(verdict.order == [2, 0])
        #expect(verdict.why == "It changed how the menu folds")
        let applied = ShippedAsk.apply(verdict, to: rows)
        #expect(applied.map(\.id) == [rows[2].id, rows[0].id, rows[1].id, rows[3].id])
        #expect(applied[0].why == "It changed how the menu folds")
        #expect(applied[1].why == nil)
        #expect(ask.read("{\"best\": []}") == ShippedAsk.Verdict(order: [], why: nil))
        #expect(ShippedAsk.apply(.init(order: [], why: nil), to: rows) == rows)
        #expect(ask.read("no json here") == nil)
        #expect(ask.read("{\"why\": \"x\"}") == nil)
    }

    @Test("a filed model in memory is asked once and its pick leads, with who read them")
    func ranks() async throws {
        let transport = ShippedTransport("{\"best\": [2], \"why\": \"It holds the chat at full rate.\"}")
        let desk = desk(transport, helper: penny)
        let board = ShippedDesk.board(query: "a", index: index(history))
        let ranked = try #require(await desk.ranked(board))
        #expect(ranked.rows[0].id == board.rows[1].id)
        #expect(ranked.rows[0].why == "It holds the chat at full rate.")
        #expect(ranked.ranking == .ranked(writer: "Pennyroyal", place: "on this device"))
        #expect(transport.sent.count == 1 && desk.requests == 1)
        #expect(ranked.total == board.total)
    }

    @Test("nothing is asked of a model its server would have to load, one off the person's network, a switch that is off, or a muted desk")
    func gates() async {
        let board = ShippedDesk.board(query: "a", index: index(history))
        let transport = ShippedTransport("{\"best\": [1]}")
        #expect(await desk(transport, helper: penny, ready: false).ranked(board) == nil)
        #expect(await desk(transport, helper: nil).ranked(board) == nil)
        #expect(await desk(transport, helper: penny, on: false).ranked(board) == nil)
        let far = ImageGenHelper(address: "https://api.example.com", model: "big")
        #expect(await desk(transport, helper: far).ranked(board) == nil)
        let muted = desk(transport, helper: penny)
        muted.isMuted = true
        #expect(await muted.ranked(board) == nil)
        #expect(transport.sent.isEmpty)
        let unreadable = desk(ShippedTransport("sorry"), helper: penny)
        #expect(await unreadable.ranked(board) == nil)
    }

    @Test("with no model filed, one already in memory on the person's machine is offered; a filed one or a model that would load is not")
    func offer() async {
        let transport = ShippedTransport("{}")
        let running = YourModelCandidate(address: "http://127.0.0.1:8081", model: "pennyroyal", name: "Pennyroyal", running: true, pinned: true, software: "llama-swap", machine: "arch")
        let asleep = YourModelCandidate(address: "http://127.0.0.1:8081", model: "flint-40b", running: false, software: "llama-swap", machine: "arch")
        let place = [YourModelSurvey.Place(host: "127.0.0.1", machine: "arch")]
        let server: @Sendable ([YourModelCandidate]) -> [YourModelServer] = { models in
            [YourModelServer(address: "http://127.0.0.1:8081", software: "llama-swap", machine: "arch", models: models)]
        }
        let found = await desk(transport, helper: nil).offer(places: place, survey: { _ in server([running, asleep]) })
        #expect(found?.model == "pennyroyal")
        #expect(ShippedWords.offer(running) == "Pennyroyal is running on arch")
        #expect(await desk(transport, helper: penny).offer(places: place, survey: { _ in server([running]) }) == nil)
        #expect(await desk(transport, helper: nil).offer(places: place, survey: { _ in server([asleep]) }) == nil)
        #expect(await desk(transport, helper: nil).offer(places: [], survey: { _ in server([running]) }) == nil)
        #expect(await desk(transport, helper: nil, on: false).offer(places: place, survey: { _ in server([running]) }) == nil)
    }

    @Test("the ledgers are read once and held: a second search asks no server")
    func holding() async {
        let ledger = WorkLedger(commits: history)
        let desk = desk(ShippedTransport("{}"), helper: nil)
        let source = [ShippedSearch.Source(profileID: "arch", name: "arch", backend: MockBackend(work: ledger))]
        let first = await desk.board(query: "party slot", sources: source)
        #expect(first.rows.map(\.commit.short) == ["a48f882b"])
        let second = await desk.board(query: "sidebar", sources: [])
        #expect(second.rows.map(\.commit.short) == ["e8fce608"])
        #expect(desk.held?.entries.count == 4)
        desk.forget()
        #expect(await desk.board(query: "sidebar", sources: []).rows.isEmpty)
    }
}

@Suite("What the system's own search is told")
struct ShippedSpotlightTests {
    @Test("each commit is one item whose identifier is its chat's own link, newest first")
    func items() throws {
        let items = ShippedSpotlight.items(index(history), now: noon, clock: utc)
        #expect(items.count == 4)
        let first = try #require(items.first)
        #expect(first.title == "Make the sidebar chat menu compact")
        #expect(first.detail == "menu is too tall · Tailscode · not pushed · 15 Jan")
        #expect(first.keywords.prefix(3) == ["e8fce608", "e8fce60833", "Tailscode"])
        #expect(first.keywords.contains("SidebarMenu.swift"))
        #expect(first.identifier == "tailscode://session/s3?profile=arch&commit=e8fce60833")
        let read = try #require(ShippedSpotlight.session(in: first.identifier))
        #expect(read.sessionID == "s3" && read.profileID == "arch")
        #expect(URL(string: first.identifier)?.path == "/s3")
    }

    @Test("an id with a slash or a space survives the link, and anything else is not a chat")
    func links() throws {
        let link = try #require(ShippedSpotlight.link(sessionID: "a b/c", profileID: "p", hash: "h"))
        #expect(ShippedSpotlight.session(in: link)?.sessionID == "a b/c")
        #expect(ShippedSpotlight.session(in: "https://example.com/session/x") == nil)
        #expect(ShippedSpotlight.session(in: "tailscode://agents") == nil)
        #expect(ShippedSpotlight.link(sessionID: "", profileID: "p", hash: "h") == nil)
    }

    @Test("the digest moves when what would be indexed does, and only then")
    func digest() {
        let one = ShippedSpotlight.items(index(history), now: noon)
        #expect(ShippedSpotlight.digest(one) == ShippedSpotlight.digest(ShippedSpotlight.items(index(history), now: noon)))
        #expect(ShippedSpotlight.digest(one) != ShippedSpotlight.digest(Array(one.dropFirst())))
    }

    @Test("the digest is the same in every process and every hour, because a device keeps the last one it told")
    func digestOutlivesTheProcess() {
        #expect(ShippedSpotlight.digest([]) == "7fbc907b4bc9bf0")
        let now = ShippedSpotlight.items(index(history), now: noon, clock: utc)
        let later = ShippedSpotlight.items(index(history), now: noon.addingTimeInterval(3 * 3600), clock: utc)
        #expect(ShippedSpotlight.digest(now) == ShippedSpotlight.digest(later))
    }

    @Test("a fresh reading of the fleet is announced, and a held one is not")
    func announces() async {
        let desk = ShippedDesk(clock: { noon }, helper: { nil }, isOn: { false }, isReady: { _ in false })
        let source = [ShippedSearch.Source(profileID: "arch", name: "arch", backend: MockBackend(work: WorkLedger(commits: history)))]
        let heard = Counter()
        let token = NotificationCenter.default.addObserver(forName: ShippedDesk.didLoad, object: desk, queue: nil) { _ in heard.add() }
        defer { NotificationCenter.default.removeObserver(token) }
        _ = await desk.index(sources: source)
        _ = await desk.index(sources: source)
        _ = await waitUntil { heard.value >= 1 }
        try? await Task.sleep(for: .milliseconds(200))
        #expect(heard.value == 1)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
