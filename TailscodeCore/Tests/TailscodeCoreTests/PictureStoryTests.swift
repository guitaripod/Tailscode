import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Picture story")
struct PictureStoryTests {
    /// A turn of `count` pictures in which the agent speaks before every `every`th.
    private func feed(
        _ count: Int, every: Int = 2, isOpen: Bool = false, shown: Set<Int> = [], turn: String = "turn"
    ) -> PictureFeed {
        var sections: [PictureFeed.Section] = []
        for index in 0..<count {
            if index % every == 0 {
                sections.append(
                    PictureFeed.Section(
                        id: "s\(index)", words: "Words before picture \(index + 1), which say something. And more.",
                        at: Date(timeIntervalSince1970: 1_000_000 + Double(index) * 60), pictures: []))
            }
            sections[sections.count - 1].pictures.append(
                SeenPicture(
                    id: "p\(index)", file: FileReference(path: "/w/\(index).png", mime: "image/png", url: "u\(index)", filename: "\(index).png"),
                    name: "\(index).png", isMade: index % 3 == 0, isLookedAt: true, isShown: shown.contains(index),
                    caption: nil, version: 1, versions: 1, series: "\(index % 2)", rows: []))
        }
        return PictureFeed(turn: turn, isOpen: isOpen, sections: sections)
    }

    private func answer(_ scenes: String, title: String = "Send button", now: String = "It is lit everywhere.") -> String {
        "{\"title\": \"\(title)\", \"now\": \"\(now)\", \"scenes\": [\(scenes)]}"
    }

    private func covers(_ scenes: [PictureStory.Scene], _ count: Int) -> Bool {
        var next = 0
        for scene in scenes {
            guard scene.from == next, scene.to >= scene.from, scene.pictures.contains(scene.lead) else { return false }
            if let before = scene.before, !(scene.pictures.contains(before) && before < scene.lead) { return false }
            next = scene.to + 1
        }
        return next == count
    }

    @Test("Every picture stands in one scene, whatever the length of the turn")
    func outlineCovers() {
        for count in [1, 2, 5, 13, 40, 97, 300, 884] {
            for every in [1, 2, 7, 200] {
                let story = PictureStory.outline(of: feed(count, every: every))
                #expect(covers(story.scenes, count), "\(count) pictures, words every \(every)")
                #expect(!story.scenes.contains { $0.says.isEmpty || $0.isModelWritten })
            }
        }
    }

    @Test("A turn that grows keeps the stretches it had")
    func chaptersStand() {
        let long = PictureReel(feed(400, every: 3)).chapters
        for count in stride(from: 10, to: 400, by: 7) {
            let short = PictureReel(feed(count, every: 3)).chapters
            #expect(short.dropLast().elementsEqual(long.prefix(short.count - 1)))
            #expect(short.last?.lowerBound == long[short.count - 1].lowerBound)
            #expect(short.allSatisfy { $0.count <= PictureReel.most })
        }
    }

