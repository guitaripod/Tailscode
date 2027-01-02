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

    @Test("The model names the scenes it is given, one name each, and anything else is no answer")
    func answersAreChecked() throws {
        let reel = PictureReel(feed(200))
        for chapter in reel.chapters {
            let ask = PictureStoryAsk.make(reel, chapter: chapter, isOpen: false, prompt: "Fix it", language: "English")
            #expect(ask.user.contains("PICTURE 1: \(chapter.lowerBound).png"))
            let names = ask.parts.indices.map { "\"fixed thing \($0).\"" }
            func written(_ names: [String], title: String = "Things") -> String {
                "```json\n{\"title\":\"\(title)\",\"now\":\"All fixed.\",\"stages\":[\(names.joined(separator: ","))]}\n```"
            }
            let told = try #require(ask.read(written(names), reel: reel))
            #expect(told.scenes.map(\.pictures) == ask.parts && told.scenes.allSatisfy(\.isModelWritten))
            #expect(told.scenes.first?.says == "Fixed thing 0")
            #expect(told.scenes.first?.from == chapter.lowerBound && told.scenes.last?.to == chapter.upperBound)
            for bad in ["", "no", "{}", written(names, title: ""), written(Array(names.dropLast())), written(names + names)] {
                #expect(ask.read(bad, reel: reel) == nil)
            }
        }
    }

    @Test("A scene stands beside the first version of the picture it leads with, and no other picture")
    func pairsAreVersions() throws {
        let reel = PictureReel(feed(20, shown: [7]))
        let scene = reel.scene(2...9)
        #expect(scene.lead == 7 && scene.before == 3)
        #expect(reel.scene(6...7).before == nil && reel.scene(4...4).before == nil)
        #expect(reel.scene(2...9, named: "Named").saw != nil && scene.saw == nil)
    }

    @Test("Secrets and paths never reach a model")
    func nothingPrivate() {
        var feed = feed(6)
        feed.sections[1] = PictureFeed.Section(
            id: "x", words: "Signed in with API_TOKEN=hunter2 and looked again.", at: Date(), pictures: feed.sections[1].pictures)
        let reel = PictureReel(feed)
        for ask in [
            PictureStoryAsk.make(reel, chapter: 0...5, isOpen: false, prompt: "PASSWORD=hunter2 go"),
                    ] {
            #expect(!ask.user.contains("hunter2") && !ask.user.contains("/w/"))
        }
    }

    private func layout(
        _ story: PictureStory, width: Double, opened: Set<Int> = [], aspect: Double? = 1.6, gone: Set<Int> = [],
        holdsRoom: Bool = false
    ) -> PictureStoryLayout {
        PictureStoryLayout(
            story: story, dates: [], width: width, opened: opened, shape: { _ in aspect }, isGone: { gone.contains($0) },
            holdsRoom: holdsRoom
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
                }, byline: "B")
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

    @Test("A model on a server is asked for each name under its part's key, and reads every picture and word once")
    func keyed() throws {
        let reel = PictureReel(feed(60, every: 3))
        let ask = PictureStoryAsk.make(reel, chapter: 0...59, isOpen: false, prompt: nil, language: "English", isKeyed: true)
        let keys = ask.parts.indices.map { String(format: "part%02d", $0 + 1) }
        #expect(keys.count > 2 && ask.system.contains(keys.last ?? "-"))
        for index in stride(from: 0, to: 60, by: 3) {
            #expect(ask.user.components(separatedBy: "Words before picture \(index + 1),").count == 2)
        }
        let body = String(decoding: ask.body(model: "m"), as: UTF8.self)
        #expect(keys.allSatisfy { body.contains("\"\($0)\":{") })
        var answer = Dictionary(uniqueKeysWithValues: keys.map { ($0, "Fixed " + $0) })
        answer["title"] = "T"
        answer["now"] = "N"
        func read() throws -> PictureStoryAsk.Told? {
            ask.read(String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self), reel: reel)
        }
        #expect(try read()?.scenes.map(\.says) == keys.map { "Fixed " + $0 })
        answer[keys[1]] = nil
        #expect(try read() == nil)
    }

    @Test("Words that arrive move no picture where the head keeps their room")
    func headHolds() {
        let waiting = PictureStory.outline(of: feed(60))
        let told = PictureStory(
            title: "A page that was put right", now: "It stands.",
            scenes: waiting.scenes.map {
                PictureStory.Scene(
                    says: "Put it right", saw: $0.saw, from: $0.from, to: $0.to, lead: $0.lead, before: $0.before,
                    isModelWritten: true)
            }, byline: "By Mine")
        func stands(_ story: PictureStory, _ width: Double) -> [Double] {
            layout(story, width: width, holdsRoom: true).items.filter { $0.picture != nil }.map(\.y)
        }
        let writing = PictureStory(
            title: nil, now: nil, scenes: waiting.scenes, byline: "By Mine", reading: 0...59)
        for width in [700.0, 900, 1_240] { #expect(stands(writing, width) == stands(told, width)) }
    }

    @Test("A picture that is gone never leads while the scene has another, and a pair waits for its shapes")
    func leadsStand() throws {
        let scene = PictureStory.Scene(says: "A", saw: nil, from: 0, to: 5, lead: 5, before: 1, isModelWritten: true)
        let story = PictureStory(title: nil, now: nil, scenes: [scene], byline: nil)
        func leads(_ page: PictureStoryLayout) -> [PictureStoryLayout.Kind] {
            page.items.map(\.kind).filter { if case .lead = $0 { true } else if case .before = $0 { true } else { false } }
        }
        #expect(leads(layout(story, width: 343)) == [.before(1), .lead(5)])
        #expect(leads(layout(story, width: 343, aspect: nil)) == [.lead(5)])
        #expect(leads(layout(story, width: 343, aspect: nil, holdsRoom: true)) == [.before(1), .lead(5)])
        #expect(leads(layout(story, width: 343, gone: [5])) == [.lead(4)])
        #expect(leads(layout(story, width: 343, gone: Set(0...5))) == [.lead(5)])
    }
}

