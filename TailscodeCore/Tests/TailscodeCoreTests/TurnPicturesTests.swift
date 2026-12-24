import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct TurnPicturesTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func prompt(_ id: String) -> ChatMessage {
        ChatMessage(
            id: id, role: .user, agentType: .claudeCode, parts: [MessagePart(id: "t", kind: .text("draw"))],
            createdAt: now)
    }

    private func answer(_ id: String, _ parts: [MessagePart]) -> ChatMessage {
        ChatMessage(id: id, role: .assistant, agentType: .claudeCode, parts: parts, createdAt: now)
    }

    private func words(_ id: String, _ text: String) -> MessagePart { MessagePart(id: id, kind: .text(text)) }

    private func make(_ id: String, _ paths: [String], saying: String? = nil) -> MessagePart {
        let made = paths.map { ServerFile.reference(path: $0, mime: "image/png", revision: id) }
        return MessagePart(
            id: id,
            kind: .tool(
                ToolCall(
                    id: id, name: "Bash", status: .completed,
                    input: saying.map { .object(["description": .string($0)]) }, made: made)))
    }

    private func look(_ id: String, _ path: String) -> [MessagePart] {
        [
            MessagePart(
                id: id,
                kind: .tool(
                    ToolCall(
                        id: id, name: "Read", status: .completed, input: .object(["file_path": .string(path)])))),
            MessagePart(
                id: "\(id)-p",
                kind: .file(
                    FileReference(
                        path: path, mime: "image/png", url: "/files/raw?path=\(path)&tool=\(id)&session=s",
                        filename: PictureShowing.basename(path)))),
        ]
    }

    /// The addresses of the pictures a chat would draw.
    private func shown(_ messages: [ChatMessage], open: Bool = false) -> [String] {
        let expanded = MediaMentions.expanded(messages, turnOpen: open)
        let reading = TurnPictures.read(in: expanded, turnOpen: open)
        return expanded.filter { $0.role == .assistant }.flatMap { message in
            message.parts.compactMap { part -> String? in
                guard case .file(let file) = part.kind,
                    !reading.unshown.contains(PictureShowing.key(message: message.id, part: part.id))
                else { return nil }
                return file.url
            }
        }
    }

    private func url(_ path: String, _ revision: String) -> String {
        ServerFile.reference(path: path, mime: nil, revision: revision).url!
    }

    @Test func aPictureDrawnThirtyTimesIsShownOnce() {
        let work = (1...30).flatMap { [make("c\($0)", ["/tmp/out/home-v\($0).png"])] + look("r\($0)", "/tmp/out/home-v\($0).png") }
        let messages = [prompt("u"), answer("a", work + [words("t", "It is done.")])]
        #expect(shown(messages) == [url("/tmp/out/home-v30.png", "c30")])
        let line = TurnPictures.read(in: MediaMentions.expanded(messages)).lines["a"]
        #expect(line?.count == 30)
        #expect(line?.isOpen == false)
        #expect(line?.newest.count == 3)
    }

    @Test func aFileWrittenOverIsItsLastVersion() {
        let work = (1...5).map { make("c\($0)", ["/tmp/home.png"]) }
        #expect(shown([prompt("u"), answer("a", work + [words("t", "Done.")])]) == [url("/tmp/home.png", "c5")])
    }

    @Test func theClosingWordsDecide() {
        let messages = [
            prompt("u"),
            answer(
                "a",
                [
                    words("t0", "First try: /tmp/grid.png"), make("c1", ["/tmp/grid.png"]),
                    make("c2", ["/tmp/crop.png", "/tmp/zoom.png"]), make("c3", ["/tmp/poster.png"]),
                    words("t1", "Here it is:\n\n/tmp/poster.png"),
                ]),
        ]
        #expect(shown(messages) == [url("/tmp/poster.png", "a")])
        #expect(TurnPictures.read(in: MediaMentions.expanded(messages)).lines["a"]?.count == 4)
    }

    @Test func aTurnThatNamesEverythingItMadeHasNothingToOpen() {
        let messages = [
            prompt("u"), answer("a", [make("c", ["/tmp/a.png", "/tmp/b.png"]), words("t", "/tmp/a.png\n/tmp/b.png")]),
        ]
        #expect(shown(messages).count == 2)
        #expect(TurnPictures.read(in: MediaMentions.expanded(messages)).lines.isEmpty)
    }

    @Test func aBatchOneCallMadeIsOneVersion() {
        let first = (1...3).map { "/tmp/set/panel-\($0).png" }
        let messages = [
            prompt("u"), answer("a", [make("c1", first), make("c2", first), words("t", "All three are redrawn.")]),
        ]
        #expect(shown(messages) == first.map { url($0, "c2") })
    }

    @Test func aTurnAtWorkShowsTheNewestAndSaysSo() {
        let work = (1...12).map { make("c\($0)", ["/tmp/pass\($0)/home.png"]) } + [make("d", ["/tmp/icon.png"])]
        let messages = [prompt("u"), answer("a", [words("t", "Drawing.")] + work), answer("b", [words("t2", "Now")])]
        #expect(Set(shown(messages, open: true)) == [url("/tmp/pass12/home.png", "c12"), url("/tmp/icon.png", "d")])
        #expect(TurnPictures.read(in: MediaMentions.expanded(messages, turnOpen: true), turnOpen: true).lines["a"]?.isOpen == true)
    }

    @Test func picturesOnlyLookedAtAreBehindTheLine() {
        let messages = [prompt("u"), answer("a", look("r1", "/tmp/a.png") + look("r2", "/tmp/b.png") + [words("t", "Fine.")])]
        #expect(shown(messages).isEmpty)
        #expect(TurnPictures.read(in: MediaMentions.expanded(messages)).lines["a"]?.count == 2)
    }

    @Test func theFeedTellsTheWorkInItsOwnWords() throws {
        let messages = [
            prompt("u"),
            answer(
                "a",
                [words("t0", "I'll draw the **first** one."), make("c1", ["/tmp/home-1.png"], saying: "Render the home screen")]
                    + look("r1", "/tmp/home-1.png")
                    + [words("t1", "The title is cut off."), make("c2", ["/tmp/home-2.png"])]
                    + look("r2", "/tmp/reference.png") + [words("t2", "Done: /tmp/home-2.png")]),
            prompt("u2"),
        ]
        let feed = try #require(TurnPictures.feed(turn: "u", in: messages, turnOpen: false))
        #expect(feed.sections.map(\.words) == ["I'll draw the first one.", "The title is cut off."])
        #expect(feed.pictures.map(\.name) == ["home-1.png", "home-2.png", "reference.png"])
        #expect(feed.pictures.map(\.isShown) == [false, true, false])
        #expect(feed.pictures[0].isMade && feed.pictures[0].isLookedAt)
        #expect(feed.pictures[0].caption == "Render the home screen")
        #expect(feed.pictures[1].versionWords == "Version 2 of 2")
        #expect(feed.pictures[2].versionWords == nil)
        #expect(feed.versions(of: feed.pictures[1].id).count == 2)
        #expect(feed.newestFirst(.lookedAt).flatMap(\.pictures).map(\.name) == ["reference.png", "home-1.png"])
        #expect(TurnPictures.feed(turn: "nope", in: messages, turnOpen: false) == nil)
    }

    @Test func namesThatOnlyCountAreOnePicture() {
        let same = ["/t/home.png", "/t/home-v2.png", "/t/home_final_3.png", "/t/Home 04.png", "/t/home.new.png"]
        #expect(Set(same.map(PictureSeries.key)).count == 1)
        #expect(PictureSeries.key(of: "/t/pass1/a.png") == PictureSeries.key(of: "/t/pass22/a.png"))
        #expect(PictureSeries.key(of: "/t/ios/a.png") != PictureSeries.key(of: "/t/mac/a.png"))
        #expect(PictureSeries.key(of: "/t/before.png") != PictureSeries.key(of: "/t/after.png"))
    }

    @Test func aWordDecidesNoFinishedTurnAgain() {
        var messages: [ChatMessage] = []
        for turn in 0..<20 {
            messages += [prompt("u\(turn)"), answer("a\(turn)", (0..<20).map { make("c\(turn)-\($0)", ["/tmp/x\($0).png"]) })]
        }
        messages += [prompt("live"), answer("open", [make("last", ["/tmp/y.png"]), words("t", "")])]
        let scans = TranscriptScans()
        func pass() -> TurnPictures.Reading {
            TurnPictures.read(
                in: MediaMentions.expanded(messages, turnOpen: true, scans: scans), turnOpen: true, scans: scans)
        }
        _ = pass()
        let before = scans.turnPictures.made
        for length in 1...10 {
            messages[messages.count - 1] = answer(
                "open", [make("last", ["/tmp/y.png"]), words("t", String(repeating: "w", count: length))])
            #expect(pass() == TurnPictures.read(in: MediaMentions.expanded(messages, turnOpen: true), turnOpen: true))
        }
        #expect(scans.turnPictures.made - before == 10)
    }

    @Test func theLineStandsUnderTheStrip() {
        #expect(TurnPictureGathering.order([.card, .other, .rest, .picture, .picture, .other]) == [0, 3, 4, 2, 1, 5])
        #expect(TurnPictureGathering.order([.boundary, .other, .rest, .other]) == [0, 1, 2, 3])
        #expect(TurnPictureGathering.order([.picture, .rest, .other, .picture]) == [0, 3, 1, 2])
    }

    @Test("the feed's tiles fill the width, and only those near the screen are built")
    func feedLayout() {
        let layout = PictureFeedLayout(count: 100, width: 1000)
        #expect(layout.columns == 5 && layout.rows == 20)
        let last = layout.origin(of: 4)
        #expect(last.x + layout.side <= 1000 && last.x + layout.side > 994)
        let near = layout.tiles(from: 400, to: 1000)
        #expect(near.count < 30 && near.contains(12) && !near.contains(0))
        #expect(PictureFeedLayout(count: 0, width: 300).height == 0)
        #expect(PictureFeedLayout(count: 3, width: 20).columns == 1)
        #expect(layout.tiles(from: 0, to: 99999) == 0..<100)
    }

    @Test("every line a finished conversation shows has its feed ready, by the turn the line names")
    func feedsBehindLines() {
        let messages = PictureWorkDemo.conversation(
            names: (1...12).map { "home@\($0).png" }, in: "/tmp", isOpen: false).messages
        let lines = TurnPictures.read(in: MediaMentions.expanded(messages)).lines.values
        let feeds = TurnPictures.feeds(in: messages)
        #expect(!lines.isEmpty)
        #expect(Set(feeds.keys) == Set(lines.map(\.turn)))
        for line in lines { #expect(feeds[line.turn]?.count == line.count) }
        #expect(TurnPictures.feeds(in: []).isEmpty)
    }

    @Test("short stretches share a row of a wide feed, in order, and none leaves the width or is lost")
    func feedFlow() {
        for width in [320.0, 700, 1000, 1700] {
            for counts in [[1, 1, 1, 1], [2, 40, 3], [], [0, 5], Array(repeating: 1, count: 30)] {
                let flow = PictureFeedFlow(counts: counts, width: width)
                #expect(flow.rows.flatMap { $0 }.map(\.section) == Array(counts.indices))
                for row in flow.rows {
                    let used = row.map(\.width).reduce(0, +) + Double(max(row.count - 1, 0)) * PictureFeedFlow.gutter
                    #expect(used <= width + 0.5)
                }
            }
        }
        #expect(PictureFeedFlow(counts: [1, 1, 1], width: 1700).rows.count == 1)
        #expect(PictureFeedFlow(counts: [1, 1, 1], width: 320).rows.count == 3)
    }
}
