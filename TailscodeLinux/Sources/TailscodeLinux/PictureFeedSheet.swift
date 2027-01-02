import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What the model saw: every picture of one turn, the newest work first, under the words the agent
/// said on the way, on a sheet over the conversation. A press on a tile opens the viewer out of it,
/// standing on the feed, over the turn's pictures in the order they were made.
///
/// It opens on the story of them (`PictureStoryPage`), where the turn has enough for one, and `s` turns to
/// it from the plain squares of everything. The squares are not built before they are asked for.
///
/// Tiles are built near what is on screen and lifted out again when they leave it
/// (`PictureFeedLayout`), so a turn of a thousand pictures is as light as the page in sight. A turn
/// that is still running adds to the feed as it works; what the reader is looking at stays put.
final class PictureFeedSheet: @unchecked Sendable {
    nonisolated(unsafe) private static var open: PictureFeedSheet?

    static var current: PictureFeedSheet? { open }

    typealias Fetch = @Sendable (FileReference, String) -> Void

    /// What the model that names the story's scenes may read beside the pictures' own words: what the person
    /// asked for, and whether the chat has to stay on this computer.
    struct Reading {
        var prompt: String?
        var staysHere = false
    }

    static func present(
        feed: PictureFeed, reading: Reading = Reading(), fetch: @escaping Fetch, quietly: @escaping Fetch,
        notice: @escaping @Sendable (String) -> Void
    ) {
        guard let stack = SheetStack.shared, feed.count > 0 else { return }
        if MediaViewer.current != nil { stack.viewerLayer.closeNow() }
        open?.layer.closeNow()
        let sheet = PictureFeedSheet(
            stack: stack, feed: feed, reading: reading, fetch: fetch, quietly: quietly, notice: notice)
        open = sheet
        sheet.layer.present()
    }

    private let layer: SheetLayer
    private var feed: PictureFeed
    private let fetch: Fetch
    private let quietly: Fetch
    private let notice: @Sendable (String) -> Void
    private var filter = PictureFeed.Filter.all
    private var grids: [Grid] = []
    /// The rows the stretches stand in, and which of them stood there when those were laid.
    private var flow = PictureFeedFlow(counts: [], width: 0)
    private var standing: [ObjectIdentifier] = []
    private var placed: [Grid] = []
    private var width = 0.0
    private var observer: Int?
    private var stories: (any NSObjectProtocol)?
    private let reading: Reading
    /// The page is on its story rather than its squares.
    private var isStory = true
    let tiles = PictureTiles()
    private lazy var story = PictureStoryPage(tiles: tiles)
    private let pages = gtk_stack_new()!
    private var storyButton: UnsafeMutablePointer<GtkWidget>?
    private lazy var beta = BetaBadge(feature: .pictureStory) { [weak self] in
        self.flatMap { $0.story.story?.reportLines(pictures: $0.feed.count) } ?? []
    }

