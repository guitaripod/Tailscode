import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// A turn that drew the same two pictures twenty-one times and looked at two more, end to end: the
    /// chat draws the last of each and one line for the rest, every version of a rewritten file keeps its
    /// own pixels, the feed builds only the squares near what is seen, its filters and keys answer, the
    /// viewer opens over it with the versions of one picture in reach, Escape closes one sheet at a time,
    /// and a picture whose file is gone keeps the place it was seen in.
    static func checkPictureFeed() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: @autoclosure () -> String) throws {
            guard condition else { throw SelfTestFailure("picture feed: \(label())") }
            checks += 1
        }
        let drawn = (1...12).map { "home@\($0).png" } + (13...21).map { "icon@\($0).png" }
        let names = drawn + ["ref-a.png", "ref-b.png"]
        let art = FileManager.default.temporaryDirectory.appendingPathComponent("tailscode-feed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: art, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: art) }
        for (index, name) in names.enumerated() {
            let staged = ProcessInfo.processInfo.environment["TAILSCODE_VIEWER_ART"].flatMap {
                FileManager.default.contents(atPath: "\($0)/\(name)")
            }
            let data = staged ?? StudioDemo.png(StudioDemo.bokeh(seed: index, width: 900, height: 1400))
            try data?.write(to: art.appendingPathComponent(name))
        }

        for isOpen in [false, true] {
            let demo = PictureWorkDemo.conversation(names: names, in: art.path, isOpen: isOpen)
            let rows = TranscriptRowBuilder().rows(for: demo.messages, turnOpen: isOpen)
            let pictures = rows.flatMap { row -> [String] in
                switch row.kind {
                case .pictures(let many): return many.compactMap(\.reference.url)
                case .file(let file, _, _): return [file.url ?? ""]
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
            try expect(
                lines.count == 1 && lines[0].count == 23 && lines[0].isOpen == isOpen, "one line opens all twenty-three")
        }

        let first = ServerFile.reference(path: "/work/home.png", mime: "image/png", revision: "a")
        let second = ServerFile.reference(path: "/work/home.png", mime: "image/png", revision: "b")
        try expect(PictureFiling.name(of: first) != PictureFiling.name(of: second), "two versions of one file are kept apart")

        let missing = "/work/gone-\(UUID().uuidString).png"
        let seen = ServerFile.reference(path: missing, mime: "image/png", revision: "seen")
        let never = ServerFile.reference(path: missing, mime: "image/png", revision: "never")
        MediaMisses.hold(seen)
        MediaMisses.note(seen)
        MediaMisses.note(never)
        try expect(
            !MediaMisses.contains(seen.url ?? "") && MediaMisses.contains(never.url ?? ""),
            "a picture that was seen stays when its file goes, and one that never was does not")

        #if DEBUG
            checks += try await checkFeedSheet(names: names, art: art.path)
        #endif
        return checks
    }

    #if DEBUG
        private static func wait(_ seconds: Double, until done: () -> Bool) async {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end, !done() { try? await Task.sleep(for: .milliseconds(20)) }
        }

        /// The feed opens on its story in the agent's own words, takes a model's when they arrive, draws a
        /// pair where two pictures are of one thing, and opens and folds a scene in place.
        private static func checkStory(
            _ sheet: PictureFeedSheet, feed: PictureFeed, window: NSWindow,
            expect: (Bool, @autoclosure () -> String) throws -> Void
        ) async throws {
            let page = sheet.story
            try expect(sheet.isStory && page.story?.byline == nil, "it opens on the story, in the agent's own words")
            try expect(page.tiles.contains(where: \.isLarge), "and a scene leads with a picture")
            await wait(6, until: { page.tiles.allSatisfy { PictureSmall.shared.picture($0.picture.file, leads: $0.isLarge) != nil } })
            PictureDirector.shared.place(
                title: "Drawing the empty Home", now: "Both pictures sit right at every size.",
                scenes: PictureWorkDemo.scenes(of: feed.count), writer: "A model", on: "this Mac", for: feed)
            await wait(3, until: { page.story?.byline != nil })
            try expect(page.story?.scenes.count == 3, "a model's scenes take their place")
            await wait(3, until: { page.layoutPage.items.contains { if case .before = $0.kind { true } else { false } } })
            try expect(
                page.layoutPage.items.contains { if case .before = $0.kind { true } else { false } },
                "what was put right stands beside what it came from")
            await wait(6, until: { page.tiles.allSatisfy { PictureSmall.shared.picture($0.picture.file, leads: $0.isLarge) != nil } })
            window.contentView?.layoutSubtreeIfNeeded()
            picture(MacShot.png(of: sheet.presenter.sheet, scale: 2, over: .black), named: "feed-story")
            if let scene = page.folded.first {
                let before = page.layoutPage.height
                page.toggle(scene)
                try expect(page.layoutPage.height > before && !page.folded.contains(scene), "a folded scene opens in place")
                page.toggle(scene)
                try expect(page.layoutPage.height == before, "and folds again")
            }
        }

        private static func checkFeedSheet(names: [String], art: String) async throws -> Int {
            var checks = 0
            func expect(_ condition: Bool, _ label: @autoclosure () -> String) throws {
                guard condition else { throw SelfTestFailure("picture feed: \(label())") }
                checks += 1
            }
            let demo = PictureWorkDemo.conversation(names: names, in: art, isOpen: false)
            ImageDisk.stage(demo.staged)
            guard let feed = TurnPictures.feed(turn: PictureWorkDemo.prompt, in: demo.messages, turnOpen: false) else {
                throw SelfTestFailure("picture feed: the turn has no feed")
            }
            let stack = SheetStack()
            let viewer = MediaViewer(stack: stack)
            let sheet = PictureFeedSheet(stack: stack, viewer: { viewer })
            viewer.presenter.reducedMotion = { false }
            sheet.presenter.reducedMotion = { false }
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1280, height: 860),
                styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 860))
            defer {
                viewer.presenter.teardown()
                sheet.presenter.teardown()
                window.close()
            }
            func fetch(_ reference: FileReference, _ key: String) {
                guard let data = ImageDisk.load(reference), let entry = ImageStore.decode(data) else { return }
                ImageStore.shared.store(entry, forKey: key)
            }
            sheet.present(
                feed, owner: nil, host: window, fetch: fetch, ask: { PictureSmall.shared.ask($0, from: nil, leads: $1) },
                toast: nil)
            sheet.presenter.motionFinished()
            window.contentView?.layoutSubtreeIfNeeded()
            try expect(sheet.feed?.count == 23, "the feed holds every picture")
            try await checkStory(sheet, feed: feed, window: window, expect: expect)
            sheet.press(keyCode: 18, character: "1")
            window.contentView?.layoutSubtreeIfNeeded()
            try expect(!sheet.view.tiles.isEmpty, "the squares in sight are built")
            func small(_ tile: PictureFeedTile) -> Bool { PictureSmall.shared.picture(tile.picture.file) != nil }
            for tile in sheet.view.tiles.values { PictureSmall.shared.ask(tile.picture.file, from: nil) }
            await wait(6) { sheet.view.tiles.values.allSatisfy(small) }
            try expect(sheet.view.tiles.values.allSatisfy(small), "and each gets a small copy of its own version")
            picture(MacShot.png(of: sheet.presenter.sheet, scale: 2, over: .black), named: "feed")

            sheet.press(keyCode: 20, character: "3")
            try expect(
                sheet.view.sectionCount == 1 && sheet.view.tiles.count == 2,
                "3 shows what was only looked at: \(sheet.view.sectionCount) \(sheet.view.tiles.count)")
            sheet.press(keyCode: 18, character: "1")

            let grown = PictureWorkDemo.conversation(names: Array(names.dropFirst()), in: art, isOpen: false)
            if let next = TurnPictures.feed(turn: PictureWorkDemo.prompt, in: grown.messages, turnOpen: false) {
                sheet.update(next)
                try expect(sheet.view.pictures.count == 22, "a turn that works on changes the feed that is open")
                sheet.update(feed)
            }

            guard let newest = sheet.view.pictures.first else { throw SelfTestFailure("picture feed: no picture") }
            sheet.view.onPress?(newest)
            viewer.presenter.motionFinished()
            window.contentView?.layoutSubtreeIfNeeded()
            guard let gallery = viewer.surface as? PictureGalleryView else {
                throw SelfTestFailure("picture feed: a square opened no viewer")
            }
            func page() -> String { "\(gallery.pager.index + 1)/\(gallery.pager.count)" }
            try expect(
                viewer.sheet.depth == 1 && gallery.pager.count == 23 && gallery.currentItem.key == PictureAlbum.key(of: newest),
                "the viewer stands on the feed over all of it: \(page())")
            await wait(3) { PictureSmall.shared.picture(gallery.currentItem.reference) != nil }
            for item in gallery.items { PictureSmall.shared.ask(item.reference, from: nil) }
            await wait(6) { gallery.items.allSatisfy { PictureSmall.shared.picture($0.reference) != nil } }
            picture(MacShot.png(of: viewer.sheet, scale: 2, over: .black), named: "feed-viewer")

            viewer.press(.actual)
            let scale = gallery.magnification
            let key = gallery.currentItem.key
            let before = page()
            viewer.press(.versions)
            try expect(gallery.showsVersions && gallery.currentItem.key == key, "v turns to the versions of the one picture")
            let place = gallery.pager.index
            let count = gallery.pager.count
            try expect(count == 9 || count == 12, "all of them and no other picture: \(page())")
            try expect(gallery.zoom.mode == .actual && gallery.magnification == scale, "at the zoom it was read at")
            try expect(
                gallery.detailWords.components(separatedBy: gallery.pager.counter ?? "?").count == 2,
                "and the place is said once: \(gallery.detailWords)")
            picture(MacShot.png(of: viewer.sheet, scale: 2, over: .black), named: "feed-versions")
            viewer.press(place + 1 < count ? .next : .previous)
            try expect(gallery.zoom.mode == .actual && gallery.magnification == scale, "paging the versions keeps the zoom")
            let other = gallery.currentItem.key
            viewer.press(.versions)
            try expect(
                !gallery.showsVersions && gallery.currentItem.key == other && gallery.pager.count == 23 && page() != before,
                "leaving them stays on the picture: \(page())")
            viewer.press(.close)
            viewer.presenter.motionFinished()
            try expect(viewer.surface == nil && sheet.isUp, "Escape closes the viewer and leaves the feed")
            sheet.press(keyCode: 53, character: "\u{1b}")
            sheet.presenter.motionFinished()
            try expect(sheet.feed == nil && stack.presenters.isEmpty, "and once more closes the feed")
            return checks
        }
    #endif

    /// The Icons page and its picker: a press wears an icon everywhere a mark is drawn, a decoration is
    /// chosen on its own, None is not Automatic, and Reset leaves nothing behind.
    static func checkAvatars() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: @autoclosure () -> String) throws {
            guard condition else { throw SelfTestFailure("avatars: \(label())") }
            checks += 1
        }
        MarkLookStore.pose(.automatic)
        defer { MarkLookStore.pose(nil) }
        let subject = MarkSubject.model(id: "claude-opus-5-6", name: "Opus 5.6", maker: .claude)
        let picker = AvatarPickerSheet(subject)
        defer { picker.close() }
        picker.sheet.contentView?.layoutSubtreeIfNeeded()
        try expect(
            picker.shelves.cells.count == BrandMark.allCases.count + 1,
            "every character and Automatic: \(picker.shelves.cells.count)")
        picker.wear(.mark(.gemini))
        let worn = MarkLook.maker(id: "anthropic/claude-opus-5-6")
        try expect(worn?.mark == .gemini && worn?.badge == nil, "the model wears it by whichever door it is reached")
        try expect(MarkLook.maker(id: "claude-sonnet-5-6")?.mark == .claude, "and its maker's other models do not")
        picker.turn(to: .decoration)
        try expect(picker.shelves.cells.count == BrandMark.allCases.count + 2, "a decoration can be None")
        picker.wear(.mark(.ollama))
        try expect(subject.look()?.mark == .gemini && subject.look()?.badge == .ollama, "a decoration leaves the avatar alone")
        try expect(
            picker.shelves.cells.filter(\.isLit).map(\.face.pick) == [.mark(.ollama)], "and its cell alone is lit")
        if let content = picker.sheet.contentView {
            content.layoutSubtreeIfNeeded()
            picture(MacShot.png(of: content, scale: 2, over: MacTheme.Color.windowGround), named: "avatar-picker")
        }
        picker.wear(.none)
        try expect(
            subject.look()?.badge == nil && MarkLooks.current.choice(for: subject).badge == .none,
            "None is chosen, not left to the rule")
        picker.find("zzzz")
        try expect(picker.shelves.cells.isEmpty, "a search for nothing finds nothing")
        picker.find("")
        picker.wear(.automatic)
        picker.turn(to: .icon)
        picker.wear(.automatic)
        try expect(MarkLooks.current.isAutomatic, "Automatic on both halves leaves nothing chosen")
        MarkLookStore.update { $0.set(MarkChoice(mark: .qwen), for: .house(.claude)) }
        try expect(MarkLook.maker(id: "claude-sonnet-5-6")?.mark == .qwen, "a maker's avatar is worn by every model it makes")
        try expect(BrandMark.maker(id: "claude-sonnet-5-6") == .claude, "and who made the model never changes")

        MarkLookStore.update { $0.set(MarkChoice(badge: .mark(.ollama)), for: .house(.claude)) }
        try expect(PreferencesWindow.page(named: "icons") != nil, "Settings has the page")
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        AvatarsPane.fill(column) { column.addArrangedSubview(NSView()) }
        let models = [
            ModelInfo(id: "claude-opus-5-6", name: "Opus 5.6", providerID: "anthropic"),
            ModelInfo(id: "gpt-5.5", name: "GPT-5.5", providerID: "openai"),
        ]
        AvatarsPane.open?.show(MarkCatalog(models: models, agents: AgentType.allCases))
        let listed = AvatarsPane.open?.rowCount ?? 0
        try expect(listed >= 2 + AgentType.allCases.count - 1, "it lists the makers and the agents: \(listed)")
        try expect(AvatarsPane.open?.givenCount == 1, "what a person dressed themselves stands at its head")
        MarkLookStore.update { $0.set(MarkChoice(mark: .fernOwl), for: .model(id: "gpt-5.5", name: "GPT-5.5", maker: .openAI)) }
        AvatarsPane.open?.show(MarkCatalog(models: models, agents: AgentType.allCases))
        try expect(AvatarsPane.open?.givenCount == 2 && AvatarsPane.open?.rowCount == listed, "a model joins it, and the list under it is as it was")
        MarkLookStore.update { $0.set(MarkChoice(), for: .model(id: "gpt-5.5", name: "GPT-5.5", maker: .openAI)) }
        AvatarsPane.open?.find("opus")
        try expect(AvatarsPane.open?.rowCount == 1, "and a search opens the models it names: \(AvatarsPane.open?.rowCount ?? -1)")
        AvatarsPane.open?.find("")
        let page = MacDialogs.scrollColumn(holding: SettingsColumnsView(
            sections: SettingsColumnsView.sections(of: column, folding: nil)))
        withExtendedLifetime(column) {
            let host = NSView(frame: NSRect(x: 0, y: 0, width: 740, height: 900))
            page.translatesAutoresizingMaskIntoConstraints = true
            page.frame = host.bounds
            page.autoresizingMask = [.width, .height]
            host.addSubview(page)
            host.layoutSubtreeIfNeeded()
            picture(MacShot.png(of: host, scale: 2, over: MacTheme.Color.windowGround), named: "avatars-page")
        }
        try checkDressedIcons { try expect($0, $1) }
        try checkAvatarPacks(catalog: MarkCatalog(models: models, agents: AgentType.allCases)) { try expect($0, $1) }
        return checks
    }

    /// A pack's sheet: it draws every avatar it holds, one press dresses every model in it and the next undresses
    /// them, a choice of the person's own stands through both, and an avatar's page burns at each level and gives
    /// the avatar to what is pressed.
    private static func checkAvatarPacks(catalog: MarkCatalog, _ expect: (Bool, String) throws -> Void) throws {
        func wears(_ id: String) -> BrandMark? { MarkLook.maker(id: id)?.mark }
        for pack in AvatarPack.allCases {
            MarkLookStore.pose(.automatic)
            MarkLookStore.update {
                $0.set(MarkChoice(mark: .gemini), for: .model(id: "claude-haiku-5-5", name: "Haiku 5.5", maker: .claude))
            }
            let sheet = AvatarPackSheet(pack, catalog: catalog)
            defer { sheet.close() }
            guard let content = sheet.sheet.contentView else { throw SelfTestFailure("avatar packs: an empty sheet") }
            content.layoutSubtreeIfNeeded()
            try expect(sheet.shelves.cells.count == pack.avatars.count, "every avatar of \(pack) is on its shelf")
            try expect(
                sheet.shelves.cells.allSatisfy { content.bounds.contains(CGPoint(x: $0.convert($0.bounds, to: content).midX, y: 1)) },
                "and none of them runs out of the sheet")
            MarkLookStore.update { $0.pack = pack }
            sheet.refresh()
            try expect(wears("claude-opus-5-6")?.pack == pack && wears("gpt-5.5")?.pack == pack, "worn whole, it dresses every model")
            try expect(wears("claude-opus-5-6") != wears("gpt-5.5"), "two makers' models are told apart in it")
            try expect(wears("claude-haiku-5-5") == .gemini, "a choice of the person's own stands")
            picture(MacShot.png(of: content, scale: 2, over: MacTheme.Color.windowGround), named: "avatar-pack-\(pack.rawValue)")
            sheet.wearSet()
            try expect(!pack.isWorn() && wears("claude-opus-5-6") == .claude, "and a press takes it off")

            guard let avatar = pack.avatars.first(where: { $0 == pack.podium[2].avatar }) else { continue }
            sheet.open(avatar)
            content.layoutSubtreeIfNeeded()
            guard let board = sheet.board else { throw SelfTestFailure("avatar packs: no page for \(avatar)") }
            for tier in PowerTier.lit { board.climb(to: tier) }
            try expect(board.rows.allSatisfy { $0.standing == .no }, "nothing wears it yet")
            board.find("gpt-5.5")
            guard let row = board.rows.first else { throw SelfTestFailure("avatar packs: the page finds no model") }
            MarkLookStore.update { AvatarWearers(avatar, catalog: catalog).toggle(row.subject, in: &$0) }
            sheet.refresh()
            try expect(wears("gpt-5.5") == avatar && row.standing == .chosen, "a model is given it")
            try expect(wears("claude-opus-5-6") == .claude, "and no other is")
            board.find("")
            content.layoutSubtreeIfNeeded()
            picture(MacShot.png(of: content, scale: 2, over: MacTheme.Color.windowGround), named: "avatar-page-\(pack.rawValue)")
            board.toggle(row.subject)
            try expect(wears("gpt-5.5") == .openAI, "and a press takes it back")
        }
    }

    /// One dressed icon the ways the app draws it: standing in rows at every size, on a party card and
    /// in a chip. A decoration keeps inside the room its icon was given, whatever the size.
    private static func checkDressedIcons(_ expect: (Bool, String) throws -> Void) throws {
        let looks = [
            MarkLook(.gemini, badge: .ollama), MarkLook(.claude, badge: .claudeCode),
            MarkLook(.openAI, badge: .xAI), MarkLook(.qwen, badge: nil),
        ]
        let sheet = FlippedStage(frame: NSRect(x: 0, y: 0, width: 620, height: 4 * 72 + 24))
        for (row, look) in looks.enumerated() {
            var x: CGFloat = 20
            let line = CGFloat(row) * 72 + 16
            for side in [14, 18, 24, 32, 48, 64] as [CGFloat] {
                let room = MarkLook.Layout.badge(side: side)
                try expect(
                    room.x >= 0 && room.y >= 0 && room.x + room.side <= side + 0.01,
                    "a decoration stays in its icon's own room at \(Int(side)) pt")
                let icon = MarkLookView(look, side: side)
                icon.setFrameOrigin(NSPoint(x: x, y: line + (64 - side) / 2))
                sheet.addSubview(icon)
                x += side + 18
            }
            let card = PartyMarkView(frame: NSRect(x: x + 16, y: line + 14, width: 36, height: 36))
            card.show(look)
            sheet.addSubview(card)
            let chip = NSImageView(image: BrandMarkImage.inked(look, side: 16, color: nil, gap: 0))
            chip.frame = NSRect(x: x + 84, y: line + 24, width: 16, height: 16)
            sheet.addSubview(chip)
            let chosen = NSImageView(image: BrandMarkImage.inked(look, side: 16, color: .white, gap: 0))
            chosen.frame = NSRect(x: x + 120, y: line + 24, width: 16, height: 16)
            sheet.addSubview(chosen)
        }
        sheet.layoutSubtreeIfNeeded()
        picture(MacShot.png(of: sheet, scale: 2, over: MacTheme.Color.windowGround), named: "icons-dressed")
    }

    private final class FlippedStage: NSView {
        override var isFlipped: Bool { true }
    }
}
