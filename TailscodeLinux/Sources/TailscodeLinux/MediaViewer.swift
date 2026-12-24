import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The picture viewer, risen as a sheet in the window rather than opened as one of its own. It is
/// the conversation's gallery (every picture of the chat, paged) and the Studio's own viewer
/// (every picture on its shelf with its making named) in one body: a toolbar of previous and next, the
/// file's name with `n of m`, and the actions; a canvas the pictures are judged on; and Done.
///
/// It stands on the first free layer of the window's `SheetStack`: the bottom one over a
/// conversation, the one above the Studio over the Studio, with the same insets pushed in by Core's
/// depth so the Studio's edge shows above it. One viewer exists at a time; asking for another while
/// it is up changes what it shows, with no motion.
///
/// Over a conversation the sheet does not rise: it arrives in place while the picture that was
/// pressed flies out of its tile, and leaves while the page being shown flies home (`ViewerFlight`).
///
/// A page paints the preview texture the transcript already holds and sharpens when the original's
/// full-resolution decode lands, so a page turn is instant. What a save or a copy hands over is the
/// original bytes, never the preview, whose size is the transcript's rather than the picture's.
final class MediaViewer: @unchecked Sendable {
    /// One more thing the viewer can do with the picture in front of it.
    struct Action: Sendable {
        let title: String
        let run: @Sendable () -> Void
    }

    /// A picture the viewer can show, described by what it can be asked rather than by where it
    /// came from: the conversation's pictures live in a transcript cache and the Studio's on disk.
    struct Item: Sendable {
        let key: String
        let name: String
        /// A line about how the picture was made, for the line under its name.
        let facts: @Sendable () -> String?
        /// Everything that is worth reading in full and does not fit under the name.
        let tooltip: @Sendable () -> String?
        /// The texture on hand to paint, or 0 while there is none.
        let texture: @Sendable () -> UInt
        /// The picture's own pixel size when it is known without decoding it.
        let dimensions: @Sendable () -> (Int32, Int32)?
        /// The original bytes, or nil while they are not on this device.
        let original: @Sendable () -> Data?
        /// Asks for the pixels to be brought here, when there is nothing to paint.
        let fetch: @Sendable () -> Void
        /// Lets go of anything the viewer held for this picture.
        let release: @Sendable () -> Void
        let actions: @Sendable () -> [Action]
        /// A small copy to draw in the filmstrip and until the page has its own, or 0.
        var small: @Sendable () -> UInt = { 0 }
        var askSmall: @Sendable () -> Void = {}
        /// Whether the machine that had the file said it is not there any more.
        var isGone: @Sendable () -> Bool = { false }
        /// The other versions of the same picture with this one among them, oldest first.
        var versions: @Sendable () -> [Item] = { [] }
        /// Opens everything the agent worked through in the picture's turn.
        var openFeed: (@Sendable () -> Void)?
    }

    nonisolated(unsafe) private static var open: MediaViewer?

    /// The viewer while it stands on a layer, for the headless driver and for anything that asks.
    static var current: MediaViewer? { open }

    /// How a source says it has a new picture for a key: it is handed what to call, and returns how
    /// to stop being told.
    typealias Landing = @Sendable (@escaping @Sendable (String) -> Void) -> (@Sendable () -> Void)

    /// Shows `items`, on the one with `startKey`. A viewer already up is re-targeted to them with no
    /// motion; otherwise one rises on the first free layer of the window's stack.
    ///
    /// `tiles` is where the conversation draws these pictures, when they came from one: the
    /// viewer opens the picture out of its tile and puts the page being shown back in its own.
    /// `left` is told which page was up when the viewer went.
    static func present(
        items: [Item], startKey: String, landing: Landing? = nil, tiles: PictureTiles? = nil,
        notice: @escaping @Sendable (String) -> Void, left: (@Sendable (String) -> Void)? = nil
    ) {
        guard !items.isEmpty, let stack = SheetStack.shared else {
            items.forEach { $0.release() }
            return
        }
        ClipSheet.closeNow()
        let start = items.firstIndex { $0.key == startKey } ?? 0
        if let viewer = open {
            viewer.retarget(items: items, start: start, landing: landing, notice: notice)
            viewer.left = left
            viewer.flight.retarget(tiles: tiles, showing: viewer.currentKey)
            viewer.layer.present()
            return
        }
        let viewer = MediaViewer(
            stack: stack, items: items, start: start, landing: landing, tiles: tiles,
            notice: notice)
        viewer.left = left
        open = viewer
        viewer.flight.arrive(with: viewer.flightPicture)
        viewer.layer.present()
    }