/// The desk that asks: who is asked, how often, and what a page shows meanwhile.
@Suite("Picture director", .serialized)
struct PictureDirectorTests {
    private final class Device: PictureSceneModel, @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [PictureStoryAsk] = []
        var asks: [PictureStoryAsk] { lock.withLock { seen } }
        let writes: Bool
        let mayTell: Bool
        init(writes: Bool = true, mayTell: Bool = true) {
            self.writes = writes
            self.mayTell = mayTell
        }

        let name = "Apple"
        let place = "this Mac"
        let isAvailable = true
        let isWarm = false
        let needsRest = false

        func tell(fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?) async -> (ask: NeuralGistAsk, text: String)? { nil }

        func direct(
            fitting make: @escaping @Sendable (Int) -> PictureStoryAsk?
        ) async -> (ask: PictureStoryAsk, text: String)? {
            guard let ask = make(80) else { return nil }
            lock.withLock { seen.append(ask) }
            guard writes else { return nil }
            let names = ask.parts.map { "\"Fixed \($0.lowerBound)\"" }.joined(separator: ",")
            return (ask, "{\"title\":\"Told\",\"now\":\"Done.\",\"stages\":[\(names)]}")
        }
    }

    /// A server that must never hear of a turn's pictures.
    private final class Server: NeuralGistTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var posts: Int { lock.withLock { count } }
        func post(_ url: URL, body: Data) async throws -> Data {
            lock.withLock { count += 1 }
            throw URLError(.cannotConnectToHost)
        }
    }

    /// The person's own model as its server answers: a name for each scene the ask holds it to, after it said
    /// the ask is too long `refusals` times.
    private final class OwnModelServer: NeuralGistTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var bodies: [String] = []
        private var refusals: Int
        private let pause: Duration
        init(refusals: Int = 0, pause: Duration = .zero) {
            self.refusals = refusals
            self.pause = pause
        }

        var asks: [String] { lock.withLock { bodies } }

        func post(_ url: URL, body: Data) async throws -> Data {
            try await Task.sleep(for: pause)
            let text = String(decoding: body, as: UTF8.self)
            let isRefused = lock.withLock { () -> Bool in
                bodies.append(text)
                refusals -= 1
                return refusals >= 0
            }
            if isRefused { throw NeuralGistTooLong() }
            let keys = Set(text.matches(of: /"(part\d\d)":\{/).map { String($0.1) })
            var names = Dictionary(uniqueKeysWithValues: keys.map { ($0, "Fixed " + $0.suffix(2)) })
            names["title"] = "Told"
            names["now"] = "Done."
            let told = try JSONSerialization.data(withJSONObject: names)
            return try JSONSerialization.data(withJSONObject: [
                "choices": [["message": ["content": String(decoding: told, as: UTF8.self)]]]
            ])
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
        _ device: Device?, isOn: Bool = true, server: any NeuralGistTransport = Server(), shelf: PictureStoryShelf? = nil,
        address: String = "http://127.0.0.1:9", isReady: Bool = true, asksFiled: Bool = false
    ) -> PictureDirector {
        let desk = NeuralGistDesk(
            transport: server, helper: { ImageGenHelper(address: address, model: "m", label: "Mine") },
            isOn: { isOn }, isReady: { _ in isReady }, duty: DeviceModelDuty())
        desk.useDevice(device)
        return PictureDirector(desk: desk, duty: DeviceModelDuty(), shelf: shelf, asksFiled: asksFiled)
    }

    private func settled(_ director: PictureDirector, _ feed: PictureFeed) async throws -> PictureStory? {
        for _ in 0..<200 {
            let story = director.show(feed)
            if story?.scenes.allSatisfy(\.isModelWritten) == true { return story }
            try await Task.sleep(for: .milliseconds(10))
        }
        return director.show(feed)
    }

    private func shown(_ director: PictureDirector, _ feed: PictureFeed, times: Int = 15) async throws -> PictureStory? {
        for _ in 0..<times {
            _ = director.show(feed)
            try await Task.sleep(for: .milliseconds(8))
        }
        return director.show(feed)
    }

    @Test("A page is named once, however often it is drawn")
    func toldOnce() async throws {
        let device = Device()
        let director = director(device)
        let story = try await settled(director, feed(12))
        #expect(story?.title == "Told" && story?.now == "Done." && story?.byline?.contains("Apple") == true)
        _ = try await shown(director, feed(12))
        #expect(device.asks.count == 1)
    }

    @Test("A long turn is named from its newest stretch back")
    func newestFirst() async throws {
        let device = Device()
        let feed = feed(200)
        let story = try await settled(director(device), feed)
        let chapters = PictureReel(feed).chapters
        #expect(chapters.count > 2 && device.asks.map(\.chapter) == chapters.reversed())
        #expect(story?.scenes.first?.from == 0 && story?.scenes.last?.to == 199)
    }

    @Test("A running turn shows what it adds, and is named again when it ends")
    func grows() async throws {
        let device = Device()
        let director = director(device)
        _ = try await settled(director, feed(10, isOpen: true))
        let grown = try await shown(director, feed(12, isOpen: true))
        #expect(grown?.scenes.last?.from == 10 && grown?.scenes.last?.isModelWritten == false)
        #expect(device.asks.count == 1)
        let ended = try await settled(director, feed(12))
        #expect(ended?.scenes.last?.to == 11 && device.asks.count == 2)
    }

    @Test("No server is ever asked, the person's own model among them, whatever the device can do")
    func onlyTheDevice() async throws {
        for (device, isOn) in [(nil, true), (Device(mayTell: false), true), (Device(), false), (Device(writes: false), true)] {
            let server = Server()
            let story = try await shown(director(device, isOn: isOn, server: server), feed(12))
            #expect(story?.scenes.isEmpty == false && story?.scenes.contains { $0.isModelWritten } == false)
            #expect(server.posts == 0)
            #expect((device?.asks.count ?? 0) == (device?.writes == false ? 1 : 0))
        }
        #expect(PictureStory.isWorthTelling(feed(4)) == false && director(Device()).show(feed(4)) == nil)
    }

    @Test("Where a computer has no model of its own the person's names the scenes, once, and the page says so from the start")
    func yoursNames() async throws {
        let server = OwnModelServer(pause: .milliseconds(30))
        let director = director(nil, server: server, asksFiled: true)
        let first = try #require(director.show(feed(12)))
        #expect(first.isWriting && first.byline?.contains("Mine") == true && first.scenes.allSatisfy(first.isAwaited))
        let story = try await settled(director, feed(12))
        #expect(story?.title == "Told" && story?.isWriting == false && story?.byline == first.byline)
        #expect(story?.scenes.map(\.pictures) == first.scenes.map(\.pictures))
        #expect(story?.scenes.enumerated().allSatisfy { $1.says == String(format: "Fixed %02d", $0 + 1) } == true)
        _ = try await shown(director, feed(12))
        #expect(server.asks.count == 1)
    }

    @Test("A long turn costs the person's model only the stretches the reader stops at")
    func nearOnly() async throws {
        let server = OwnModelServer()
        let director = director(nil, server: server, asksFiled: true)
        let feed = feed(200)
        let chapters = PictureReel(feed).chapters
        for _ in 0..<20 {
            _ = director.show(feed, near: 199...199)
            try await Task.sleep(for: .milliseconds(8))
        }
        #expect(server.asks.count == 1)
        for _ in 0..<20 {
            _ = director.show(feed, near: 0...3)
            try await Task.sleep(for: .milliseconds(8))
        }
        let story = director.show(feed, near: 0...3)
        #expect(server.asks.count == 2 && chapters.count > 2)
        #expect(story?.scenes.first?.isModelWritten == true && story?.scenes.last?.isModelWritten == true)
        for _ in 0..<200 where server.asks.count < chapters.count {
            _ = director.show(feed)
            try await Task.sleep(for: .milliseconds(10))
        }
        _ = try await shown(director, feed)
        #expect(server.asks.count == chapters.count)
    }

    @Test("The person's model is left alone asleep, switched off or away from a chat that stays here, and nothing says it writes")
    func yoursLeftAlone() async throws {
        for (isOn, isReady, address, staysHere) in [
            (false, true, "http://127.0.0.1:9", false), (true, false, "http://127.0.0.1:9", false),
            (true, true, "http://100.64.0.9:9", true),
        ] {
            let server = OwnModelServer()
            let director = director(nil, isOn: isOn, server: server, address: address, isReady: isReady, asksFiled: true)
            for _ in 0..<15 {
                _ = director.show(feed(12), staysHere: staysHere)
                try await Task.sleep(for: .milliseconds(8))
            }
            let story = try #require(director.show(feed(12), staysHere: staysHere))
            #expect(server.asks.isEmpty && !story.isWriting && story.byline == nil && !story.scenes.isEmpty)
        }
    }

    @Test("An ask its server finds too long goes again with less of what was said")
    func shorterAgain() async throws {
        let server = OwnModelServer(refusals: 1)
        let story = try await settled(director(nil, server: server, asksFiled: true), feed(12))
        #expect(story?.title == "Told" && server.asks.count == 2)
    }

    @Test("What was named is on file for the next launch, and only for the same pictures")
    func onFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("stories-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = PictureStoryShelf(folder: folder)
        _ = try await settled(director(Device(), shelf: shelf), feed(12))
        for _ in 0..<200 where shelf.pages(for: "turn").isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(director(nil, shelf: shelf).show(feed(12))?.title == "Told")
        #expect(director(nil, shelf: shelf).show(feed(9))?.title == nil)
    }

    #if DEBUG
        private static let script = """
            {"asked": "Make a robot.", "ended": "Done.", "goesOn": "One more.", "steps": [
            {"says": "I will build the shape in clay first.", "does": "Render the clay", "pictures": ["robot@1.png", "robot@2.png"]},
            {"says": "The head is far too small for it.", "does": "Render a bigger head", "pictures": ["robot@3.png", "robot@4.png"]},
            {"says": "Now it needs a face that is alive.", "does": "Render the face", "pictures": ["robot@5.png"]}],
            "told": {"title": "A robot", "now": "It waves.", "stages": ["Built it in clay", "Gave it a face"]}}
            """

        @Test("A staged turn says what its folder holds, and its stand-in writes the story anew at every launch", arguments: [true, false])
        func staged(isOpen: Bool) async throws {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("turn-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(Self.script.utf8).write(to: folder.appendingPathComponent("turn.json"))
            let made = PictureWorkDemo.conversation(names: [], in: folder.path, isOpen: isOpen)
            #expect(made.staged.count == (isOpen ? 5 : 6))
            let feed = try #require(TurnPictures.feed(turn: PictureWorkDemo.prompt, in: made.messages, turnOpen: isOpen))
            #expect(feed.count == 5)

            let told = try #require(PictureWorkScript.read(in: folder.path)?.told)
            let shelf = PictureStoryShelf(folder: folder.appendingPathComponent("shelf"))
            for _ in 0..<2 {
                let director = director(nil, shelf: shelf)
                director.stage(PictureStoryStage(told, name: "Apple Intelligence", place: "on this iPad", thinking: .milliseconds(20)))
                #expect(director.show(feed)?.title == nil)
                let story = try await settled(director, feed)
                #expect(story?.title == "A robot" && story?.scenes.map(\.says) == told.stages)
            }
            #expect(shelf.pages(for: PictureWorkDemo.prompt).isEmpty)
        }

        @Test("A stand-in says nothing about a turn that is not the one it was given for")
        func standInKnowsItsTurn() async throws {
            let told = try JSONDecoder().decode(
                PictureWorkScript.Told.self, from: Data(#"{"title": "A", "now": "B", "stages": ["C"]}"#.utf8))
            let director = director(nil)
            director.stage(PictureStoryStage(told, name: "A", place: "here", thinking: .zero))
            #expect(try await shown(director, feed(12))?.title == nil)
        }
    #endif
}