    private let titleLabel = Gtk.label("", css: "viewer-title", selectable: false)
    private let subLabel = Gtk.label("", css: "viewer-sub", selectable: false)
    private let filters = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
    private var filterButtons: [(PictureFeed.Filter, UnsafeMutablePointer<GtkWidget>)] = []
    private let doneButton = Gtk.button(Localized.text("Done"), css: ["studio-done", "viewer-done"], onClick: {})
    private let scroller = gtk_scrolled_window_new()!
    private let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)

    /// The room the feed keeps from its sheet's edges.
    private static let margin: Int32 = 16

    var turn: String { feed.turn }
    var isOpenTurn: Bool { feed.isOpen }

    private init(
        stack: SheetStack, feed: PictureFeed, reading: Reading, fetch: @escaping Fetch, quietly: @escaping Fetch,
        notice: @escaping @Sendable (String) -> Void
    ) {
        layer = stack.feedLayer
        self.feed = feed
        self.reading = reading
        self.fetch = fetch
        self.quietly = quietly
        self.notice = notice
        build()
        observer = PictureStore.shared.addObserver { [weak self] key, _ in
            Gtk.onMain { [weak self] in self?.landed(key) }
        }
        stories = NotificationCenter.default.addObserver(forName: PictureDirector.didChange, object: nil, queue: nil) {
            [weak self] note in
            guard let turn = self?.turn, PictureDirector.isAbout(turn, note) else { return }
            Gtk.onMain { [weak self] in self?.tell() }
        }
    }

    private func build() {
        layer.arrival = .rise
        layer.name = "feed"
        layer.setDialogName(feed.title)
        layer.addSheetClass("viewer-sheet")
        layer.detail = { [weak self] in self?.feed.turn ?? "" }
        layer.prepare = { [weak self] in self?.fill() }
        layer.keys = { [weak self] keyval, state in self?.handleKey(keyval, state) ?? false }
        layer.onClosed = { [weak self] in self?.tearDown() }
        layer.focusInitial = { [weak self] in
            guard let self else { return }
            gtk_widget_grab_focus(self.isStory ? self.story.widget : self.scroller)
        }
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_hexpand(scroller, 1)
        gtk_widget_set_vexpand(scroller, 1)
        gtk_widget_set_focusable(scroller, 1)
        Gtk.addClass(scroller, "viewer-canvas")
        Gtk.margins(column, top: 4, bottom: Self.margin, leading: Self.margin, trailing: Self.margin)
        gtk_scrolled_window_set_child(op(scroller), column)
        let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))!
        Gtk.connect(UnsafeMutableRawPointer(adjustment), "value-changed") { [weak self] in
            self?.reveal()
        }
        story.onPress = { [weak self] in self?.press($0) }
        story.onWant = { [weak self] picture, leads in self?.ask(picture, leads: leads) }
        story.onNear = { [weak self] in Gtk.onMain { [weak self] in self?.tell() } }
        gtk_stack_add_child(op(pages), story.widget)
        gtk_stack_add_child(op(pages), scroller)
        gtk_stack_set_transition_type(op(pages), GTK_STACK_TRANSITION_TYPE_CROSSFADE)
        gtk_stack_set_transition_duration(op(pages), 160)
        let host = gtk_overlay_new()!
        gtk_overlay_set_child(op(host), pages)
        let watch = Gtk.widthWatch()
        gtk_overlay_add_overlay(op(host), watch)
        Gtk.onAreaResize(watch) { [weak self] width, _ in self?.measured(Double(width)) }
        layer.install(toolbar: makeToolbar(), body: host)
    }

    private func makeToolbar() -> UnsafeMutablePointer<GtkWidget> {
        let bar = gtk_center_box_new()!
        Gtk.addClass(bar, "studio-sheet-bar")
        Gtk.addClass(bar, "viewer-bar")
        gtk_widget_set_size_request(bar, -1, Int32(StudioSheetMetrics.toolbarHeight))
        gtk_widget_set_valign(filters, GTK_ALIGN_CENTER)
        let storyButton = Gtk.button(PictureStoryWords.story, css: ["viewer-button"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.chooseStory() }
        }
        gtk_widget_set_focus_on_click(storyButton, 0)
        storyButton.answers(to: "s")
        gtk_box_append(ptr(filters), storyButton)
        self.storyButton = storyButton
        for filter in PictureFeed.Filter.allCases {
            let button = Gtk.button(filter.title, css: ["viewer-button"]) { [weak self] in
                Gtk.onMain { [weak self] in self?.choose(filter) }
            }
            gtk_widget_set_focus_on_click(button, 0)
            filterButtons.append((filter, button))
            gtk_box_append(ptr(filters), button)
        }
        let start = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_box_append(ptr(start), filters)
        gtk_box_append(ptr(start), beta.widget)
        gtk_center_box_set_start_widget(op(bar), start)
        let middle = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_valign(middle, GTK_ALIGN_CENTER)
        for label in [titleLabel, subLabel] {
            gtk_label_set_xalign(op(label), 0.5)
            gtk_widget_set_halign(label, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(middle), label)
        }
        gtk_center_box_set_center_widget(op(bar), middle)
        gtk_widget_set_valign(doneButton, GTK_ALIGN_CENTER)
        gtk_widget_set_focus_on_click(doneButton, 0)
        doneButton.answers(to: "escape")
        Gtk.connect(UnsafeMutableRawPointer(doneButton), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.layer.dismiss() }
        }
        gtk_center_box_set_end_widget(op(bar), doneButton)
        return bar
    }

    private func choose(_ next: PictureFeed.Filter) {
        guard isStory || next != filter else { return }
        isStory = false
        filter = next
        scrollToTop()
        fill()
    }

    private func chooseStory() {
        guard !isStory, PictureStory.isWorthTelling(feed) else { return }
        isStory = true
        filter = .all
        fill()
    }

    /// Draws the story as far as it is told, and asks for what the reader has come near.
    private func tell() {
        guard isStory else { return }
        story.open(feed)
        let told = PictureDirector.shared.show(
            feed, prompt: reading.prompt, staysHere: reading.staysHere, near: story.near)
        told.map(story.show)
    }

    private func scrollToTop() {
        if isStory { return story.scrollToTop() }
        gtk_adjustment_set_value(gtk_scrolled_window_get_vadjustment(op(scroller)), 0)
    }

    /// The turn worked on. Newer stretches arrive above, so a reader who has scrolled away from the
    /// top is moved down by exactly what was added and sees nothing move.
    func update(_ next: PictureFeed) {
        guard next != feed else { return }
        guard !isStory else {
            feed = next
            return fill()
        }
        let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))!
        let value = gtk_adjustment_get_value(adjustment)
        let before = height
        feed = next
        fill()
        guard value > 40 else { return }
        let grown = max(0, height - before)
        gtk_adjustment_configure(
            adjustment, value + grown, 0, gtk_adjustment_get_upper(adjustment) + grown,
            gtk_adjustment_get_step_increment(adjustment), gtk_adjustment_get_page_increment(adjustment),
            gtk_adjustment_get_page_size(adjustment))
    }

    private var height: Double {
        flow.rows.reduce(0) { $0 + ($1.map { grids[$0.section].height }.max() ?? 0) }
    }

    /// Stands the stretches in the rows the width gives them. Nothing moves when the rows are the ones
    /// already standing.
    private func place() {
        guard width > 0 else { return }
        let next = PictureFeedFlow(counts: grids.map(\.section.pictures.count), width: width)
        let order = grids.map { ObjectIdentifier($0) }
        defer { for block in next.rows.joined() { grids[block.section].lay(block) } }
        guard next != flow || order != standing else { return }
        flow = next
        standing = order
        Gtk.emptying(column) {
            for grid in placed { gtk_box_remove(ptr(gtk_widget_get_parent(grid.widget)), grid.widget) }
            Gtk.removeChildren(of: column)
        }
        placed = grids
        for blocks in next.rows {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: Int32(PictureFeedFlow.gutter))
            for block in blocks { gtk_box_append(ptr(row), grids[block.section].widget) }
            gtk_box_append(ptr(column), row)
        }
    }

    /// The stretches of work as they stand now. One whose pictures are what they were keeps the
    /// widgets it has.
    private func fill() {
        gtk_label_set_text(op(titleLabel), feed.title)
        gtk_label_set_text(op(subLabel), feed.subtitle)
        let mixed = PictureFeed.Filter.allCases.dropFirst().filter { !feed.newestFirst($0).isEmpty }.count > 1
        let hasStory = PictureStory.isWorthTelling(feed)
        if !hasStory { isStory = false }
        gtk_widget_set_visible(filters, mixed || hasStory ? 1 : 0)
        gtk_widget_set_visible(beta.widget, isStory ? 1 : 0)
        if let storyButton {
            gtk_widget_set_visible(storyButton, hasStory ? 1 : 0)
            wear(storyButton, isChosen: isStory)
        }
        for (kind, button) in filterButtons {
            gtk_widget_set_visible(button, mixed || kind == .all ? 1 : 0)
            wear(button, isChosen: !isStory && kind == filter)
        }
        gtk_stack_set_visible_child(op(pages), isStory ? story.widget : scroller)
        guard !isStory else { return tell() }
        let sections = feed.newestFirst(filter)
        let held = Dictionary(uniqueKeysWithValues: grids.map { ($0.section.id, $0) })
        grids = sections.map { section in
            guard let grid = held[section.id], grid.section == section else {
                return Grid(section: section, sheet: self)
            }
            return grid
        }
        place()
        reveal()
        Gtk.after(30) { [weak self] in Gtk.onMain { [weak self] in self?.reveal() } }
    }

    private func wear(_ button: UnsafeMutablePointer<GtkWidget>, isChosen: Bool) {
        if isChosen { Gtk.addClass(button, "viewer-on") } else { Gtk.removeClass(button, "viewer-on") }
    }

    private func measured(_ whole: Double) {
        story.measured(whole)
        let next = whole - 2 * Double(Self.margin)
        guard next > 40, next != width else { return }
        width = next
        place()
        Gtk.after(1) { [weak self] in Gtk.onMain { [weak self] in self?.reveal() } }
    }

    /// Builds the tiles near what is on screen, and lifts out the ones that are not.
    private func reveal() {
        guard width > 0, layer.isUp else { return }
        let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))!
        let top = gtk_adjustment_get_value(adjustment)
        let page = max(gtk_adjustment_get_page_size(adjustment), 400)
        for grid in grids { grid.reveal(from: top - page * 0.5, to: top + page * 1.5, in: column) }
    }

    private func landed(_ key: String) {
        if isStory { return story.landed(key) }
        for grid in grids { grid.landed(key) }
    }

    fileprivate func press(_ picture: SeenPicture) {
        let album = FeedAlbum(feed)
        let shown = feed.newestFirst(filter).reversed().flatMap(\.pictures).map(PictureAlbum.item)
        let fetch = self.fetch
        MediaViewer.present(
            items: shown.map { album.page($0, fetch: fetch) }, startKey: PictureAlbum.key(of: picture),
            landing: ImageGallery.landing, tiles: tiles, notice: notice)
    }

    fileprivate func ask(_ picture: SeenPicture, leads: Bool = false) {
        if leads { return quietly(PictureSmall.leadCopy(of: picture.file), PictureSmall.leadKey(picture.file)) }
        quietly(PictureSmall.copy(of: picture.file), PictureSmall.key(picture.file))
    }

    private func handleKey(_ keyval: UInt32, _ mask: UInt32) -> Bool {
        layer.route(keyval: keyval, state: mask) { chord, keyval in
            if keyval == Keymap.escape {
                layer.dismiss()
                return true
            }
            guard !chord.control, !chord.alt else { return false }
            switch keyval {
            case 0xFF50, UInt32(UnicodeScalar("g").value) where !chord.shift:
                scrollToTop()
            case UInt32(UnicodeScalar("s").value): chooseStory()
            case UInt32(UnicodeScalar("1").value): choose(.all)
            case UInt32(UnicodeScalar("2").value): choose(.made)
            case UInt32(UnicodeScalar("3").value): choose(.lookedAt)
            case UInt32(UnicodeScalar("j").value): step(1)
            case UInt32(UnicodeScalar("k").value): step(-1)
            default: return false
            }
            return true
        }
    }

    private func step(_ direction: Double) {
        if isStory { return story.scroll(by: direction * 160) }
        let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))!
        gtk_adjustment_set_value(adjustment, gtk_adjustment_get_value(adjustment) + direction * 160)
    }

    private func tearDown() {
        observer.map(PictureStore.shared.removeObserver)
        observer = nil
        if let stories { NotificationCenter.default.removeObserver(stories) }
        stories = nil
        PictureDirector.shared.putAway(turn)
        layer.uninstall()
        grids = []
        if Self.open === self { Self.open = nil }
    }

    /// Opens the `index`th tile in reading order, for a harness.
    func driverPress(_ index: Int) {
        let all = feed.newestFirst(filter).flatMap(\.pictures)
        if all.indices.contains(index) { press(all[index]) }
    }

    func driverFilter(_ index: Int) { PictureFeed.Filter(rawValue: index).map(choose) }

    func driverStory() { chooseStory() }

    func driverUnfold() { story.driverToggle() }

    /// Where each scene's pictures start, for a check that words arriving move none of them.
    var storyStands: [Int: Double] { story.stands }

    func driverScroll(_ value: Double) {
        if isStory { return story.scroll(by: value) }
        gtk_adjustment_set_value(gtk_scrolled_window_get_vadjustment(op(scroller)), value)
    }

    func dismiss() { layer.dismiss() }

    /// What a harness reads: the pictures, the stretches, and how many tiles are really built.
    var summary: String {
        "state=\(layer.state) pictures=\(feed.count) sections=\(grids.count) filter=\(filter) tiles=\(grids.reduce(0) { $0 + $1.built }) drawn=\(grids.reduce(0) { $0 + $1.drawn }) open=\(feed.isOpen) story=\(isStory)" + (isStory ? " \(story.summary)" : "")
    }

    /// The feed's own answer to what the viewer asks about a picture's versions.
    private final class FeedAlbum: @unchecked Sendable {
        private let feed: PictureFeed
        init(_ feed: PictureFeed) { self.feed = feed }

        func page(_ item: ImageGallery.Item, fetch: @escaping Fetch) -> MediaViewer.Item {
            var page = ImageGallery.page(item, album: nil, isInFeed: true, fetch: fetch)
            page.versions = { [feed] in
                (item.seen.map { feed.versions(of: $0.id) } ?? []).map(PictureAlbum.item).map {
                    self.page($0, fetch: fetch)
                }
            }
            return page
        }
    }
}