    private var items: [Item]
    private var pager: ViewerPager
    private(set) var zoom = ViewerZoom.fit
    private let layer: SheetLayer
    private let flight: ViewerFlight
    private var bar: UnsafeMutablePointer<GtkWidget>?
    private var notice: @Sendable (String) -> Void
    private var left: (@Sendable (String) -> Void)?
    private var stopListening: (@Sendable () -> Void)?
    private var noticeText: String?
    private var noticeEnds: Date?
    private var lastRelease: Double = 0
    private let driving: Bool

    private let titleLabel = Gtk.label("", css: "viewer-title", selectable: false)
    private let subLabel = Gtk.label("", css: "viewer-sub", selectable: false)
    private let previousButton: UnsafeMutablePointer<GtkWidget>
    private let nextButton: UnsafeMutablePointer<GtkWidget>
    private let zoomButton: UnsafeMutablePointer<GtkWidget>
    private let versionsButton: UnsafeMutablePointer<GtkWidget>
    private let feedButton: UnsafeMutablePointer<GtkWidget>
    private let copyButton: UnsafeMutablePointer<GtkWidget>
    private let saveButton: UnsafeMutablePointer<GtkWidget>
    private let moreButton: UnsafeMutablePointer<GtkWidget>
    private let doneButton: UnsafeMutablePointer<GtkWidget>
    private let menu: ActionBox
    private let scroller = gtk_scrolled_window_new()!
    private let holder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)

    private let strip = ViewerStrip()

    /// The full-resolution textures the viewer owns, the page being looked at and its neighbours,
    /// least recently shown first. The transcript keeps only downsampled previews, so a page
    /// sharpens from the original bytes; with the pages beside it decoded too, turning back and
    /// forth between two versions is two whole pictures and never a blur between them.
    private var fulls: [(key: String, bits: UInt)] = []
    private var decoding: Set<String> = []
    private static let fullLimit = 3

    /// What the viewer was showing when it turned to one picture's versions, to go back to.
    private var album: (items: [Item], index: Int)?
    /// What the versions button would turn to, read once for each page.
    private var family: (key: String, items: [Item]) = ("", [])

    /// How many times a page has been drawn, which a harness reads to prove a move or a re-target
    /// drew what it claims to.
    private(set) var renders = 0

    private init(
        stack: SheetStack, items: [Item], start: Int, landing: Landing?, tiles: PictureTiles?,
        notice: @escaping @Sendable (String) -> Void
    ) {
        self.items = items
        self.pager = ViewerPager(count: items.count, index: start)
        self.notice = notice
        self.layer = stack.viewerLayer
        self.flight = ViewerFlight(layer: stack.viewerLayer, tiles: tiles)
        self.driving = ProcessInfo.processInfo.environment["TAILSCODE_DRIVE"] != nil
        previousButton = Gtk.button("‹", css: ["viewer-button"], onClick: {})
        nextButton = Gtk.button("›", css: ["viewer-button"], onClick: {})
        zoomButton = Gtk.button(ViewerZoom.fit.buttonWord, css: ["viewer-button"], onClick: {})
        versionsButton = Gtk.button(ViewerWords.versions(2), css: ["viewer-button"], onClick: {})
        feedButton = Gtk.button(ViewerWords.allPictures, css: ["viewer-button"], onClick: {})
        copyButton = Gtk.button(Localized.text("Copy"), css: ["viewer-button"], onClick: {})
        saveButton = Gtk.button(Localized.text("Save to Downloads"), css: ["viewer-button"], onClick: {})
        let menu = ActionBox()
        self.menu = menu
        moreButton = Gtk.menuButton(
            "⋯", css: ["viewer-button"],
            rows: { menu.actions.map { (title: $0.title, detail: nil, action: $0.run) } })
        doneButton = Gtk.button(Localized.text("Done"), css: ["studio-done", "viewer-done"], onClick: {})
        build()
        listen(landing)
    }

    private func build() {
        layer.name = "viewer"
        layer.setDialogName(Localized.text("Picture viewer, dialog"))
        layer.addSheetClass("viewer-sheet")
        layer.detail = { [weak self] in self?.currentKey ?? "" }
        layer.prepare = { [weak self] in self?.render() }
        layer.retarget = { [weak self] in self?.render() }
        layer.focusInitial = { [weak self] in
            guard let self else { return }
            gtk_widget_grab_focus(self.scroller)
        }
        layer.onClosed = { [weak self] in self?.tearDown() }
        layer.willLeave = { [weak self] in
            guard let self else { return }
            self.flight.leave(with: self.flightPicture)
        }
        flight.room = { [weak self] in self?.pictureRoom }
        flight.setWords = { [weak self] presence in
            guard let bar = self?.bar else { return }
            gtk_widget_set_opacity(bar, presence)
        }
        flight.setPage = { [weak self] shown in
            guard let self else { return }
            gtk_widget_set_opacity(self.holder, shown ? 1 : 0)
        }
        layer.keys = { [weak self] keyval, state in
            self?.handleKey(keyval: keyval, state: state) ?? false
        }

        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_NEVER)
        gtk_widget_set_hexpand(scroller, 1)
        gtk_widget_set_vexpand(scroller, 1)
        gtk_widget_set_focusable(scroller, 1)
        Gtk.addClass(scroller, "viewer-canvas")
        Gtk.margins(holder, Self.canvasMargin)
        gtk_scrolled_window_set_child(op(scroller), holder)
        wireCanvas()

        strip.source = ViewerStrip.Source(
            texture: { [weak self] in self?.stripTexture($0) ?? 0 },
            ask: { [weak self] at in
                guard let self, self.items.indices.contains(at) else { return }
                self.items[at].askSmall()
            })
        strip.chosen = { [weak self] in self?.turn(to: $0) }
        let body = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.margins(strip.widget, top: 0, bottom: 8, leading: 12, trailing: 12)
        gtk_box_append(ptr(body), scroller)
        gtk_box_append(ptr(body), strip.widget)
        layer.install(toolbar: makeToolbar(), body: body)
    }

    private func makeToolbar() -> UnsafeMutablePointer<GtkWidget> {
        let bar = gtk_center_box_new()!
        self.bar = bar
        Gtk.addClass(bar, "studio-sheet-bar")
        Gtk.addClass(bar, "viewer-bar")
        gtk_widget_set_size_request(bar, -1, Int32(StudioSheetMetrics.toolbarHeight))

        let paging = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_widget_set_valign(paging, GTK_ALIGN_CENTER)
        Tip.set(previousButton, Localized.text("Previous picture"))
        Tip.set(nextButton, Localized.text("Next picture"))
        gtk_box_append(ptr(paging), previousButton)
        gtk_box_append(ptr(paging), nextButton)
        gtk_center_box_set_start_widget(op(bar), paging)

        let middle = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_valign(middle, GTK_ALIGN_CENTER)
        gtk_widget_set_halign(middle, GTK_ALIGN_CENTER)
        for label in [titleLabel, subLabel] {
            gtk_label_set_xalign(op(label), 0.5)
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
            gtk_label_set_max_width_chars(op(label), 64)
            gtk_widget_set_halign(label, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(middle), label)
        }
        gtk_center_box_set_center_widget(op(bar), middle)

        let trailing = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_valign(trailing, GTK_ALIGN_CENTER)
        for button in [versionsButton, feedButton, zoomButton, copyButton, saveButton, moreButton, doneButton] {
            gtk_box_append(ptr(trailing), button)
        }
        gtk_center_box_set_end_widget(op(bar), trailing)

        for button in [
            previousButton, nextButton, versionsButton, feedButton, zoomButton, copyButton, saveButton, doneButton,
        ] {
            gtk_widget_set_focus_on_click(button, 0)
        }
        wire(previousButton) { $0.perform(.previous) }
        wire(nextButton) { $0.perform(.next) }
        wire(versionsButton) { $0.perform(.versions) }
        wire(feedButton) { $0.perform(.feed) }
        wire(zoomButton) { $0.perform(.toggleZoom) }
        wire(copyButton) { $0.perform(.copy) }
        wire(saveButton) { $0.perform(.save) }
        wire(doneButton) { $0.perform(.close) }
        Tip.set(zoomButton, Localized.text("Zoom"))
        for (button, key) in [
            (previousButton, "left"), (nextButton, "right"), (versionsButton, "v"), (feedButton, "a"), (zoomButton, "z"),
            (copyButton, "y"), (saveButton, "ctrl+s"),
            (doneButton, "escape"),
        ] {
            button.answers(to: key)
        }
        return bar
    }

    private func wire(
        _ button: UnsafeMutablePointer<GtkWidget>, _ action: @escaping @Sendable (MediaViewer) -> Void
    ) {
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                action(self)
            }
        }
    }

    private func listen(_ landing: Landing?) {
        stopListening?()
        stopListening = landing?({ [weak self] key in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.strip.redraw()
                if key == self.currentKey { self.render() } else { self.readAhead() }
            }
        })
    }

    private func retarget(
        items next: [Item], start: Int, landing: Landing?, notice: @escaping @Sendable (String) -> Void
    ) {
        dropFulls()
        let old = album.map { $0.items + items } ?? items
        old.forEach { $0.release() }
        album = nil
        items = next
        pager = ViewerPager(count: next.count, index: start)
        zoom = .fit
        self.notice = notice
        listen(landing)
    }

    private var currentKey: String { items[pager.index].key }

    private var currentItem: Item { items[pager.index] }

    /// The page being shown as a flight draws it: the texture on hand and the picture's shape.
    private var flightPicture: ViewerFlight.Picture? {
        let item = currentItem
        let shown = texture(for: item)
        guard shown.bits != 0, let size = pixelSize(of: item), size.0 > 0, size.1 > 0 else { return nil }
        return ViewerFlight.Picture(
            key: item.key, bits: shown.bits, aspect: Double(size.0) / Double(size.1))
    }

    /// The room a page fits its picture into: the canvas less the margin a picture keeps from
    /// its edges, in the window's coordinates. A flight ends on the picture fitted into this.
    private var pictureRoom: PictureFlight.Rect? {
        guard let canvas = layer.bounds(of: scroller) else { return nil }
        let margin = Double(Self.canvasMargin)
        return PictureFlight.Rect(
            x: canvas.x + margin, y: canvas.y + margin, width: canvas.width - 2 * margin,
            height: canvas.height - 2 * margin)
    }

    private func tearDown() {
        stopListening?()
        stopListening = nil
        flight.finish()
        layer.willLeave = nil
        dropFulls()
        (album?.items ?? []).forEach { $0.release() }
        items.forEach { $0.release() }
        layer.uninstall()
        if Self.open === self { Self.open = nil }
        left?(currentKey)
        left = nil
        StudioNotices.shared.lookAgain()
    }

    /// What a command does: the page moves, the zoom changes, the picture is copied or saved, or the
    /// sheet leaves. Every key and every button comes here, so the two cannot drift.
    func perform(_ command: ViewerCommand) {
        switch command {
        case .previous: page(.previous)
        case .next: page(.next)
        case .first: page(.first)
        case .last: page(.last)
        case .zoomIn:
            zoom = zoom.zoomedIn(fit: fitScale)
            render()
        case .zoomOut:
            zoom = zoom.zoomedOut(fit: fitScale)
            render()
        case .fit:
            zoom = .fit
            render()
        case .actualSize:
            zoom = .actual
            render()
        case .toggleZoom:
            zoom = zoom.toggled
            render()
        case .versions: turnToVersions()
        case .feed: currentItem.openFeed?()
        case .copy: copy()
        case .save: save()
        case .close: layer.dismiss()
        }
    }

    private func page(_ command: ViewerCommand) {
        guard pager.canPage else { return }
        switch command {
        case .previous: pager.advance(by: -1)
        case .next: pager.advance(by: 1)
        case .first: pager.first()
        default: pager.last()
        }
        turned()
    }

    private func turn(to index: Int) {
        guard items.indices.contains(index), index != pager.index else { return }
        pager = ViewerPager(count: items.count, index: index)
        turned()
    }

    /// Another page is up. Among one picture's versions the zoom and the place stay where they are,
    /// so what changed between two of them is what moves; anywhere else a page starts whole.
    private func turned() {
        if album == nil { zoom = .fit }
        flight.turned(to: currentKey)
        render()
    }

    /// Turns the viewer to every version of the picture being shown, or back to the pictures it was
    /// among, on the version last looked at where that one is among them.
    private func turnToVersions() {
        let key = currentKey
        if let back = album {
            album = nil
            items = back.items
            pager = ViewerPager(count: items.count, index: items.firstIndex { $0.key == key } ?? back.index)
        } else {
            let versions = versionsHere()
            guard versions.count > 1 else { return }
            album = (items, pager.index)
            items = versions
            pager = ViewerPager(count: versions.count, index: versions.firstIndex { $0.key == key } ?? versions.count - 1)
        }
        shownStrip = ""
        flight.turned(to: currentKey)
        render()
    }

    private func versionsHere() -> [Item] {
        if family.key != currentKey { family = (currentKey, currentItem.versions()) }
        return family.items
    }

    private func stripTexture(_ index: Int) -> UInt {
        guard items.indices.contains(index) else { return 0 }
        let small = items[index].small()
        return small != 0 ? small : items[index].texture()
    }

    /// Which pictures the strip was last given, so other ones settle at once instead of sliding.
    private var shownStrip = ""

    /// The scale that fits the page being looked at into the room the canvas has.
    private var fitScale: Double {
        let margin = Double(2 * Self.canvasMargin)
        let room = (
            width: Double(gtk_widget_get_width(scroller)) - margin,
            height: Double(gtk_widget_get_height(scroller)) - margin
        )
        guard let size = pixelSize(of: currentItem), size.0 > 0, size.1 > 0, room.width > 0, room.height > 0
        else { return 1 }
        return min(room.width / Double(size.0), room.height / Double(size.1))
    }

    private func texture(for item: Item) -> (bits: UInt, isFull: Bool) {
        if let full = fulls.first(where: { $0.key == item.key }) { return (full.bits, true) }
        let own = item.texture()
        return (own != 0 ? own : item.small(), false)
    }

    private func pixelSize(of item: Item) -> (Int32, Int32)? {
        let shown = texture(for: item)
        if shown.isFull, let texture = OpaquePointer(bitPattern: Int(bitPattern: shown.bits)) {
            return (tailscode_texture_width(texture), tailscode_texture_height(texture))
        }
        if let known = item.dimensions() { return known }
        guard shown.bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: shown.bits)) else {
            return nil
        }
        return (tailscode_texture_width(texture), tailscode_texture_height(texture))
    }

    private func render() {
        renders += 1
        let item = currentItem
        gtk_label_set_text(op(titleLabel), item.name)
        Tip.set(titleLabel, item.tooltip())
        let paging = pager.canPage
        gtk_widget_set_visible(previousButton, paging ? 1 : 0)
        gtk_widget_set_visible(nextButton, paging ? 1 : 0)
        refreshActions()
        refreshStrip()
        Gtk.removeChildren(of: holder)

        let shown = texture(for: item)
        guard shown.bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: shown.bits)) else {
            refreshSubline(size: nil)
            gtk_widget_set_hexpand(holder, 1)
            let words = item.isGone() ? ViewerWords.missing : Localized.text("Loading…")
            let loading = Gtk.label(words, css: "viewer-loading", selectable: false)
            gtk_widget_set_hexpand(loading, 1)
            gtk_widget_set_vexpand(loading, 1)
            gtk_label_set_xalign(op(loading), Float(0.5))
            gtk_box_append(ptr(holder), loading)
            if !item.isGone() { item.fetch() }
            reportState(texture: nil, size: nil, full: false)
            return
        }

        let size = pixelSize(of: item) ?? (tailscode_texture_width(texture), tailscode_texture_height(texture))
        refreshSubline(size: size)
        gtk_button_set_label(ptr(zoomButton), zoom.buttonWord)

        let picture = tailscode_picture_for_texture(texture)!
        if zoom.isFit {
            gtk_picture_set_content_fit(op(picture), GTK_CONTENT_FIT_CONTAIN)
            gtk_widget_set_hexpand(picture, 1)
            gtk_widget_set_vexpand(picture, 1)
            gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_NEVER)
        } else {
            let scale = zoom.scale(fit: fitScale)
            gtk_picture_set_content_fit(op(picture), GTK_CONTENT_FIT_FILL)
            gtk_widget_set_size_request(
                picture, Int32((Double(size.0) * scale).rounded()), Int32((Double(size.1) * scale).rounded()))
            gtk_widget_set_halign(picture, GTK_ALIGN_CENTER)
            gtk_widget_set_valign(picture, GTK_ALIGN_CENTER)
            gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_AUTOMATIC, GTK_POLICY_AUTOMATIC)
        }
        Gtk.onRelease(picture) { [weak self] in
            Gtk.onMain { [weak self] in self?.pictureClicked() }
        }
        gtk_box_append(ptr(holder), picture)
        if !shown.isFull { requestFull(item) }
        readAhead()
        reportState(texture: (tailscode_texture_width(texture), tailscode_texture_height(texture)), size: size, full: shown.isFull)
    }

    private func refreshStrip() {
        let holds = "\(items.count) \(items.first?.key ?? "") \(items.last?.key ?? "")"
        strip.show(count: items.count, index: pager.index, settled: holds != shownStrip)
        shownStrip = holds
    }

    /// The pages beside this one, asked for and decoded before anybody turns to them.
    private func readAhead() {
        guard layer.isUp else { return }
        for at in ViewerFilmstrip.neighbours(count: items.count, index: pager.index) {
            let item = items[at]
            if item.small() == 0 { item.askSmall() }
            guard abs(at - pager.index) == 1, !item.isGone() else { continue }
            if item.texture() == 0 { item.fetch() } else { requestFull(item) }
        }
    }

    /// A drag moves a picture larger than the canvas about in it, and the wheel with Ctrl held zooms
    /// about the pointer.
    private func wireCanvas() {
        Gtk.onPointer(
            scroller, move: { [weak self] x, y in self?.pointer = (x, y) }, leave: { [weak self] in self?.pointer = nil })
        _ = Gtk.onScroll(scroller) { [weak self] notch in
            guard let self, Gtk.ctrlHeld(self.scroller) else { return false }
            self.zoomAbout(self.pointer, to: notch > 0 ? self.zoom.zoomedOut(fit: self.fitScale) : self.zoom.zoomedIn(fit: self.fitScale))
            return true
        }
        Gtk.onDragPan(
            scroller,
            begin: { [weak self] in
                guard let self, !self.zoom.isFit else { return false }
                self.panStart = self.scrolled
                return true
            },
            moved: { [weak self] dx, dy in
                guard let self else { return }
                self.scroll(to: (self.panStart.x - dx, self.panStart.y - dy))
            })
    }

    private var pointer: (x: Double, y: Double)?
    private var panStart = (x: 0.0, y: 0.0)

    private var scrolled: (x: Double, y: Double) {
        (gtk_adjustment_get_value(gtk_scrolled_window_get_hadjustment(op(scroller))),
         gtk_adjustment_get_value(gtk_scrolled_window_get_vadjustment(op(scroller))))
    }

    private func scroll(to place: (x: Double, y: Double)) {
        gtk_adjustment_set_value(gtk_scrolled_window_get_hadjustment(op(scroller)), place.x)
        gtk_adjustment_set_value(gtk_scrolled_window_get_vadjustment(op(scroller)), place.y)
    }

    /// Changes the zoom with the point of the picture under `anchor` staying under it. The room the
    /// larger picture will need is told to the scroller now, so the place holds through its layout.
    private func zoomAbout(_ anchor: (x: Double, y: Double)?, to next: ViewerZoom) {
        let before = zoom.scale(fit: fitScale)
        let after = next.scale(fit: fitScale)
        let from = scrolled
        let wasFit = zoom.isFit
        zoom = next
        render()
        guard let anchor, !next.isFit, let size = pixelSize(of: currentItem), before > 0 else { return }
        let room = (x: Double(gtk_widget_get_width(scroller)), y: Double(gtk_widget_get_height(scroller)))
        let margin = Double(Self.canvasMargin)
        func place(_ pixels: Double, _ room: Double, _ at: Double, _ scrolled: Double) -> (value: Double, upper: Double) {
            let drawn = pixels * before
            let start = wasFit || drawn < room - 2 * margin ? (room - drawn) / 2 : margin - scrolled
            let share = min(1, max(0, (at - start) / max(1, drawn)))
            let upper = max(room, pixels * after + 2 * margin)
            return (min(max(0, margin + share * pixels * after - at), upper - room), upper)
        }
        let x = place(Double(size.0), room.x, anchor.x, from.x)
        let y = place(Double(size.1), room.y, anchor.y, from.y)
        gtk_adjustment_configure(
            gtk_scrolled_window_get_hadjustment(op(scroller)), x.value, 0, x.upper, room.x * 0.1, room.x * 0.9, room.x)
        gtk_adjustment_configure(
            gtk_scrolled_window_get_vadjustment(op(scroller)), y.value, 0, y.upper, room.y * 0.1, room.y * 0.9, room.y)
    }

    /// Two releases close together are a double-click, which is the zoom; one is nothing, so a
    /// press that lands to focus the canvas never zooms by accident.
    private func pictureClicked() {
        let now = Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
        defer { lastRelease = now }
        guard now - lastRelease < Self.doubleClick else { return }
        lastRelease = 0
        zoomAbout(pointer, to: zoom.toggled)
    }

    private static let doubleClick: Double = 0.4

    /// The room a picture keeps from the toolbar and the other edges, so it is looked at rather
    /// than cropped by them.
    private static let canvasMargin: Int32 = 10

    private func refreshSubline(size: (Int32, Int32)?) {
        var parts: [String] = []
        let facts = currentItem.facts() ?? ""
        if album == nil || facts.isEmpty, let counter = pager.counter { parts.append(counter) }
        if let size, !facts.contains("\(size.0)×\(size.1)") { parts.append("\(size.0)×\(size.1)") }
        if let label = zoomLabel { parts.append(label) }
        if !facts.isEmpty { parts.append(facts) }
        if size != nil, currentItem.isGone() { parts.append(ViewerWords.gone) }
        let line = noticeText ?? parts.joined(separator: " · ")
        gtk_label_set_text(op(subLabel), line.isEmpty ? "\u{00A0}" : line)
    }

    private var zoomLabel: String? {
        switch zoom {
        case .fit: return nil
        case .scaled(let value): return zoom.isActual ? Localized.text("1:1") : "\(Int((value * 100).rounded()))%"
        }
    }

    private func refreshActions() {
        let actions = currentItem.actions()
        gtk_widget_set_visible(moreButton, actions.isEmpty ? 0 : 1)
        let popover = gtk_menu_button_get_popover(op(moreButton))
        if let popover { gtk_popover_popdown(popover) }
        menu.actions = actions
        let count = album == nil ? versionsHere().count : items.count
        gtk_widget_set_visible(versionsButton, count > 1 ? 1 : 0)
        gtk_button_set_label(ptr(versionsButton), ViewerWords.versions(count))
        if album == nil { Gtk.removeClass(versionsButton, "viewer-on") } else { Gtk.addClass(versionsButton, "viewer-on") }
        gtk_widget_set_visible(feedButton, currentItem.openFeed == nil ? 0 : 1)
    }

    /// What the "more" menu lists, read when it opens and set whenever the page changes.
    private final class ActionBox: @unchecked Sendable {
        var actions: [Action] = []
    }

    /// Decodes the page's original bytes off the main context and swaps them in when they land; the
    /// preview stays up until then.
    private func requestFull(_ item: Item) {
        let key = item.key
        guard !fulls.contains(where: { $0.key == key }), !decoding.contains(key), let data = item.original()
        else { return }
        decoding.insert(key)
        Task { [weak self] in
            let bits: UInt = data.withUnsafeBytes { buffer in
                guard let base = buffer.baseAddress,
                    let texture = tailscode_texture_from_bytes(base, gsize(buffer.count))
                else { return UInt(0) }
                return UInt(bitPattern: texture)
            }
            Gtk.onMain { [weak self] in
                self?.decoding.remove(key)
                guard bits != 0 else { return }
                guard let self, self.layer.isUp, self.items.contains(where: { $0.key == key })
                else {
                    if let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)) {
                        g_object_unref(UnsafeMutableRawPointer(texture))
                    }
                    return
                }
                self.keepFull(bits, for: key)
                if key == self.currentKey { self.render() }
            }
        }
    }

    /// Keeps a decoded page, and lets go of the ones that are neither the page nor beside it.
    private func keepFull(_ bits: UInt, for key: String) {
        fulls.append((key, bits))
        let near = Set(
            [pager.index, pager.index - 1, pager.index + 1].filter(items.indices.contains).map { items[$0].key })
        while fulls.count > Self.fullLimit, let at = fulls.firstIndex(where: { !near.contains($0.key) }) {
            Self.unref(fulls.remove(at: at).bits)
        }
    }

    private func dropFulls() {
        fulls.forEach { Self.unref($0.bits) }
        fulls = []
    }

    private static func unref(_ bits: UInt) {
        guard let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)) else { return }
        g_object_unref(UnsafeMutableRawPointer(texture))
    }

    /// Says one thing under the file's name for a few seconds. A confirmation is shown where the
    /// person is looking rather than in the conversation behind the scrim.
    private func say(_ text: String) {
        tell(text)
        notice(text)
    }

    /// The same for something the surface under it has to say while the viewer covers it.
    func tell(_ text: String) {
        guard text != noticeText else { return }
        let ends = Date().addingTimeInterval(4)
        noticeEnds = ends
        noticeText = text
        refreshSubline(size: pixelSize(of: currentItem))
        Gtk.after(4000) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.noticeEnds == ends else { return }
                self.noticeEnds = nil
                self.noticeText = nil
                self.refreshSubline(size: self.pixelSize(of: self.currentItem))
            }
        }
    }

    private func copy() {
        guard let data = currentItem.original() else {
            say(PictureDesk.stillLoading)
            return
        }
        say(PictureDesk.copy(data))
    }

    private func save() {
        let item = currentItem
        guard let data = item.original() else {
            say(PictureDesk.stillLoading)
            return
        }
        say(PictureDesk.save(data, named: item.name))
    }

    /// A key while the viewer is the topmost sheet. Esc and Ctrl+W close it and Tab stays inside it
    /// (the layer's rules); the rest are the viewer's own. Anything it does not claim goes on to
    /// what inside the sheet has focus, and no further — never to the Studio under it.
    func handleKey(keyval: UInt32, state mask: UInt32) -> Bool {
        layer.route(keyval: keyval, state: mask) { chord, keyval in
            if keyval == Keymap.escape {
                perform(.close)
                return true
            }
            let command = ViewerCommand.command(
                for: chord, buttonHasFocus: Gtk.focusIsButton(in: layer.windowWidget))
            guard let command else { return false }
            perform(command)
            return true
        }
    }

    /// What a harness reads: where the viewer is and what it is showing.
    var summary: String {
        let item = items.isEmpty ? "-" : currentKey
        return
            "state=\(layer.state) depth=\(layer.depth) item=\(item) page=\(pager.index + 1)/\(pager.count) zoom=\(zoom) full=\(fulls.contains { $0.key == item }) versions=\(album != nil) frame=\(Int(layer.frame.x)),\(Int(layer.frame.y)) \(Int(layer.frame.width))x\(Int(layer.frame.height)) progress=\(String(format: "%.2f", layer.progress)) scrim=\(String(format: "%.2f", layer.scrimOpacity)) renders=\(renders)"
    }

    private func reportState(texture: (Int32, Int32)?, size: (Int32, Int32)?, full: Bool) {
        guard driving else { return }
        let shown = texture.map { "\($0.0)x\($0.1)" } ?? "-"
        let original = size.map { "\($0.0)x\($0.1)" } ?? "-"
        FileHandle.standardOutput.write(
            Data(
                "GALLERY key=\(currentKey) tex=\(shown) orig=\(original) full=\(full ? 1 : 0) zoom=\(zoom.isFit ? 0 : 1) depth=\(layer.depth)\n"
                    .utf8))
    }

    var sheetLayer: SheetLayer { layer }

    var pagerState: ViewerPager { pager }

    var sheetWidget: UnsafeMutablePointer<GtkWidget> { layer.sheetWidget }

    func page(to key: String) {
        guard let index = items.firstIndex(where: { $0.key == key }) else { return }
        pager = ViewerPager(count: items.count, index: index)
        turned()
    }

    /// Holds the sheet part of the way home, with the page's picture in the air, for a harness
    /// that photographs the way back.
    func stagedLeave(at presence: Double) {
        flight.leave(with: flightPicture)
        layer.hold(at: presence, leaving: true)
    }

    var flightSummary: String { flight.summary }

    var flightReading: (frame: PictureFlight.Rect, origin: PictureFlight.Rect, stage: PictureFlight.Rect, opening: Bool)? {
        flight.reading
    }
}
