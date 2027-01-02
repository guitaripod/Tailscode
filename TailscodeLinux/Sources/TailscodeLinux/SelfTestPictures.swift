import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// Runs both and says what held, answering how many of the two did not.
    static func reportPicturesAndIcons() -> Int {
        do {
            report("picture sharpness: \(try checkPictureSharpness()) claims hold, every pixel painted is a pixel shown")
            report("picture feed: \(try checkPictureFeed()) claims hold, the last version in the chat and the rest behind one line")
            report("picture story: \(try checkPictureStory()) claims hold, words that arrive move no picture")
            report("avatars: \(try checkAvatars()) claims hold, the most exact choice wins")
            return 0
        } catch {
            report("\(error)")
            return 1
        }
    }

    /// A picture painted for a fine screen reaches it pixel for pixel: a face, a badge or a chart
    /// smeared through one pixel a point reads as low resolution on a screen at twice the size.
    static func checkPictureSharpness() throws -> Int {
        guard Gtk.hasDisplay else { return 0 }
        let scales: [Int32] = [1, 2, 3]
        for scale in scales {
            let loss = tailscode_picture_loss(scale)
            guard (0..<0.01).contains(loss) else {
                throw SelfTestFailure("picture sharpness: a screen at \(scale)x lost \(loss) of a picture")
            }
        }
        return scales.count
    }

    /// A turn that drew the same two pictures twenty-one times and looked at two more, end to end:
    /// the chat draws the last of each and one line for the rest, every version of a rewritten file
    /// keeps its own pixels, the feed builds only the tiles near what is seen, its filters and keys
    /// answer, the viewer opens over it with the versions of one picture in reach, and Escape closes
    /// one sheet at a time.
    static func checkPictureFeed() throws -> Int {
        guard Gtk.hasDisplay else { return 0 }
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("picture feed: \(label)") }
            checks += 1
        }
        func pump(_ seconds: Double, until done: () -> Bool = { false }) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                if done() { return }
                usleep(4000)
            }
        }
        let drawn = (1...12).map { "home@\($0).png" } + (13...21).map { "icon@\($0).png" }
        let names = drawn + ["ref-a.png", "ref-b.png"]
        for isOpen in [false, true] {
            let demo = PictureWorkDemo.conversation(names: names, in: "/tmp", isOpen: isOpen)
            let state = ConversationState(
                messages: demo.messages, status: isOpen ? .running : .idle, hasLoadedTranscript: true)
            let rows = TranscriptRowBuilder().rows(state: state)
            let pictures = rows.flatMap { row -> [String] in
                switch row.kind {
                case .pictures(let many): return many.compactMap(\.reference.url)
                case .file(let file, _): return [file.url ?? ""]
                default: return []
                }
            }
            try expect(
                pictures.count == (isOpen ? 0 : 2),
                "the last of each picture is drawn once the turn is done, and none while it works, open=\(isOpen): \(pictures)")
            let lines = rows.compactMap { row -> PictureFeedLine? in
                if case .pictureFeed(let line) = row.kind { return line }
                return nil
            }
            try expect(lines.count == 1 && lines[0].count == 23 && lines[0].isOpen == isOpen, "one line opens all twenty-three")
        }

        let first = ServerFile.reference(path: "/work/home.png", mime: "image/png", revision: "a")
        let second = ServerFile.reference(path: "/work/home.png", mime: "image/png", revision: "b")
        try expect(ImageCache.identity(for: first) != ImageCache.identity(for: second), "two versions of one file are kept apart")

        let window = gtk_window_new()!
        defer { gtk_window_destroy(ptr(window)) }
        gtk_window_set_default_size(ptr(window), 1280, 860)
        let overlay = gtk_overlay_new()!
        let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_overlay_set_child(op(overlay), content)
        gtk_window_set_child(ptr(window), overlay)
        let studio = StudioSheet(overlay: overlay, content: content, window: window, titlebar: { 46 })
        defer { studio.retire() }
        gtk_window_present(ptr(window))
        pump(1.5) { gtk_widget_get_width(overlay) == 1280 }

        let demo = PictureWorkDemo.conversation(names: names, in: "/tmp", isOpen: false)
        guard let feed = TurnPictures.feed(turn: PictureWorkDemo.prompt, in: demo.messages, turnOpen: false) else {
            throw SelfTestFailure("picture feed: the turn has no feed")
        }
        tell(feed)
        PictureFeedSheet.present(feed: feed, fetch: { _, _ in }, quietly: { _, _ in }, notice: { _ in })
        guard let sheet = PictureFeedSheet.current else { throw SelfTestFailure("picture feed: no sheet") }
        let stack = studio.stack
        pump(2) { stack.feedLayer.state == .open && !sheet.summary.contains("built=0") }
        try expect(
            sheet.summary.contains("story=true") && sheet.summary.contains("named=2") && sheet.summary.contains("tiles=0"),
            "the feed opens on its story and builds no square for it: \(sheet.summary)")
        _ = stack.handleKey(keyval: UInt32(UnicodeScalar("1").value), state: 0)
        pump(2) { !sheet.summary.contains("tiles=0") }
        try expect(sheet.summary.contains("pictures=23") && sheet.summary.contains("story=false"), "1 is every picture: \(sheet.summary)")
        _ = stack.handleKey(keyval: UInt32(UnicodeScalar("s").value), state: 0)
        try expect(sheet.summary.contains("story=true"), "s is the story again: \(sheet.summary)")
        try expect(stack.handleKey(keyval: UInt32(UnicodeScalar("3").value), state: 0) == true, "3 is a key of the feed")
        pump(0.3)
        try expect(sheet.summary.contains("sections=1") && sheet.summary.contains("tiles=2"), "3 shows what was only looked at: \(sheet.summary)")
        _ = stack.handleKey(keyval: UInt32(UnicodeScalar("1").value), state: 0)
        pump(0.3)

        sheet.driverPress(0)
        pump(2) { MediaViewer.current?.sheetLayer.state == .open }
        guard let viewer = MediaViewer.current else { throw SelfTestFailure("picture feed: a tile opened no viewer") }
        try expect(viewer.sheetLayer.depth == 1 && viewer.summary.contains("/23 "), "the viewer stands on the feed over all of it: \(viewer.summary)")
        viewer.perform(.actualSize)
        viewer.perform(.versions)
        try expect(viewer.summary.contains("page=7/9 zoom=scaled(1.0)") && viewer.summary.contains("versions=true"), "the versions of one picture, at the zoom it was read at: \(viewer.summary)")
        viewer.perform(.next)
        try expect(viewer.summary.contains("page=8/9 zoom=scaled(1.0)"), "paging the versions keeps the zoom: \(viewer.summary)")
        viewer.perform(.versions)
        try expect(viewer.summary.contains("page=22/23"), "leaving them stays on the picture: \(viewer.summary)")
        _ = stack.handleKey(keyval: Keymap.escape, state: 0)
        pump(2) { MediaViewer.current == nil }
        try expect(MediaViewer.current == nil && PictureFeedSheet.current != nil, "Escape closes the viewer and leaves the feed")
        _ = stack.handleKey(keyval: Keymap.escape, state: 0)
        pump(2) { PictureFeedSheet.current == nil }
        try expect(PictureFeedSheet.current == nil && stack.depth == 0, "and once more closes the feed")
        return checks
    }

    /// Puts a story in for the turn, so no model is asked while a check looks at it.
    private static func tell(_ feed: PictureFeed) {
        PictureDirector.shared.place(
            title: "A home page and its icon", now: "Both stand.",
            scenes: [
                (says: "Drew the page", saw: "It was too tight.", to: 9, lead: 9, before: 0),
                (says: "Put it right", saw: "It has room now.", to: feed.count, lead: feed.count, before: 0),
            ], writer: "A model", on: "nowhere", for: feed)
    }

    /// The story's page on its own: whole before a model has said a word, breathing while one writes and still
    /// where nothing may move, no picture displaced by the words that come, a folded scene opened and folded,
    /// and only what is near the screen built.
    static func checkPictureStory() throws -> Int {
        guard Gtk.hasDisplay else { return 0 }
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("picture story: \(label)") }
            checks += 1
        }
        func pump(_ seconds: Double, until done: () -> Bool = { false }) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                if done() { return }
                usleep(4000)
            }
        }
        let names = (1...200).map { "home@\($0).png" }
        let demo = PictureWorkDemo.conversation(names: names, in: "/tmp", isOpen: false)
        guard let feed = TurnPictures.feed(turn: PictureWorkDemo.prompt, in: demo.messages, turnOpen: false) else {
            throw SelfTestFailure("picture story: the turn has no feed")
        }
        tailscode_set_animations_enabled(1)
        defer { tailscode_set_animations_enabled(1) }
        let window = gtk_window_new()!
        defer { gtk_window_destroy(ptr(window)) }
        gtk_window_set_default_size(ptr(window), 1280, 860)
        let page = PictureStoryPage(tiles: PictureTiles())
        gtk_window_set_child(ptr(window), page.widget)
        gtk_window_present(ptr(window))
        pump(1.5) { gtk_widget_get_width(page.widget) == 1280 }
        page.open(feed)
        page.measured(1280)
        var waiting = PictureStory.outline(of: feed)
        waiting.reading = 0...(feed.count - 1)
        page.show(waiting)
        pump(0.3)
        let before = page.stands
        try expect(
            before.count == waiting.scenes.count && page.summary.contains("breathing=true"),
            "the page is whole while its words are written, and says so: \(page.summary)")
        let built = page.summary.firstMatch(of: /built=(\d+)/).flatMap { Int($0.1) } ?? 0
        try expect((1..<120).contains(built) && page.near.map { $0.lowerBound > 0 } == true, "only what is near is built and asked for: \(page.summary)")

        let told = PictureStory.outline(of: feed)
        page.show(told)
        pump(0.5)
        let moved = Set(before.map { Int(((page.stands[$0.key] ?? .infinity) - $0.value).rounded()) })
        try expect(moved.count == 1, "the scenes keep their places among themselves: \(moved)")
        try expect(page.summary.contains("breathing=false"), "and nothing moves once the words are there: \(page.summary)")

        let folded = page.page.height
        page.driverToggle()
        pump(0.4)
        try expect(page.page.height > folded, "a folded scene opens in its place")
        page.driverToggle()
        pump(0.4)
        try expect(page.page.height == folded, "and folds again")

        tailscode_set_animations_enabled(0)
        page.show(waiting)
        pump(0.2)
        try expect(
            page.summary.contains("writing=true") && page.summary.contains("breathing=false"),
            "where nothing may move the words wait still: \(page.summary)")
        return checks
    }

    /// The Icons page and its picker: a press wears an icon everywhere a mark is drawn, a decoration
    /// is chosen on its own, None is not Automatic, and Reset leaves nothing behind.
    static func checkAvatars() throws -> Int {
        guard Gtk.hasDisplay else { return 0 }
        adw_init()
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("avatars: \(label)") }
            checks += 1
        }
        MarkLookStore.pose(.automatic)
        defer { MarkLookStore.pose(nil) }
        let subject = MarkSubject.model(id: "claude-opus-5-6", name: "Opus 5.6", maker: .claude)
        AvatarPicker.present(subject, over: nil)
        guard let picker = AvatarPicker.current else { throw SelfTestFailure("avatars: no picker") }
        try expect(picker.summary.contains("cells=\(BrandMark.allCases.count + 1)"), "every character and Automatic: \(picker.summary)")
        picker.pick(.gemini)
        let worn = MarkLook.maker(id: "anthropic/claude-opus-5-6")
        try expect(worn?.mark == .gemini && worn?.badge == nil, "the model wears it by whichever door it is reached")
        try expect(MarkLook.maker(id: "claude-sonnet-5-6")?.mark == .claude, "and its maker's other models do not")
        picker.turn(to: .decoration)
        try expect(picker.summary.contains("cells=\(BrandMark.allCases.count + 2)"), "a decoration can be None")
        picker.pick(.ollama)
        try expect(subject.look()?.mark == .gemini && subject.look()?.badge == .ollama, "a decoration leaves the avatar alone")
        picker.pickNone()
        try expect(subject.look()?.badge == nil && MarkLooks.current.choice(for: subject).badge == .none, "None is chosen, not left to the rule")
        picker.pick(nil)
        picker.turn(to: .icon)
        picker.pick(nil)
        try expect(MarkLooks.current.isAutomatic, "Automatic on both halves leaves nothing chosen")
        MarkLookStore.update { $0.set(MarkChoice(mark: .qwen), for: .house(.claude)) }
        try expect(MarkLook.maker(id: "claude-sonnet-5-6")?.mark == .qwen, "a maker's avatar is worn by every model it makes")
        try expect(BrandMark.maker(id: "claude-sonnet-5-6") == .claude, "and who made the model never changes")
        picker.close()
        return checks + (try checkAvatarPacks())
    }

    /// A pack's window: it draws every avatar it holds, one press dresses every model in it and the next undresses
    /// them, a choice of the person's own stands through both, and an avatar's page burns at each level and gives
    /// the avatar to what is pressed.
    private static func checkAvatarPacks() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("avatar packs: \(label)") }
            checks += 1
        }
        let models = [
            ModelInfo(id: "claude-opus-5-6", name: "Opus 5.6", providerID: "anthropic"),
            ModelInfo(id: "claude-haiku-5-5", name: "Haiku 5.5", providerID: "anthropic"),
            ModelInfo(id: "gpt-5.5", name: "GPT-5.5", providerID: "openai"),
        ]
        let catalog = MarkCatalog(models: models, agents: AgentType.allCases)
        func wears(_ id: String) -> BrandMark? { MarkLook.maker(id: id)?.mark }
        for pack in AvatarPack.allCases {
            MarkLookStore.pose(.automatic)
            MarkLookStore.update { $0.set(MarkChoice(mark: .gemini), for: .model(id: "claude-haiku-5-5", name: "Haiku 5.5", maker: .claude)) }
            AvatarPackWindow.present(pack, catalog: catalog, over: nil)
            guard let window = AvatarPackWindow.current else { throw SelfTestFailure("avatar packs: no window for \(pack)") }
            defer { window.close() }
            try expect(window.summary.contains("cells=\(pack.avatars.count)"), "every avatar is on its shelf: \(window.summary)")
            window.wearSet()
            try expect(pack.isWorn(), "the button wears the set")
            try expect(wears("claude-opus-5-6")?.pack == pack && wears("gpt-5.5")?.pack == pack, "and every model is dressed in it")
            try expect(wears("claude-opus-5-6") != wears("gpt-5.5"), "two makers' models are told apart in it")
            try expect(wears("claude-haiku-5-5") == .gemini, "a choice of the person's own stands")
            window.wearSet()
            try expect(!pack.isWorn() && wears("claude-opus-5-6") == .claude, "the next press takes it off")

            guard let avatar = pack.avatars.last else { continue }
            window.open(avatar)
            for tier in PowerTier.lit {
                window.climb(to: tier)
                try expect(window.board?.summary.contains("tier=\(tier.rawValue)") == true, "the avatar burns at \(tier)")
            }
            try expect(window.board?.summary.contains("worn=0") == true, "nothing wears it yet: \(window.board?.summary ?? "-")")
            window.give(toTitled: "GPT-5.5")
            try expect(wears("gpt-5.5") == avatar, "a press gives it to a model")
            try expect(wears("claude-opus-5-6") == .claude, "and to no other")
            window.give(toTitled: "GPT-5.5")
            try expect(wears("gpt-5.5") == .openAI, "and another takes it back")
        }
        return checks
    }
}