extension PictureFeedSheet {
    /// One stretch of the work: what the agent said, and the squares under it.
    fileprivate final class Grid: @unchecked Sendable {
        let section: PictureFeed.Section
        let widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        private weak var sheet: PictureFeedSheet?
        private let fixed = gtk_fixed_new()!
        private var layout = PictureFeedLayout(count: 0, width: 0)
        private var width = 0.0
        private var tiles: [Int: Tile] = [:]

        init(section: PictureFeed.Section, sheet: PictureFeedSheet) {
            self.section = section
            self.sheet = sheet
            g_object_ref_sink(UnsafeMutableRawPointer(widget))
            gtk_widget_set_margin_top(widget, 14)
            gtk_widget_set_valign(widget, GTK_ALIGN_END)
            if let words = section.words {
                let label = Gtk.label(words, css: "feed-words", wrap: true, selectable: false)
                gtk_label_set_xalign(op(label), 0)
                gtk_label_set_lines(op(label), 3)
                gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
                gtk_label_set_max_width_chars(op(label), 24)
                gtk_box_append(ptr(widget), label)
            }
            gtk_widget_set_halign(fixed, GTK_ALIGN_START)
            gtk_widget_set_vexpand(fixed, 0)
            gtk_box_append(ptr(widget), fixed)
        }

        var built: Int { tiles.count }
        var drawn: Int { tiles.values.filter(\.isDrawn).count }
        /// The grid's own height and an even share for its words, which is all a kept place needs.
        var height: Double { layout.height + 22 + (section.words == nil ? 0 : 26) }

        deinit { g_object_unref(UnsafeMutableRawPointer(widget)) }

        func lay(_ block: PictureFeedFlow.Block) {
            guard block.layout != layout || block.width != width else { return }
            layout = block.layout
            width = block.width
            for tile in tiles.values { gtk_fixed_remove(ptr(fixed), tile.widget) }
            tiles = [:]
            gtk_widget_set_size_request(fixed, Int32(width), Int32(layout.height))
        }

        func reveal(from top: Double, to bottom: Double, in column: UnsafeMutablePointer<GtkWidget>) {
            guard let sheet, let place = Gtk.bounds(of: fixed, in: column) else { return }
            let near = layout.tiles(from: top - place.y, to: bottom - place.y)
            for (index, tile) in tiles where !near.contains(index) {
                gtk_fixed_remove(ptr(fixed), tile.widget)
                tiles[index] = nil
            }
            for index in near where tiles[index] == nil {
                let tile = Tile(section.pictures[index], side: Int32(layout.side), sheet: sheet)
                let origin = layout.origin(of: index)
                gtk_fixed_put(ptr(fixed), tile.widget, origin.x, origin.y)
                tiles[index] = tile
            }
        }

        func landed(_ key: String) {
            for tile in tiles.values where tile.smallKey == key || tile.key == key { tile.draw() }
        }
    }

