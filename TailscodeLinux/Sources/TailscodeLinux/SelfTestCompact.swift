import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What a press on a gallery asked for, kept where a `@Sendable` closure can write it.
private final class OpenedPicture: @unchecked Sendable {
    var value: (String, String)?
}

/// A clock that only moves when it is told to, so the plate's 120 ms and 250 ms are proven as
/// arithmetic rather than waited for.
private final class FakeClock: @unchecked Sendable {
    private var now: UInt32 = 0
    private var pending: [(due: UInt32, order: Int, work: @Sendable () -> Void)] = []
    private var counter = 0

    func schedule(_ delay: UInt32, _ work: @escaping @Sendable () -> Void) {
        counter += 1
        pending.append((now + delay, counter, work))
    }

    func advance(_ milliseconds: UInt32) {
        let target = now + milliseconds
        while let next = pending.filter({ $0.due <= target }).min(by: { ($0.due, $0.order) < ($1.due, $1.order) }) {
            pending.removeAll { $0.order == next.order }
            now = max(now, next.due)
            next.work()
        }
        now = target
    }
}

private final class AskedLog: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [String] = []

    func note(_ url: String) {
        lock.lock()
        urls.append(url)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}

extension SelfTest {
    /// Everything the compact chat promises that does not need a person looking: the one table of
    /// gaps over the Linux row kinds, when a rail may exist, where its plate goes, when the plate
    /// opens and goes, how pictures chunk into strips, the rail drawn in every stage of its life
    /// from stubbed facts and torn down mid-fetch, and the density reaching the stylesheet.
    static func checkCompactChat() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("compact chat: \(label)") }
            checks += 1
        }

        try checkGaps(expect)
        try checkRailSettling(expect)
        try checkPlacementAndTiming(expect)
        try checkGalleries(expect)
        try checkDensityStyle(expect)
        guard Gtk.hasDisplay else { return checks }
        try checkRailWidgets(expect)
        try checkTextureCache(expect)
        try checkLonePicture(expect)
        try checkModel3DCard(expect)
        try checkDecodeGate(expect)
        return checks
    }

    static let tinyPicture = "iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAFElEQVR4nGM8oaHBgA0wYRUdtBIA4DgBKJ8lCQoAAAAASUVORK5CYII="

    /// The device-wide picture store sheds the picture drawn longest ago and never one a widget is
    /// showing, is shared by every transcript, gives relief when asked, remembers a failure, and
    /// keeps previews small enough that a long session's screenshots fit it whole.
    private static func checkTextureCache(_ expect: (Bool, String) throws -> Void) throws {
        let png = Data(base64Encoded: tinyPicture) ?? Data()
        func decode() -> DecodedPreview? { PictureDecode.preview(of: png) }
        func stored(_ store: PictureStore, _ key: String) throws {
            guard let preview = decode() else {
                try expect(false, "the stand-in picture decodes")
                return
            }
            store.store(preview, forKey: key)
        }
        try expect(png.count > 0 && decode() != nil, "the stand-in picture decodes")

        let store = PictureStore(byteCap: 3 * 8 * 8 * 4 + 16, grace: 0)
        let context = TranscriptContext(pictures: store)
        let sibling = TranscriptContext(pictures: store)
        let landed = LandedKeys()
        sibling.onPictureLanded = { landed.add($0) }
        for key in ["p0", "p1", "p2"] { try stored(store, key) }
        try expect(context.texture(forKey: "p0") != 0, "a picture just stored reads back")
        try expect(
            sibling.texture(forKey: "p0") == context.texture(forKey: "p0"),
            "two transcripts read the same preview from the one store")
        try expect(
            landed.keys == ["p0", "p1", "p2"],
            "a picture landing is told to every transcript, whoever asked for it")
        try expect(
            context.dimensions(forKey: "p0")?.0 == 8, "the original's pixel size is kept for the caption")
        try stored(store, "p3")
        try expect(
            context.texture(forKey: "p0") != 0, "the picture drawn most recently outlives one decoded earlier")
        try expect(
            context.texture(forKey: "p1") == 0, "the picture drawn longest ago is the one let go")
        try expect(
            context.texture(forKey: "p2") != 0 && context.texture(forKey: "p3") != 0,
            "the rest stay")
        try expect(
            store.cachedBytes == 3 * 8 * 8 * 4, "the bytes counted are the bytes the previews hold")

        let shownTexture = OpaquePointer(bitPattern: Int(context.texture(forKey: "p2")))
        let shown = shownTexture.flatMap { tailscode_picture_for_texture($0) }
        try expect(
            shown != nil && shownTexture.map { tailscode_texture_held_elsewhere($0) != 0 } == true,
            "a picture widget holds a reference to the preview, not a copy of it")
        try stored(store, "p4")
        try expect(
            context.texture(forKey: "p2") != 0,
            "a preview a widget is showing is never shed, however long ago it was drawn")
        try expect(store.count == 3, "what is shed instead is something nothing shows")

        store.relieve(.all)
        try expect(
            context.texture(forKey: "p2") != 0, "relief at the critical level spares what is on screen")
        try expect(
            context.texture(forKey: "p4") == 0 && context.texture(forKey: "p0") == 0,
            "relief at the critical level empties what nothing shows")
        try expect(store.count == 1, "only the shown preview is left after relief")
        if let shown {
            g_object_ref_sink(UnsafeMutableRawPointer(shown))
            g_object_unref(UnsafeMutableRawPointer(shown))
        }

        let steady = PictureStore(byteCap: 1 << 20, grace: 60)
        try stored(steady, "fresh")
        steady.relieve(.all)
        try expect(
            steady.texture(forKey: "fresh") != 0,
            "a picture that landed a moment ago is not shed before its row has been built")

        let failing = PictureStore(byteCap: 1 << 20, grace: 0)
        try expect(failing.claim("x", urgent: false, at: 0), "a picture nobody asked for is asked for")
        try expect(!failing.claim("x", urgent: false, at: 0), "one on its way is not asked for twice")
        failing.fail("x", at: 10)
        try expect(!failing.claim("x", urgent: false, at: 20), "a failure is left alone for a while")
        try expect(failing.claim("x", urgent: false, at: 71), "and asked for again once it has waited")
        failing.fail("x", at: 71)
        try expect(failing.claim("x", urgent: false, at: 140), "the second retry is allowed")
        failing.fail("x", at: 140)
        try expect(!failing.claim("x", urgent: false, at: 1000), "a picture that failed three times is let be")
        try expect(failing.claim("x", urgent: true, at: 1000), "unless a person asks for it by hand")
        try stored(failing, "x")
        try expect(failing.has("x") && !failing.claim("x", urgent: false, at: 2000), "arrival ends the asking")

        var width: Int32 = 0
        var height: Int32 = 0
        let reduced = png.withUnsafeBytes { buffer in
            buffer.baseAddress.flatMap {
                tailscode_texture_scaled($0, gsize(buffer.count), 4, &width, &height)
            }
        }
        try expect(
            reduced.map { tailscode_texture_width($0) == 4 && tailscode_texture_height($0) == 4 } == true
                && width == 8 && height == 8,
            "a preview is made at its final size and the original's size is reported")
        if let reduced { g_object_unref(UnsafeMutableRawPointer(reduced)) }
        try expect(
            TranscriptContext.bubbleMaxDimension <= 720,
            "a transcript preview is no larger than a strip thumbnail or poster can use")
    }

    /// The decode gate holds to its width and serves what is waiting by who is asked for most
    /// urgently: a picture somebody opened, then the newest row, then the rest.
    private static func checkDecodeGate(_ expect: (Bool, String) throws -> Void) throws {
        let gate = ImageDecodeGate()
        gate.adapt(to: .loaded)
        let release = DispatchSemaphore(value: 0)
        let started = DispatchSemaphore(value: 0)
        let finished = DispatchGroup()
        let order = LandedKeys()
        finished.enter()
        Task {
            _ = await gate.run {
                started.signal()
                release.wait()
            }
            finished.leave()
        }
        started.wait()
        for (name, urgent, rank) in [("older", false, 1), ("newest", false, 9), ("opened", true, 0)] {
            finished.enter()
            Task {
                _ = await gate.run(urgent: urgent, rank: rank) { order.add(name) }
                finished.leave()
            }
        }
        Thread.sleep(forTimeInterval: 0.3)
        release.signal()
        let settled = finished.wait(timeout: .now() + 10) == .success
        try expect(settled, "every waiting decode runs once the gate is free")
        try expect(
            order.keys == ["opened", "newest", "older"],
            "the picture somebody opened goes first, then the newest row, then the rest")
    }

    private static func row(_ key: String, _ kind: TranscriptRow.Kind) -> TranscriptRow {
        TranscriptRow(key: key, kind: kind)
    }

    private static func checkGaps(
        _ expect: (Bool, String) throws -> Void
    ) throws {
        let compact = ChatMetrics.metrics(for: .compact, input: .pointer)
        let comfortable = ChatMetrics.metrics(for: .comfortable, input: .pointer)
        let sequence: [TranscriptRow] = [
            row("p1", .userText("ask", messageID: "u1")),
            row("a1", .agentProse(text: "one", markup: "one")),
            row("a2", .agentProse(text: "two", markup: "two")),
            row("r1", .reasoning("hm")),
            row("r2", .reasoning("hm again")),
            row("c1", .codeBlock(language: "swift", body: "let x = 1")),
            row("rail", .linkRail(urls: ["https://a.example"])),
            row("s1", .pictures([])),
            row("s2", .pictures([])),
            row("br", .turnBreak),
            row("p2", .userText("again", messageID: "u2")),
        ]
        let table = TranscriptGaps.margins(for: sequence, metrics: compact)
        try expect(table.count == sequence.count, "one margin per row")
        try expect(table[0] == 0, "the first row has no air above it")
        try expect(
            table[1] == compact.gap(from: .prompt, to: .prose)
                && table[1] == compact.paragraphGap,
            "a prompt is the heading of its answer, set a paragraph apart: \(table[1])")
        try expect(table[2] == compact.paragraphGap, "paragraph to paragraph: \(table[2])")
        try expect(
            table[3] == compact.proseToFurnitureGap, "prose to a flat line: \(table[3])")
        try expect(table[4] == compact.furnitureGap, "one flat line to the next: \(table[4])")
        try expect(table[5] == compact.proseToCodeGap, "a flat line to code: \(table[5])")
        try expect(
            table[6] == compact.gap(from: .code, to: .rail), "code to a rail: \(table[6])")
        try expect(
            table[7] == compact.gap(from: .rail, to: .picture), "a rail to a picture gallery: \(table[7])")
        try expect(table[8] == compact.pictureRowGap, "a gallery beside a gallery: \(table[8])")
        try expect(
            table[9] == compact.turnGap / 2 && table[10] == compact.turnGap / 2,
            "a turn break splits the turn gap across its rule: \(table[9]) \(table[10])")
        let airy = TranscriptGaps.margins(for: sequence, metrics: comfortable)
        try expect(
            zip(table, airy).allSatisfy { $0 <= $1 } && table != airy,
            "no compact gap is larger than its comfortable twin, and the two differ")
        try expect(
            TranscriptGaps.margins(for: [], metrics: compact).isEmpty
                && TranscriptGaps.margins(for: [sequence[1]], metrics: compact) == [0],
            "nothing, and one row, are handled")
        let classes = Set(
            TranscriptRow.Kind.sampleKindsForClasses.compactMap {
                TranscriptRow(key: "k", kind: $0).chatClass
            })
        try expect(
            classes.isSuperset(of: [.prompt, .prose, .code, .furniture, .seam, .rail, .picture]),
            "every class of the table is the class of some row kind: \(classes)")
    }

    private static func message(_ id: String, _ parts: [MessagePart]) -> ChatMessage {
        ChatMessage(id: id, role: .assistant, agentType: .claudeCode, parts: parts, createdAt: Date())
    }

    private static func text(_ id: String, _ words: String) -> MessagePart {
        MessagePart(id: id, kind: .text(words))
    }

    private static func railURLs(_ rows: [TranscriptRow]) -> [[String]] {
        rows.compactMap { row in
            if case .linkRail(let urls) = row.kind { return urls }
            return nil
        }
    }

    private static func checkRailSettling(
        _ expect: (Bool, String) throws -> Void
    ) throws {
        let prose =
            "See https://a.example/1 and https://a.example/1 then https://b.example, https://c.example and https://d.example for more."
        let sealed = TranscriptRow.rows(for: message("m", [text("t", prose)]), sealed: true)
        try expect(
            railURLs(sealed) == [
                [
                    "https://a.example/1", "https://b.example", "https://c.example",
                    "https://d.example",
                ]
            ], "a settled run earns one rail: every address once, in order, not three: \(railURLs(sealed))")
        guard let proseIndex = sealed.firstIndex(where: { row in
            if case .agentProse = row.kind { return true }
            return false
        }), sealed.indices.contains(proseIndex + 1), sealed[proseIndex + 1].isLinkRail
        else { throw SelfTestFailure("compact chat: the rail docks directly under its paragraph") }
        try expect(true, "the rail docks directly under the paragraph that mentioned it")
        try expect(
            sealed[proseIndex + 1].key == "m:rail0" && Set(sealed.map(\.key)).count == sealed.count,
            "the rail has a key of its own and every row's is its own")

        let streaming = TranscriptRow.rows(for: message("m", [text("t", prose)]), sealed: false)
        try expect(
            railURLs(streaming).isEmpty,
            "a run still being written has no rail: its own growth would keep pushing it down")

        let closed = TranscriptRow.rows(
            for: message(
                "m",
                [
                    text("t", prose), MessagePart(id: "th", kind: .reasoning("thinking")),
                    text("u", "and later https://e.example/tail"),
                ]), sealed: false)
        try expect(
            railURLs(closed).count == 1 && railURLs(closed)[0].count == 4,
            "a run followed by furniture has closed even while the turn is open — and the run after it has not: \(railURLs(closed))")
        try expect(
            closed.contains { $0.key == "m:rail0" } && !closed.contains { $0.key == "m:rail1" },
            "the first rail is the message's first")

        let both = TranscriptRow.rows(
            for: message(
                "m",
                [
                    text("t", "first https://a.example"),
                    MessagePart(id: "th", kind: .reasoning("thinking")),
                    text("u", "second https://b.example"),
                ]), sealed: true)
        try expect(
            railURLs(both) == [["https://a.example"], ["https://b.example"]]
                && both.map(\.key).contains("m:rail0") && both.map(\.key).contains("m:rail1"),
            "prose, furniture and more prose is two runs and two rails")

        let withCode = TranscriptRow.rows(
            for: message(
                "m", [text("t", "link https://a.example\n\n```\nlet x = 1\n```\n\nmore words")]),
            sealed: true)
        let kinds = withCode.map { row -> String in
            switch row.kind {
            case .agentProse: return "prose"
            case .codeBlock: return "code"
            case .linkRail: return "rail"
            default: return "other"
            }
        }
        try expect(
            kinds == ["prose", "code", "prose", "rail"],
            "code inside a run does not end it, and the rail docks under the run's last paragraph: \(kinds)")

        let many = (0..<15).map { "https://host\($0).example/p" }.joined(separator: " ")
        let capped = TranscriptRow.rows(for: message("m", [text("t", many)]), sealed: true)
        try expect(
            railURLs(capped).first?.count == LinkRailPolicy.limit,
            "a longer run is capped at \(LinkRailPolicy.limit)")

        setenv("TAILSCODE_LINKS", "0", 1)
        let off = TranscriptRow.rows(for: message("m", [text("t", prose)]), sealed: true)
        unsetenv("TAILSCODE_LINKS")
        try expect(railURLs(off).isEmpty, "the one switch off means no rail at all")

        let builder = TranscriptRowBuilder()
        let before = railURLs(builder.rows(for: [message("m", [text("t", prose)])])).count
        setenv("TAILSCODE_LINKS", "0", 1)
        let plain = railURLs(builder.rows(for: [message("m", [text("t", prose)])])).count
        unsetenv("TAILSCODE_LINKS")
        let after = railURLs(builder.rows(for: [message("m", [text("t", prose)])])).count
        try expect(
            before == 1 && plain == 0 && after == before,
            "flipping the switch rebuilds the same message with and without its rail, memo included: \(before) \(plain) \(after)")

        setenv("TAILSCODE_DENSE", "0", 1)
        let comfortable = Preferences.chatDensity
        setenv("TAILSCODE_DENSE", "1", 1)
        let compact = Preferences.chatDensity
        unsetenv("TAILSCODE_DENSE")
        try expect(
            comfortable == .comfortable && compact == .compact
                && Preferences.chatDensity == ChatDensitySetting.current,
            "TAILSCODE_DENSE maps onto the setting — 0 comfortable, 1 compact — and lets go of it")
        let rail = sealed[proseIndex + 1]
        try expect(
            rail.streamedText == nil && !rail.isPromptBlock && rail.searchText.contains("a.example"),
            "a rail streams nothing, is not part of the prompt, and searches by its addresses")
    }

    private static func checkPlacementAndTiming(
        _ expect: (Bool, String) throws -> Void
    ) throws {
        let atTheTail = LinkRailPlacement.place(
            railX: 40, railY: 600, railHeight: 24, overlayWidth: 900, overlayHeight: 640,
            plateWidth: 440, plateHeight: 146)
        try expect(
            atTheTail.upward && atTheTail.y == 600 - 146 - LinkRailPlacement.gap,
            "a rail with no room below opens its plate upward: \(atTheTail)")
        let high = LinkRailPlacement.place(
            railX: 40, railY: 100, railHeight: 24, overlayWidth: 900, overlayHeight: 640,
            plateWidth: 440, plateHeight: 146)
        try expect(
            !high.upward && high.y == 100 + 24 + LinkRailPlacement.gap,
            "a rail with room below opens downward: \(high)")
        let crampedAbove = LinkRailPlacement.place(
            railX: 40, railY: 60, railHeight: 24, overlayWidth: 900, overlayHeight: 120,
            plateWidth: 440, plateHeight: 146)
        try expect(
            crampedAbove.upward && crampedAbove.y == 0,
            "with room on neither side the roomier wins — above, held to the top: \(crampedAbove)")
        let crampedBelow = LinkRailPlacement.place(
            railX: 40, railY: 10, railHeight: 24, overlayWidth: 900, overlayHeight: 120,
            plateWidth: 440, plateHeight: 146)
        try expect(
            !crampedBelow.upward && crampedBelow.y == 36,
            "and below when that is the roomier side: \(crampedBelow)")
        let edge = LinkRailPlacement.place(
            railX: 800, railY: 100, railHeight: 24, overlayWidth: 900, overlayHeight: 640,
            plateWidth: 440, plateHeight: 146)
        try expect(edge.x == 460, "the plate is pulled inside the overlay: \(edge.x)")
        let metrics = ChatMetrics.metrics(for: .compact, input: .pointer)
        try expect(
            LinkRailPlate.plateHeight(rows: 3, metrics: metrics) == 108
                && LinkRailPlate.plateHeight(rows: 12, metrics: metrics) == 288
                && LinkRailPlate.opensUpward(roomBelow: 100, plateHeight: 108),
            "three rows are 108 and twelve scroll past eight at 288")

        let clock = FakeClock()
        let machine = RailHoverMachine(schedule: { clock.schedule($0, $1) })
        var opened: [Int] = []
        var closed: [Int] = []
        machine.onOpen = { opened.append($0) }
        machine.onClose = { closed.append($0) }

        machine.move(over: .rail(1))
        clock.advance(119)
        try expect(opened.isEmpty, "a pointer on a rail for 119 ms has opened nothing")
        clock.advance(1)
        try expect(opened == [1] && machine.open == 1, "and at 120 ms the plate opens")

        machine.move(over: nil)
        clock.advance(249)
        try expect(closed.isEmpty, "a pointer off both for 249 ms has closed nothing")
        clock.advance(1)
        try expect(closed == [1] && machine.open == nil, "and at 250 ms it closes")

        machine.move(over: .rail(1))
        clock.advance(120)
        machine.move(over: nil)
        clock.advance(200)
        machine.move(over: .plate(1))
        clock.advance(1000)
        try expect(machine.open == 1, "reaching the plate in time keeps it open for as long as the pointer is on it")
        machine.move(over: nil)
        machine.move(over: nil)
        clock.advance(249)
        machine.move(over: .rail(1))
        clock.advance(1000)
        try expect(machine.open == 1, "returning to the rail cancels the close, and moves while off do not restart it")
        machine.move(over: nil)
        clock.advance(250)
        try expect(machine.open == nil, "and leaving again closes it")

        opened = []
        machine.move(over: .rail(2))
        clock.advance(60)
        machine.move(over: nil)
        clock.advance(500)
        try expect(opened.isEmpty, "a pointer that crossed a rail without resting opens nothing")

        machine.move(over: .rail(2))
        clock.advance(120)
        machine.escape()
        try expect(machine.open == nil, "escape takes the plate down at once")
        machine.move(over: .rail(2))
        clock.advance(1000)
        try expect(machine.open == nil, "and keeps it down while the pointer stays on that rail")
        machine.move(over: nil)
        machine.move(over: .rail(2))
        clock.advance(120)
        try expect(machine.open == 2, "until the pointer has been elsewhere")

        machine.move(over: .rail(3))
        clock.advance(120)
        try expect(machine.open == 3 && closed.last == 2, "another rail takes the plate over")

        machine.toggle(3)
        try expect(machine.open == nil, "a click on an open rail closes it")
        machine.toggle(3)
        try expect(machine.open == 3, "and on a closed one opens it at once")
        machine.suspend(true)
        machine.move(over: nil)
        clock.advance(1000)
        try expect(machine.open == 3, "a menu of the plate's own keeps it up while the pointer is on the menu")
        machine.suspend(false)
        machine.forget(3)
        try expect(machine.open == nil, "a rail that was destroyed takes its plate with it")
    }

    private static func checkGalleries(
        _ expect: (Bool, String) throws -> Void
    ) throws {
        func picture(_ name: String) -> FileReference {
            FileReference(path: "/tmp/\(name)", mime: "image/png", filename: name)
        }
        let rows: [TranscriptRow] = [
            row("m:a", .file(picture("a.png"), mine: false)),
            row("m:b", .file(picture("b.png"), mine: false)),
            row("m:t", .agentProse(text: "between", markup: "between")),
            row("m:c", .file(picture("c.png"), mine: false)),
            row("m:mine", .file(picture("mine.png"), mine: true)),
            row("m:doc", .file(FileReference(path: "/tmp/x.pdf", mime: "application/pdf", filename: "x.pdf"), mine: false)),
            row("m:d", .file(picture("d.png"), mine: false)),
        ]
        let gather = TranscriptRow.gallery(rows)
        let described = gather.map { row -> String in
            switch row.kind {
            case .pictures(let pictures): return "gallery:" + pictures.map(\.key).joined(separator: ",")
            case .file(_, let mine): return mine ? "mine" : "file"
            default: return "prose"
            }
        }
        try expect(
            described == ["gallery:m:a,m:b,m:c", "prose", "mine", "file", "gallery:m:d"],
            "a turn's pictures share one row at its first, with no Ironwit card to stand under; a person's own ends the turn and a document stays as it was: \(described)")
        try expect(
            gather[0].key == "m:a" && gather[0].holdsPicture("m:b") && gather[0].holdsPicture("m:c")
                && !gather[0].holdsPicture("m:d"),
            "a gallery is named after its first picture and knows which pixels it draws")
        try expect(
            TranscriptRow.gallery(gather) == gather,
            "chunking is idempotent")

        try expect(
            PictureGalleryView.filename(of: FileReference(path: "/a/b/shot.png")) == "shot.png"
                && PictureGalleryView.filename(of: FileReference()) == "file",
            "a picture is known by its filename, never its path")
        let eight = (1...8).map { picture("s\($0).png") }
        let named = eight.map { TranscriptRow.GalleryPicture(key: $0.filename ?? "k", reference: $0) }
        try expect(
            PictureGalleryView.spoken(named)
                == "8 pictures, s1.png, s2.png, s3.png, s4.png and 4 more",
            "a gallery says how many and names the first four: \(PictureGalleryView.spoken(named))")
        let context = TranscriptContext()
        let opening = OpenedPicture()
        context.openImage = { key, name in opening.value = (key, name) }
        let side = PictureGalleryLayout.side(
            metrics: TranscriptGaps.metrics, width: ImagePreview.deskWidth)
        func clip(_ name: String) -> TranscriptRow {
            TranscriptRow(
                key: "m:\(name)",
                kind: .file(FileReference(path: "/tmp/\(name)", mime: "video/mp4", filename: name), mine: false))
        }
        let clips = TranscriptRow.gallery([
            clip("a.mp4"), TranscriptRow(key: "m:t", kind: .reasoning("between")), clip("b.mp4"), clip("c.mp4"),
        ])
        guard clips.count == 2, case .videos(let strip) = clips[0].kind else {
            throw SelfTestFailure("a turn's videos gather into one strip: \(clips.map(\.key))")
        }
        try expect(
            strip.map(\.key) == ["m:a.mp4", "m:b.mp4", "m:c.mp4"] && clips[0].key == "m:a.mp4",
            "a strip of videos holds them in order under the first one's key")
        try expect(TranscriptRow.gallery(clips) == clips, "gathering videos twice changes nothing")
        if case .file = TranscriptRow.gallery([clip("a.mp4")])[0].kind {} else {
            throw SelfTestFailure("a lone video keeps its own tile")
        }
        let table = TranscriptRow.rows(
            for: ChatMessage(
                id: "m", role: .assistant, agentType: .claudeCode,
                parts: [
                    MessagePart(id: "1", kind: .file(picture("1.png"))),
                    MessagePart(id: "2", kind: .file(picture("2.png"))),
                ], createdAt: Date()), sealed: true)
        try expect(
            TranscriptRow.gallery(table).count == 1,
            "two pictures of one message are one gallery")
        guard Gtk.hasDisplay else { return }
        let gallery = TranscriptRow(key: named[0].key, kind: .pictures(named))
        let widget = gallery.makeWidget(context: context)
        var leastWidth: Int32 = 0
        var naturalWidth: Int32 = 0
        var leastHeight: Int32 = 0
        var naturalHeight: Int32 = 0
        var ignoredA: Int32 = 0
        var ignoredB: Int32 = 0
        var ignoredC: Int32 = 0
        var ignoredD: Int32 = 0
        gtk_widget_measure(
            widget, GTK_ORIENTATION_HORIZONTAL, -1, &leastWidth, &naturalWidth,
            &ignoredA, &ignoredB)
        gtk_widget_measure(
            widget, GTK_ORIENTATION_VERTICAL, -1, &leastHeight, &naturalHeight,
            &ignoredC, &ignoredD)
        let expected = PictureGalleryLayout.grid(
            count: 8, side: side, available: ImagePreview.deskWidth).snapped()
        try expect(
            Int(naturalHeight) == Int(expected.height.rounded()),
            "a gallery is one small tile tall, never the pixels it holds: \(naturalWidth) × \(naturalHeight)")
        try expect(
            Int(naturalWidth) <= Int(ImagePreview.deskWidth) + 4,
            "a gallery never asks for more row than it was given, bar the rounding of its tiles: \(naturalWidth)")
        let tiles = galleryFixed(of: widget).map(gtkWidgetChildren(of:)) ?? []
        try expect(
            tiles.count == expected.tiles.count && expected.tiles.count + expected.hidden == 8,
            "eight pictures rest as one strip of small squares, the rest counted: \(tiles.count)")
        try expect(
            tailscode_accessible_has_label(
                tiles[1],
                Localized.text("Open %1$@, picture %2$@ of %3$@", "s2.png", "2", "8")) != 0,
            "a screen reader hears which picture a tile opens")
        tailscode_emit_clicked(tiles[1])
        try expect(
            opening.value?.0 == "s2.png" && opening.value?.1 == "s2.png",
            "pressing a tile opens the gallery on that picture, not the first: \(opening.value?.0 ?? "-")")
        let snapped = PictureGalleryLayout.grid(
            count: 8, side: side, available: ImagePreview.deskWidth).snapped()
        let drawn = tiles.map { tile -> Int in
            var width: Int32 = 0
            var height: Int32 = 0
            gtk_widget_get_size_request(tile, &width, &height)
            return Int(width)
        }
        try expect(
            drawn == snapped.tiles.map { Int($0.width) },
            "the tiles are drawn at the snapped widths, so a gutter is never a pixel wider than the next: \(drawn)")
        gtk_widget_unparent(widget)
    }

    private static func checkDensityStyle(
        _ expect: (Bool, String) throws -> Void
    ) throws {
        let palette = MatrixTheme.palette
        let compact = MatrixTheme.css(for: palette, density: .compact)
        let comfortable = MatrixTheme.css(for: palette, density: .comfortable)
        try expect(compact != comfortable, "the two densities make two stylesheets")
        try expect(
            compact.contains("padding: 8px 18px") && comfortable.contains("padding: 18px 26px"),
            "the transcript's padding follows the density")
        let flat = Int(ChatMetrics.metrics(for: .compact, input: .pointer).activityRowHeight)
        try expect(
            compact.contains(".disclosure { padding: 0; min-height: \(flat)px; }"),
            "a flat activity line is the metrics' \(flat) px")
        try expect(
            compact.contains(".link-rail") && !compact.contains(".link-card"),
            "the rail is styled and the card is gone")
    }

    private static func pump(_ seconds: Double, until done: () -> Bool = { false }) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            while g_main_context_iteration(nil, 0) != 0 {}
            if done() { return true }
            usleep(4000)
        }
        return done()
    }

    /// Lets go of the one reference the test took with `g_object_ref_sink`, which finalizes a
    /// widget nothing else holds and so emits its destroy signal.
    private static func destroy(_ widget: UnsafeMutablePointer<GtkWidget>) {
        g_object_unref(UnsafeMutableRawPointer(widget))
    }

    private static func labelText(_ label: UnsafeMutablePointer<GtkWidget>) -> String {
        gtk_label_get_text(op(label)).map { String(cString: $0) } ?? ""
    }

    private static func stub(
        asked: AskedLog, titles: [String: String], latency: Duration = .milliseconds(10),
        cached: [String: LinkCardFace] = [:]
    ) -> LinkCardSource {
        LinkCardSource(
            cachedFace: { cached[$0] },
            metadata: { url in
                asked.note(url)
                try? await Task.sleep(for: latency)
                return titles[url].map { LinkPreviewMetadata(title: $0, faviconURL: nil) }
            },
            favicon: { _ in nil },
            debounce: .milliseconds(20))
    }

    private static func checkRailWidgets(
        _ expect: (Bool, String) throws -> Void
    ) throws {
        let baseline = LinkRailRegistry.shared.count
        let urls = (0..<8).map { "https://site\($0).example/page/\($0)" }
        let height = Int32(ChatMetrics.metrics(for: .compact, input: .pointer).railRowHeight)

        for count in [1, 2, 3, 8] {
            let addresses = Array(urls.prefix(count))
            let asked = AskedLog()
            let titles = Dictionary(uniqueKeysWithValues: addresses.map { ($0, "Title of \($0.suffix(1))") })
            let parts = LinkRailView.build(
                urls: addresses, key: "k\(count)", context: nil,
                source: stub(asked: asked, titles: titles))
            g_object_ref_sink(UnsafeMutableRawPointer(parts.widget))
            let line = parts.line
            var requested: Int32 = 0
            gtk_widget_get_size_request(parts.widget, nil, &requested)
            try expect(requested == height, "\(count): the line is \(height) px before anything is fetched")
            try expect(
                gtk_widget_compute_expand(parts.widget, GTK_ORIENTATION_VERTICAL) == 0
                    && gtk_widget_get_valign(parts.widget) == GTK_ALIGN_START,
                "\(count): the line never takes surplus height from the transcript")
            try expect(
                line.icons.count == min(3, count),
                "\(count): \(min(3, count)) favicon seat(s)")
            if count == 1 {
                try expect(
                    labelText(line.hosts) == "site0.example",
                    "1: before the page speaks the host is the line: \(labelText(line.hosts))")
                try expect(gtk_widget_get_visible(line.afterTitle) == 0, "1: no host after a stand-in title")
            } else {
                let hosts = addresses.prefix(3).compactMap { URL(string: $0)?.host }
                try expect(
                    labelText(line.hosts) == hosts.joined(separator: " · "),
                    "\(count): the stack's hosts are joined by a middle dot: \(labelText(line.hosts))")
            }
            if count > 3 {
                try expect(
                    labelText(line.more) == "+\(count - 3)" && gtk_widget_get_visible(line.more) != 0,
                    "\(count): the rest are a count: \(labelText(line.more))")
            } else {
                try expect(gtk_widget_get_visible(line.more) == 0, "\(count): no count when nothing lies beyond the stack")
            }
            try expect(
                gtk_label_get_ellipsize(op(line.hosts)) == PANGO_ELLIPSIZE_END
                    && gtk_label_get_single_line_mode(op(line.hosts)) != 0,
                "\(count): the hosts ellipsize at the end of one line")
            let role = tailscode_accessible_role(parts.widget)
            if count == 1 {
                try expect(
                    labelText(line.chevron) == "↗" && parts.model.reading.opensDirectly,
                    "1: a rail of one address is the link — a quiet ↗, not a disclosure")
                try expect(
                    role == Int32(GTK_ACCESSIBLE_ROLE_LINK.rawValue),
                    "1: and it announces itself as a link: \(role)")
                try expect(
                    LinkRailView.menuRows(model: parts.model, ref: WidgetRef(parts.widget)).map(\.title)
                        == [Localized.text("Copy address")],
                    "1: right-click offers Copy address and nothing else")
                try expect(
                    parts.model.reading.spokenAsLink.hasSuffix(", link"),
                    "1: a screen reader is told its title and that it is a link")
            } else {
                try expect(labelText(line.chevron) == "›", "\(count): collapsed reads ›")
                try expect(
                    role == Int32(GTK_ACCESSIBLE_ROLE_BUTTON.rawValue)
                        && !parts.model.reading.opensDirectly,
                    "\(count): a longer rail is a disclosure button: \(role)")
                try expect(
                    LinkRailView.menuRows(model: parts.model, ref: WidgetRef(parts.widget)).map(\.title)
                        == [LinkRailReading.copyAllTitle, LinkRailReading.openAllTitle],
                    "\(count): right-click offers copy all and open all")
            }
            try expect(
                pump(3, until: { asked.all.count == min(3, count) }),
                "\(count): only the stack is asked about at creation: \(asked.all.count)")
            if count == 1 {
                try expect(
                    pump(2, until: { labelText(line.hosts) == "Title of 0" }),
                    "1: the page's own title replaces the host in the same label")
                try expect(
                    labelText(line.afterTitle) == "site0.example"
                        && gtk_widget_get_visible(line.afterTitle) != 0,
                    "1: with its host after it")
            }
            gtk_widget_get_size_request(parts.widget, nil, &requested)
            try expect(requested == height, "\(count): a fetch landing does not change the line's height")
            if count > 3 {
                parts.model.setOpen(true)
                parts.model.fetch(opened: true)
                try expect(
                    pump(3, until: { asked.all.count == count }),
                    "\(count): opening the plate asks about the rest, once: \(asked.all.count)")
                parts.model.fetch(opened: true)
                _ = pump(0.2)
                try expect(
                    asked.all.count == count && Set(asked.all).count == count,
                    "\(count): opening again asks for nothing twice")
                try expect(labelText(line.chevron) == "⌄", "\(count): open reads ⌄")
                parts.model.setOpen(false)
            }
            try expect(
                parts.model.reading.spoken(expanded: false).contains("\(count)")
                    || count == 1,
                "\(count): the accessible label is Core's reading")
            destroy(parts.widget)
        }
        try expect(
            pump(0.5, until: { LinkRailRegistry.shared.count == baseline }),
            "destroying a rail drops it from the registry: \(LinkRailRegistry.shared.count) vs \(baseline)")

        let missing = AskedLog()
        let hostOnly = LinkRailView.build(
            urls: ["https://x.example/a/b"], key: "ho", context: nil,
            source: stub(asked: missing, titles: [:]))
        g_object_ref_sink(UnsafeMutableRawPointer(hostOnly.widget))
        try expect(pump(2, until: { missing.all.count == 1 }), "a failing page is still asked")
        _ = pump(0.15)
        try expect(
            labelText(hostOnly.line.hosts) == "x.example"
                && gtk_widget_get_visible(hostOnly.line.afterTitle) == 0,
            "a fetch that finds nothing keeps the host as the face, never a spinner")
        destroy(hostOnly.widget)

        let held = LinkCardFace.titled(title: "Already Held", host: "held.example")
        let known = AskedLog()
        let instant = LinkRailView.build(
            urls: ["https://held.example/x"], key: "held", context: nil,
            source: stub(asked: known, titles: [:], cached: ["https://held.example/x": held]))
        g_object_ref_sink(UnsafeMutableRawPointer(instant.widget))
        try expect(
            labelText(instant.line.hosts) == "Already Held",
            "a face the process already holds is painted at once")
        _ = pump(0.2)
        try expect(known.all.isEmpty, "and is not asked for again")
        destroy(instant.widget)

        let doomed = AskedLog()
        let slow = LinkRailView.build(
            urls: ["https://slow.example/a"], key: "slow", context: nil,
            source: stub(
                asked: doomed, titles: ["https://slow.example/a": "Late"], latency: .milliseconds(150)))
        g_object_ref_sink(UnsafeMutableRawPointer(slow.widget))
        try expect(pump(2, until: { doomed.all.count == 1 }), "the slow page's fetch is under way")
        destroy(slow.widget)
        _ = pump(0.5)
        try expect(true, "a rail torn down mid-fetch is never written into and nothing crashes")

        let flat = Int32(ChatMetrics.metrics(for: .compact, input: .pointer).seamRowHeight)
        let seam = TranscriptRow(
            key: "seam",
            kind: .compaction(
                Compaction(
                    trigger: .manual, tokensBefore: 311_600, tokensAfter: 16_400, duration: 114,
                    summary: "the summary")
            )
        ).makeWidget(context: TranscriptContext())
        g_object_ref_sink(UnsafeMutableRawPointer(seam))
        var seamHeight: Int32 = 0
        gtk_widget_get_size_request(seam, nil, &seamHeight)
        try expect(seamHeight == flat, "a seam is one \(flat)-px divider line: \(seamHeight)")
        var seamWords: [String] = []
        var seamChild = gtk_widget_get_first_child(seam)
        var seamControls = 0
        while let current = seamChild {
            if gtk_widget_has_css_class(current, "seam-line-press") != 0,
                let label = gtk_button_get_child(ptr(current))
            {
                seamControls += 1
                seamWords.append(labelText(label))
            }
            seamChild = gtk_widget_get_next_sibling(current)
        }
        try expect(
            seamControls == 1 && seamWords.first?.hasPrefix("Context compacted · ") == true
                && seamWords.first?.contains("›") == true,
            "it reads title · trade · time and a chevron, and opens the reader: \(seamWords)")
        try expect(
            !(seamWords.first ?? "").contains("%"),
            "and carries neither the bar's sentence nor its progress: \(seamWords)")
        destroy(seam)
        let bare = TranscriptRow(
            key: "seam2", kind: .compaction(Compaction(trigger: .auto, tokensAfter: 9_000))
        ).makeWidget(context: TranscriptContext())
        g_object_ref_sink(UnsafeMutableRawPointer(bare))
        var bareControls = 0
        var bareChild = gtk_widget_get_first_child(bare)
        while let current = bareChild {
            if gtk_widget_has_css_class(current, "seam-line-press") != 0 { bareControls += 1 }
            bareChild = gtk_widget_get_next_sibling(current)
        }
        try expect(bareControls == 0, "a seam with no summary is not pressable")
        destroy(bare)

        let code = TranscriptRow(
            key: "code", kind: .codeBlock(language: "swift", body: "let a = 1\nlet b = 2")
        ).makeWidget(context: TranscriptContext())
        g_object_ref_sink(UnsafeMutableRawPointer(code))
        let column = gtk_overlay_get_child(op(code))
        try expect(
            gtk_widget_has_css_class(code, "code-wrap") != 0
                && column.map { gtk_widget_has_css_class($0, "code-block") != 0 } == true,
            "a code block is its lines inside a wrapper that carries the plate")
        let firstOfColumn = column.flatMap { gtk_widget_get_first_child($0) }
        try expect(
            firstOfColumn.map { gtk_widget_has_css_class($0, "code-header") == 0 } == true
                && firstOfColumn.map { child in
                    var seen = false
                    var below = gtk_widget_get_first_child(child)
                    while let current = below {
                        if gtk_widget_has_css_class(current, "code-copy") != 0 { seen = true }
                        below = gtk_widget_get_next_sibling(current)
                    }
                    return !seen
                } == true,
            "and there is no header row, no label and no copy, above them")
        var plateFound = false
        var overlayChild = gtk_widget_get_first_child(code)
        while let current = overlayChild {
            if gtk_widget_has_css_class(current, "code-plate") != 0 { plateFound = true }
            overlayChild = gtk_widget_get_next_sibling(current)
        }
        try expect(plateFound, "the language and the copy are a plate over the corner")
        destroy(code)

        let model = LinkRailRegistry.shared.make(
            key: "plate", urls: Array(urls.prefix(3)), source: stub(asked: AskedLog(), titles: [:]),
            toast: nil)
        let metrics = ChatMetrics.metrics(for: .compact, input: .pointer)
        let plate = LinkRailPlateView.build(
            model: model, metrics: metrics, menuAnchor: { nil }, menuOpen: { _ in })
        g_object_ref_sink(UnsafeMutableRawPointer(plate.content))
        try expect(
            plate.rows.count == 3 && plate.height == 108,
            "a plate of three is three 36-px rows: \(plate.rows.count) \(plate.height)")
        var rowHeight: Int32 = 0
        gtk_widget_get_size_request(plate.rows[0], nil, &rowHeight)
        try expect(rowHeight == 36, "each row is 36 px: \(rowHeight)")
        let big = LinkRailRegistry.shared.make(
            key: "big", urls: urls, source: stub(asked: AskedLog(), titles: [:]), toast: nil)
        let bigPlate = LinkRailPlateView.build(
            model: big, metrics: metrics, menuAnchor: { nil }, menuOpen: { _ in })
        g_object_ref_sink(UnsafeMutableRawPointer(bigPlate.content))
        try expect(
            bigPlate.rows.count == 8 && bigPlate.height == 288
                && gtk_scrolled_window_get_max_content_height(op(bigPlate.content)) == 288,
            "eight rows fill the plate and more would scroll: \(bigPlate.height)")
        destroy(plate.content)
        destroy(bigPlate.content)
        LinkRailRegistry.shared.remove(model.id)
        LinkRailRegistry.shared.remove(big.id)
    }
}

