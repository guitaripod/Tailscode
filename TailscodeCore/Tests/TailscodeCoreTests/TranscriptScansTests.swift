import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("What a chat found in its messages, kept while they stand")
struct TranscriptScansTests {
    typealias Fixtures = NeuralTurnFixtures

    private let kinds: [MessagePart.Kind] = [
        .text("Here is /tmp/shots/one.png and the tab bar."),
        .text("Done.\n\n/tmp/shots/two.png\n\n/tmp/clips/take.mp4"),
        .text("one.png shows the new bar."),
        .text("Short line."),
        .file(FileReference(mime: "image/png", filename: "one.png")),
        .file(FileReference(mime: "image/png", filename: "two.png")),
        Fixtures.read("/tmp/shots/one.png"),
        Fixtures.bash("make"),
        Fixtures.tool("TodoWrite", ["todos": .array([.object(["content": .string("Ship"), "status": .string("pending")])])]),
        Fixtures.tool("Workflow", ["script": .string("x")], out: ["finished"]),
        Fixtures.tool("Task", ["description": .string("look")], out: ["ok"]),
        Fixtures.tool("mcp__tailscode__peer_start", ["agent": .string("codex")], out: ["run"]),
    ]

    private func message(_ index: Int, _ random: inout StreamRandom) -> ChatMessage {
        if random.below(5) == 0 { return Fixtures.user(index) }
        return Fixtures.message(
            index, (0..<random.below(6)).map { _ in kinds[random.below(kinds.count)] },
            streaming: random.below(8) == 0)
    }

    @Test("every pass finds with kept findings what it finds without them")
    func sameAsWithout() {
        var shown = 0
        var folded = 0
        for seed in 0..<300 {
            var random = StreamRandom(seed: seed)
            let scans = TranscriptScans()
            var messages = (0..<6).map { message($0, &random) }
            for step in 0..<14 {
                let at = random.below(messages.count)
                switch random.below(6) {
                case 0: messages.append(message(100 + step, &random))
                case 1: if messages.count > 2 { messages.remove(at: at) }
                case 2: messages[at] = message(200 + step, &random)
                case 3: messages[at].isStreaming.toggle()
                case 4: messages.insert(message(300 + step, &random), at: at)
                default: messages[at].parts.append(MessagePart(id: "n\(step)", kind: kinds[random.below(kinds.count)]))
                }
                let open = random.below(2) == 0
                let place: Comment = "seed \(seed) step \(step)"
                let kept = MediaMentions.expanded(messages, turnOpen: open, scans: scans)
                let expanded = MediaMentions.expanded(messages, turnOpen: open)
                #expect(kept == expanded, place)
                let unshown = PictureShowing.unshown(in: kept, scans: scans)
                #expect(unshown == PictureShowing.unshown(in: expanded), place)
                let groups = TurnWorkflowGathering.groups(in: kept, scans: scans)
                #expect(groups == TurnWorkflowGathering.groups(in: expanded), place)
                #expect(
                    CleanUpdates.read(kept, level: .telegram, name: "", turnOpen: open, scans: scans)
                        == CleanUpdates.read(expanded, level: .telegram, name: "", turnOpen: open), place)
                let calls = messages.flatMap(\.parts).compactMap { part -> ToolCall? in
                    if case .tool(let call) = part.kind { call } else { nil }
                }
                let board = scans.board(in: messages)
                #expect(board.board == TaskBoard.fold(calls), place)
                #expect(board.anchor == calls.last { TaskBoard.isBoardCall($0.name) }?.id, place)
                #expect(scans.spawns(in: messages) == calls.filter(\.spawnsSubagent), place)
                #expect(scans.peerStarts(in: messages) == calls.filter(PeerSeat.starts), place)
                shown += expanded.flatMap(\.parts).count - messages.flatMap(\.parts).count
                folded += groups.count
            }
        }
        #expect(shown > 1_000 && folded > 50)
    }

    @Test("a word reads the message it lands in and no other")
    func wordsReadOneMessage() {
        let scans = TranscriptScans()
        var messages = [Fixtures.user(0)]
        for index in 1...60 {
            messages.append(
                Fixtures.message(
                    index, [Fixtures.read("/tmp/shots/one.png"), kinds[4], kinds[0], kinds[1], Fixtures.bash("make \(index)")]))
        }
        messages.append(Fixtures.message(61, [.text("Now")], streaming: true))
        func build() {
            _ = scans.board(in: messages)
            let expanded = MediaMentions.expanded(messages, turnOpen: true, scans: scans)
            _ = PictureShowing.unshown(in: expanded, scans: scans)
            _ = TurnWorkflowGathering.groups(in: expanded, scans: scans)
            _ = CleanUpdates.read(expanded, level: .telegram, name: "", turnOpen: true, scans: scans)
        }
        build()
        let media = scans.media.reads
        let pictures = scans.pictures.reads
        let workflows = scans.workflows.reads
        let lines = scans.statusLines.reads
        for word in 1...20 {
            messages[61].parts[0].kind = .text("Now" + String(repeating: " and", count: word))
            build()
        }
        #expect(scans.media.reads == media && scans.statusLines.reads == lines)
        #expect(scans.pictures.reads == pictures + 20)
        #expect(scans.workflows.reads == workflows + 20)
    }

    /// Other suites say files are missing while this one runs, and each of those is a reason to read
    /// again, so a pair of builds one fell between is built once more.
    @Test("a reply whose media stands is handed back in the storage it was in")
    func expansionsStand() {
        let scans = TranscriptScans()
        let messages = [Fixtures.user(0), Fixtures.message(1, [kinds[1]]), Fixtures.message(2, [.text("More.")], streaming: true)]
        let first = MediaMentions.expanded(messages, turnOpen: true, scans: scans)
        #expect(first[1].parts.count > 1)
        let stands = (0..<50).contains { _ in
            let before = MediaMentions.expanded(messages, turnOpen: true, scans: scans)
            let after = MediaMentions.expanded(messages, turnOpen: true, scans: scans)
            return TranscriptScans.isSame(before[1].parts, after[1].parts)
        }
        #expect(stands)
        #expect(!TranscriptScans.isSame(first[1].parts, messages[1].parts))
    }
}

@Suite("A message memo holds the copy it was shown last")
struct MessageMemoStorageTests {
    private func readAgain(_ messages: [ChatMessage]) throws -> [ChatMessage] {
        try JSONDecoder().decode([ChatMessage].self, from: JSONEncoder().encode(messages))
    }

    @Test("equal messages in other storage are read once and never again, and are the ones held")
    func adopts() throws {
        let messages = [NeuralTurnFixtures.message(1, [NeuralTurnFixtures.bash("make", out: ["ok"])])]
        var memo = MessageMemo<Int>()
        var reads = 0
        memo.refresh(messages) { _ in
            reads += 1
            return reads
        }
        let again = try readAgain(messages)
        #expect(memo.refresh(again) { _ in 99 } == .none)
        #expect(memo.reading(at: 0) == 1)
        #expect(TranscriptScans.isSame(memo.message(at: 0).parts, again[0].parts))
        let moved = try readAgain([NeuralTurnFixtures.user(0)]) + readAgain(messages)
        #expect(memo.refresh(moved) { _ in 7 } == .reordered)
        #expect(memo.reading(at: 1) == 1)
        #expect(TranscriptScans.isSame(memo.message(at: 1).parts, moved[1].parts))
    }
}