    @Test("What a model wrote is checked, never trusted")
    func answersAreChecked() throws {
        let reel = PictureReel(feed(12, shown: [4]))
        let ask = PictureStoryAsk.make(reel, chapter: 0...11, isOpen: false, prompt: nil, language: "English")
        let good = try #require(
            ask.read(
                "```json\n"
                    + answer(
                        "{\"says\":\"grey button fixed.\",\"saw\":\"It was grey\",\"to\":6,\"show\":6,\"before\":2},{\"says\":\"All lit\",\"saw\":\"\",\"to\":12,\"show\":3,\"before\":9}")
                    + "\n```", reel: reel))
        #expect(covers(good.scenes, 12))
        #expect(good.scenes[0].says == "Grey button fixed" && good.scenes[0].lead == 5 && good.scenes[0].before == 1)
        #expect(good.scenes[1].lead == 11 && good.scenes[1].before == nil && good.scenes[1].saw == nil)
        let short = try #require(ask.read(answer("{\"says\":\"One\",\"to\":3,\"show\":99}"), reel: reel))
        #expect(covers(short.scenes, 12) && short.scenes.count == 1)
        let far = try #require(ask.read(answer("{\"says\":\"One\",\"to\":900,\"show\":\"5\"}"), reel: reel))
        #expect(covers(far.scenes, 12) && far.scenes[0].lead == 4)
        let many = (1...12).map { "{\"says\":\"Scene \($0)\",\"to\":\($0),\"show\":\($0)}" }.joined(separator: ",")
        let folded = try #require(ask.read(answer(many), reel: reel))
        #expect(covers(folded.scenes, 12) && folded.scenes.count == reel.bounds(0...11).upperBound)
        for bad in ["", "no", "{}", answer(""), answer("{\"says\":\"\",\"to\":12}"), "{\"title\":\"x\",\"scenes\":[]}"] {
            #expect(ask.read(bad, reel: reel) == nil)
        }
    }

    @Test("A later stretch is read from its own first picture")
    func laterStretch() throws {
        let reel = PictureReel(feed(200))
        let chapter = try #require(reel.chapters.dropFirst().first)
        let ask = PictureStoryAsk.make(reel, chapter: chapter, isOpen: false, prompt: nil, language: "English")
        #expect(ask.user.contains("PICTURE 1: \(chapter.lowerBound).png"))
        let told = try #require(ask.read(answer("{\"says\":\"One\",\"to\":2,\"show\":2},{\"says\":\"Two\",\"to\":\(chapter.count),\"show\":3}"), reel: reel))
        #expect(told.scenes.first?.from == chapter.lowerBound && told.scenes.last?.to == chapter.upperBound)
        #expect(told.scenes[1].lead == chapter.lowerBound + 2)
    }

    @Test("A model inside a phone names the scenes it is given, one name each")
    func partedAnswers() throws {
        let reel = PictureReel(feed(20))
        let ask = PictureStoryAsk.makeParted(reel, chapter: 0...19, isOpen: false, prompt: "Fix it", language: "English")
        let parts = try #require(ask.parts)
        let names = parts.indices.map { "\"Fixed thing \($0)\"" }
        func written(_ names: [String]) -> String {
            "{\"title\":\"Things\",\"now\":\"All fixed.\",\"stages\":[\(names.joined(separator: ","))]}"
        }
        let told = try #require(ask.read(written(names), reel: reel))
        #expect(covers(told.scenes, 20) && told.scenes.map(\.pictures) == parts)
        #expect(told.scenes.first?.saw != nil)
        #expect(ask.read(written(Array(names.dropLast())), reel: reel) == nil)
    }

    @Test("Secrets and paths never reach a model")
    func nothingPrivate() {
        var feed = feed(6)
        feed.sections[1] = PictureFeed.Section(
            id: "x", words: "Signed in with API_TOKEN=hunter2 and looked again.", at: Date(), pictures: feed.sections[1].pictures)
        let reel = PictureReel(feed)
        for ask in [
            PictureStoryAsk.make(reel, chapter: 0...5, isOpen: false, prompt: "PASSWORD=hunter2 go"),
            PictureStoryAsk.makeParted(reel, chapter: 0...5, isOpen: false, prompt: "PASSWORD=hunter2 go"),
        ] {
            #expect(!ask.user.contains("hunter2") && !ask.user.contains("/w/"))
        }
    }

    private func layout(
        _ story: PictureStory, width: Double, opened: Set<Int> = [], aspect: Double? = 1.6, gone: Set<Int> = []
    ) -> PictureStoryLayout {
        PictureStoryLayout(
            story: story, dates: [], width: width, opened: opened, shape: { _ in aspect }, isGone: { gone.contains($0) }
        ) { _, text, width in (Double(text.count) * 7 / width).rounded(.up) * 18 }
    }

    @Test("Nothing on the page overlaps or leaves it, at every width and shape")
    func layoutHolds() {
        for count in [5, 30, 120] {
            let feed = feed(count)
            let outline = PictureStory.outline(of: feed)
            let paired = PictureStory(
                title: "T", now: "N", scenes: outline.scenes.map {
                    PictureStory.Scene(
                        says: $0.says, saw: "Saw", from: $0.from, to: $0.to, lead: $0.to,
                        before: $0.count > 1 ? $0.from : nil, isModelWritten: true)
                }, byline: "B", isWriting: false)
            for width in stride(from: 280.0, through: 1_500, by: 61) {
                for aspect in [nil, 0.1, 0.46, 1, 1.6, 9] as [Double?] {
                    let opened: Set<Int> = [paired.scenes.last?.id ?? 0]
                    let page = layout(paired, width: width, opened: opened, aspect: aspect)
                    let boxes = page.items
                    #expect(boxes.allSatisfy { $0.x >= 0 && $0.x + $0.width <= width + 0.5 && $0.y + $0.height <= page.height + 0.5 && $0.width > 20 && $0.height > 0 })
                    #expect(Set(boxes.map(\.id)).count == boxes.count)
                    for (index, one) in boxes.enumerated() {
                        for other in boxes[(index + 1)...] where other.scene == one.scene {
                            let apart = one.x + one.width <= other.x + 0.01 || other.x + other.width <= one.x + 0.01
                                || one.y + one.height <= other.y + 0.01 || other.y + other.height <= one.y + 0.01
                            #expect(apart, "\(one.kind) and \(other.kind) at \(width)")
                        }
                    }
                }
            }
        }
    }

    @Test("A folded scene counts what it leaves out and an opened one shows it all")
    func foldsCount() throws {
        let story = PictureStory.outline(of: feed(60))
        let scene = try #require(story.scenes.last)
        let folded = layout(story, width: 343).items.filter { $0.scene == scene.id }
        let hidden = folded.compactMap { item -> Int? in if case .more(let count, _) = item.kind { count - 1 } else { nil } }.first ?? 0
        #expect(folded.compactMap(\.picture).count + hidden == scene.count)
        let opened = layout(story, width: 343, opened: [scene.id]).items.filter { $0.scene == scene.id }
        #expect(Set(opened.compactMap(\.picture)) == Set(scene.pictures))
        #expect(opened.contains { $0.kind == .fewer })
    }

    @Test("A picture that is gone never leads while the scene has another, and a pair waits for its shapes")
    func leadsStand() throws {
        let scene = PictureStory.Scene(says: "A", saw: nil, from: 0, to: 5, lead: 5, before: 1, isModelWritten: true)
        let story = PictureStory(title: nil, now: nil, scenes: [scene], byline: nil, isWriting: false)
        func leads(_ page: PictureStoryLayout) -> [PictureStoryLayout.Kind] {
            page.items.map(\.kind).filter { if case .lead = $0 { true } else if case .before = $0 { true } else { false } }
        }
        #expect(leads(layout(story, width: 343)) == [.before(1), .lead(5)])
        #expect(leads(layout(story, width: 343, aspect: nil)) == [.lead(5)])
        #expect(leads(layout(story, width: 343, gone: [5])) == [.lead(4)])
        #expect(leads(layout(story, width: 343, gone: Set(0...5))) == [.lead(5)])
    }
}