extension TranscriptRow.Kind {
    /// One kind from every class the gap table names, for the proof that the table is reachable.
    fileprivate static var sampleKindsForClasses: [TranscriptRow.Kind] {
        [
            .userText("a", messageID: "m"), .agentProse(text: "a", markup: "a"),
            .codeBlock(language: nil, body: "a"), .reasoning("a"),
            .linkRail(urls: ["https://a.example"]), .pictures([]), .turnBreak,
            .compaction(Compaction(trigger: .manual)),
        ]
    }
}

/// The fixed a gallery builds its tiles into: the row's own child, under the width watch laid
/// over it.
private func galleryFixed(of widget: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
    guard let clip = gtk_widget_get_first_child(widget),
        let viewport = gtk_scrolled_window_get_child(op(clip))
    else { return nil }
    return gtk_viewport_get_child(op(viewport))
}

private func gtkWidgetChildren(of parent: UnsafeMutablePointer<GtkWidget>)
    -> [UnsafeMutablePointer<GtkWidget>]
{
    var found: [UnsafeMutablePointer<GtkWidget>] = []
    var child = gtk_widget_get_first_child(parent)
    while let one = child {
        found.append(one)
        child = gtk_widget_get_next_sibling(one)
    }
    return found
}

private final class LandedKeys: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [String] = []

    func add(_ key: String) {
        lock.lock()
        seen.append(key)
        lock.unlock()
    }

    var keys: [String] {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }
}