    /// One picture's square: the picture filling it, which version it is, and a frame of the accent
    /// round the ones the chat itself shows.
    fileprivate final class Tile: @unchecked Sendable {
        let widget = gtk_button_new()!
        let key: String
        let smallKey: String
        private let picture: SeenPicture
        private let side: Int32
        private weak var sheet: PictureFeedSheet?
        private(set) var isDrawn = false

        init(_ picture: SeenPicture, side: Int32, sheet: PictureFeedSheet) {
            self.picture = picture
            self.side = side
            self.sheet = sheet
            key = PictureAlbum.key(of: picture)
            smallKey = PictureSmall.key(picture.file)
            Gtk.addClass(widget, "flat")
            Gtk.addClass(widget, "feed-tile")
            if picture.isShown { Gtk.addClass(widget, "feed-tile-shown") }
            gtk_widget_set_size_request(widget, side, side)
            gtk_widget_set_overflow(widget, GTK_OVERFLOW_HIDDEN)
            Tip.set(widget, "\(picture.name)\n\(picture.story)")
            tailscode_set_accessible_label(widget, "\(picture.name), \(picture.story)")
            Gtk.connect(UnsafeMutableRawPointer(widget), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.sheet?.press(self.picture)
                }
            }
            draw()
        }

        func draw() {
            let bits = PictureSmall.texture(picture.file, rows: picture.rows)
            let content: UnsafeMutablePointer<GtkWidget>
            if bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)),
                let drawn = tailscode_picture_for_texture_sized(texture, side, side)
            {
                gtk_picture_set_content_fit(op(drawn), GTK_CONTENT_FIT_COVER)
                gtk_widget_set_size_request(drawn, side, side)
                sheet?.tiles.stand(drawn, for: key, fitted: false)
                content = drawn
                isDrawn = true
            } else {
                let isGone = PictureStore.shared.isGone(smallKey)
                let waiting = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
                Gtk.addClass(waiting, "feed-tile-waiting")
                gtk_widget_set_size_request(waiting, side, side)
                if isGone {
                    let words = Gtk.label(ViewerWords.missing, css: "viewer-sub", wrap: true, selectable: false)
                    gtk_label_set_justify(op(words), GTK_JUSTIFY_CENTER)
                    gtk_label_set_width_chars(op(words), 14)
                    gtk_label_set_max_width_chars(op(words), 14)
                    gtk_widget_set_vexpand(words, 1)
                    gtk_widget_set_halign(words, GTK_ALIGN_CENTER)
                    gtk_box_append(ptr(waiting), words)
                } else {
                    sheet?.ask(picture)
                }
                content = waiting
                isDrawn = false
            }
            guard picture.versions > 1 else {
                gtk_button_set_child(ptr(widget), content)
                return
            }
            let chip = Gtk.label("\(picture.version)/\(picture.versions)", css: "feed-tile-version", selectable: false)
            gtk_widget_set_halign(chip, GTK_ALIGN_START)
            gtk_widget_set_valign(chip, GTK_ALIGN_END)
            gtk_widget_set_can_target(chip, 0)
            let stacked = gtk_overlay_new()!
            gtk_overlay_set_child(op(stacked), content)
            gtk_overlay_add_overlay(op(stacked), chip)
            gtk_button_set_child(ptr(widget), stacked)
        }
    }
}