/// The desk that asks: who is asked, how often, and what a page shows meanwhile.
@Suite("Picture director", .serialized)
struct PictureDirectorTests {
    private final class Wire: NeuralGistTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [String] = []
        var bodies: [String] { lock.withLock { asked } }
        let fails: Bool
        init(fails: Bool = false) { self.fails = fails }

        func post(_ url: URL, body: Data) async throws -> Data {
            let text = String(decoding: body, as: UTF8.self)
            lock.withLock { asked.append(text) }
            if fails { throw URLError(.cannotConnectToHost) }
            let written = "{\"title\":\"Told\",\"now\":\"Done.\",\"scenes\":[{\"says\":\"Fixed it\",\"saw\":\"It was off.\",\"to\":999,\"show\":1,\"before\":0}]}"
            return try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": written]]]])
        }
    }

    private func feed(_ count: Int, isOpen: Bool = false) -> PictureFeed {
        PictureFeed(
            turn: "turn", isOpen: isOpen,
            sections: (0..<count).map { index in
                PictureFeed.Section(
                    id: "s\(index)", words: "Looking at number \(index) once more.", at: Date(),
                    pictures: [
                        SeenPicture(
                            id: "p\(index)", file: FileReference(url: "u\(index)", filename: "a.png"), name: "a.png", isMade: true,
                            isLookedAt: true, isShown: false, caption: nil, version: 1, versions: 1, series: "a", rows: [])
                    ])
            })
    }

    private func director(
        _ wire: Wire, address: String = "http://127.0.0.1:9", ready: Bool = true, shelf: PictureStoryShelf? = nil
    ) -> PictureDirector {
        let desk = NeuralGistDesk(
            helper: { ImageGenHelper(address: address, model: "m", label: "Mine") }, isOn: { true }, isReady: { _ in ready },
            duty: DeviceModelDuty())
        return PictureDirector(desk: desk, transport: wire, isReady: { _ in ready }, duty: DeviceModelDuty(), shelf: shelf)
    }

    private func settled(_ director: PictureDirector, _ feed: PictureFeed, staysHere: Bool = false) async throws -> PictureStory? {
        for _ in 0..<100 {
            let story = director.show(feed, staysHere: staysHere)
            if story?.scenes.allSatisfy(\.isModelWritten) == true { return story }
            try await Task.sleep(for: .milliseconds(10))
        }
        return director.show(feed, staysHere: staysHere)
    }

    @Test("A page stands on the agent's words at once and is told once")
    func toldOnce() async throws {
        let wire = Wire()
        let director = director(wire)
        let feed = feed(12)
        #expect(self.director(wire, ready: false).show(feed)?.scenes.contains { $0.isModelWritten } == false)
        let story = try await settled(director, feed)
        #expect(story?.title == "Told" && story?.now == "Done." && story?.byline?.contains("Mine") == true)
        for _ in 0..<20 { _ = director.show(feed) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(wire.bodies.count == 1)
    }

    @Test("A long turn is told from its newest stretch back")
    func newestFirst() async throws {
        let wire = Wire()
        let director = director(wire)
        let feed = feed(200)
        let story = try await settled(director, feed)
        let chapters = PictureReel(feed).chapters
        #expect(chapters.count > 2 && wire.bodies.count == chapters.count)
        #expect(wire.bodies.first?.contains("Looking at number 199") == true)
        #expect(story?.scenes.map(\.from) == chapters.map(\.lowerBound))
    }

    @Test("A running turn shows what it adds, and is told again when it ends")
    func grows() async throws {
        let wire = Wire()
        let director = director(wire)
        _ = try await settled(director, feed(10, isOpen: true))
        let grown = director.show(feed(12, isOpen: true))
        #expect(grown?.scenes.last?.from == 10 && grown?.scenes.last?.isModelWritten == false)
        try await Task.sleep(for: .milliseconds(60))
        #expect(wire.bodies.count == 1)
        let ended = try await settled(director, feed(12))
        #expect(ended?.scenes.last?.to == 11 && wire.bodies.count == 2)
    }

    @Test("Nobody is asked who may not be")
    func rules() async throws {
        for (address, ready, stays, asks) in [
            ("http://127.0.0.1:9", false, false, 0), ("https://api.example.com", true, false, 0),
            ("http://192.168.1.9:80", true, true, 0), ("http://192.168.1.9:80", true, false, 1),
        ] {
            let wire = Wire()
            let director = director(wire, address: address, ready: ready)
            for _ in 0..<10 {
                #expect(director.show(feed(12), staysHere: stays) != nil)
                try await Task.sleep(for: .milliseconds(8))
            }
            #expect(wire.bodies.count == asks, "\(address) \(ready) \(stays)")
        }
    }

    @Test("A model that does not answer is left alone, and a page put away asks for nothing")
    func restraint() async throws {
        let wire = Wire(fails: true)
        let failing = director(wire)
        for _ in 0..<15 {
            _ = failing.show(feed(12))
            try await Task.sleep(for: .milliseconds(8))
        }
        #expect(wire.bodies.count == 1)
        #expect(PictureStory.isWorthTelling(feed(4)) == false && failing.show(feed(4)) == nil)
    }

    @Test("What was told is on file for the next launch, and only for the same pictures")
    func onFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("stories-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = PictureStoryShelf(folder: folder)
        let first = Wire()
        _ = try await settled(director(first, shelf: shelf), feed(12))
        for _ in 0..<100 where shelf.pages(for: "turn").isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        let second = Wire()
        #expect(director(second, ready: false, shelf: shelf).show(feed(12))?.title == "Told")
        #expect(second.bodies.isEmpty)
        #expect(director(Wire(), ready: false, shelf: shelf).show(feed(9))?.title == nil)
    }
}
