import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A turn's pictures as a story (`PictureStory`): the newest scene first, its words beside the picture that
/// shows where it ended up, the way there small around it. `PictureStoryLayout` says where everything
/// stands; only what is near the screen is built.
///
/// The page is whole before a model has said a word: the code's own scenes stand under the agent's words,
/// the head keeps the room of what is being written, and the words that are about to change breathe. When
/// they come, each fades into the one it takes the place of and nothing else is drawn again. What is under
/// the reader's eyes stays where it is, and what has to move glides there.
final class PictureStoryPage: @unchecked Sendable {
    typealias Widget = UnsafeMutablePointer<GtkWidget>

    let widget = gtk_scrolled_window_new()!
    var onPress: ((SeenPicture) -> Void)?
    /// A picture is wanted, and whether it leads a scene and so is drawn large.
    var onWant: ((SeenPicture, Bool) -> Void)?
    /// The reader has stopped near another part of the turn.
    var onNear: (() -> Void)?
    /// The pictures of the scenes that are on screen or a screen further, by their places in the turn.
    private(set) var near: ClosedRange<Int>?
    private var isResting = false

    private let fixed = gtk_fixed_new()!
    private let tiles: PictureTiles
    private var feed: PictureFeed?
    private var pictures: [SeenPicture] = []
    private var dates: [Date] = []
    private(set) var story: PictureStory?
    private(set) var page = PictureStoryLayout(
        story: .empty, dates: [], width: 0, shape: { _ in nil }, measure: { _, _, _ in 0 })
    private var opened: Set<Int> = []
    /// The shape of each picture that is drawn again and again, from the first of it that was seen.
    private var shapes: [String: Double] = [:]
    private var built: [String: Piece] = [:]
    private var rulers: [PictureStoryLayout.Text: Widget] = [:]
    private var heights: [Ruled: Double] = [:]
    private var width = 0.0
    private var landing: Set<String> = []
    /// The pictures on their way and when each was asked for, and every one asked for since its place was built.
    private var asking: [String: TimeInterval] = [:]
    private var tried: Set<String> = []
    private var isAsking = false
    /// The pictures this page has drawn, which the graphics card holds already.
    private var carried: Set<UInt> = []
    /// What is left of this step's pixels, and the pieces that wait for the next one's.
    private var allowance = PictureStoryPage.step
    private var queued: [String] = []
    private var isStepping = false
    private var glide: Glide?
    private lazy var breath = RepeatingMotion { [weak self] in self?.breathe() }
    private var breathed = -1

    private static let margin = 24.0
    private static let top = 12.0
    private static let bottom = 32.0
    private static let widest = 1_240.0
    /// How many pictures are asked for at a time. A page flown over would otherwise leave hundreds behind it
    /// in the queue, before the ones the reader stopped at.
    private static let abreast = 8
    /// The new pixels a step hands the graphics card, about one leading picture's. A screenful handed over
    /// at once held the frame for 30 to 140 ms.
    private static let step = 1_000_000
    /// How many screens below what is seen the reader counts as near.
    private static let ahead = 1.0

    /// A text as it was measured.
    private struct Ruled: Hashable {
        let text: PictureStoryLayout.Text
        let words: String
        let width: Int32
    }

    init(tiles: PictureTiles) {
        self.tiles = tiles
        gtk_scrolled_window_set_policy(op(widget), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        gtk_widget_set_focusable(widget, 1)
        Gtk.addClass(widget, "viewer-canvas")
        gtk_widget_set_halign(fixed, GTK_ALIGN_CENTER)
        let viewport = gtk_viewport_new(nil, nil)!
        gtk_viewport_set_scroll_to_focus(op(viewport), 0)
        gtk_viewport_set_child(op(viewport), fixed)
        gtk_scrolled_window_set_child(op(widget), viewport)
        Gtk.connect(UnsafeMutableRawPointer(adjustment), "value-changed") { [weak self] in self?.reveal() }
        RepeatingMotion.watch(fixed) { [weak self] in Gtk.onMain { [weak self] in self?.settleBreath() } }
    }

    deinit { for ruler in rulers.values { g_object_unref(UnsafeMutableRawPointer(ruler)) } }

    private var adjustment: UnsafeMutablePointer<GtkAdjustment> { gtk_scrolled_window_get_vadjustment(op(widget)) }

    /// Takes up a turn, before its story is asked for: only the newest pictures count as near at first.
    func open(_ feed: PictureFeed) {
        guard self.feed != feed else { return }
        if self.feed?.turn != feed.turn { near = max(0, feed.count - 1)...max(0, feed.count - 1) }
        self.feed = feed
        pictures = feed.pictures
        dates = feed.sections.flatMap { section in section.pictures.map { _ in section.at } }
        story = nil
    }

    func show(_ next: PictureStory) {
        guard story != next else { return }
        story = next
        place()
        settleBreath()
    }

    /// The room the sheet gives the page, said each time it changes.
    func measured(_ whole: Double) {
        let next = min(whole - 2 * Self.margin, Self.widest)
        guard next > 40, next != width else { return }
        width = next
        heights = [:]
        place(gliding: false)
        settleBreath()
    }

    func scrollToTop() { gtk_adjustment_set_value(adjustment, 0) }

    func scroll(by distance: Double) {
        gtk_adjustment_set_value(adjustment, gtk_adjustment_get_value(adjustment) + distance)
    }

    /// Lays the page out again, and holds the first picture on screen where it stands. What else is on
    /// screen and stands somewhere else now glides there from where it was seen.
    private func place(gliding: Bool = true) {
        guard let story, width > 0 else { return }
        let seen = gtk_adjustment_get_value(adjustment)
        let held = seen > 40 ? page.items.first { $0.picture != nil && $0.y + Self.top >= seen } : nil
        page = PictureStoryLayout(
            story: story, dates: dates, width: width, opened: opened, shape: { [unowned self] in shape(of: $0) },
            isGone: { [unowned self] in isGone($0) }, holdsRoom: true,
            measure: { [unowned self] in height(of: $0, $1, $2) })
        let height = page.height + Self.top + Self.bottom
        gtk_widget_set_size_request(fixed, Int32(width), Int32(height))
        var shift = 0.0
        if let held, let now = page.items.first(where: { $0.picture == held.picture }), now.y != held.y {
            shift = now.y - held.y
            gtk_adjustment_configure(
                adjustment, seen + shift, 0, max(height, gtk_adjustment_get_page_size(adjustment)),
                gtk_adjustment_get_step_increment(adjustment), gtk_adjustment_get_page_increment(adjustment),
                gtk_adjustment_get_page_size(adjustment))
        }
        reveal(gliding: gliding, shift: shift)
    }

    private func height(of text: PictureStoryLayout.Text, _ words: String, _ width: Double) -> Double {
        let ruled = Ruled(text: text, words: words, width: Int32(width))
        if let known = heights[ruled] { return known }
        let ruler = rulers[text] ?? {
            let made = Piece.label("", text)
            g_object_ref_sink(UnsafeMutableRawPointer(made))
            rulers[text] = made
            return made
        }()
        gtk_label_set_text(op(ruler), words)
        var natural: Int32 = 0
        gtk_widget_measure(ruler, GTK_ORIENTATION_VERTICAL, ruled.width, nil, &natural, nil, nil)
        heights[ruled] = Double(natural)
        return Double(natural)
    }

    /// A picture's own shape, or until it is seen the one another version of it has.
    private func shape(of index: Int) -> Double? {
        guard pictures.indices.contains(index) else { return nil }
        let series = pictures[index].series
        if let own = ownShape(of: index) {
            if shapes[series] == nil { shapes[series] = own }
            return own
        }
        return shapes[series]
    }

    private func ownShape(of index: Int) -> Double? {
        let picture = pictures[index]
        let store = PictureStore.shared
        return store.shape(forKey: PictureSmall.key(picture.file)) ?? store.shape(forKey: PictureSmall.leadKey(picture.file))
            ?? picture.rows.lazy.compactMap { store.shape(forKey: $0) }.first
    }

    private func isGone(_ index: Int) -> Bool {
        guard pictures.indices.contains(index) else { return true }
        return PictureSmall.isGone(pictures[index].file) && ownShape(of: index) == nil
    }

    /// Builds what is near the screen, and takes away what is not.
    ///
    /// - Parameter shift: how far the page was scrolled under the reader to hold its place.
    func reveal(gliding: Bool = false, shift: Double = 0) {
        guard width > 0, story != nil else { return }
        let seen = gtk_adjustment_get_value(adjustment)
        let tall = max(gtk_adjustment_get_page_size(adjustment), 400)
        var near: Set<String> = []
        var moved: [Piece] = []
        for item in page.items(from: seen - tall * 0.5 - Self.top, to: seen + tall * 1.5 - Self.top) {
            near.insert(item.id)
            let isPaired = page.paired.contains(item.scene)
            if let held = built[item.id], held.take(item, isPaired: isPaired) {
                let (x, y) = (item.x, item.y + Self.top)
                guard held.to != (x, y) || shift != 0 else { continue }
                held.from = (held.at.x, held.at.y + shift)
                held.to = (x, y)
                moved.append(held)
                continue
            }
            stand(item, isPaired: isPaired)
        }
        for (id, piece) in built where !near.contains(id) {
            gtk_fixed_remove(ptr(fixed), piece.widget)
            built[id] = nil
            if let key = piece.key { tried.remove(key) }
        }
        settle(moved, gliding: gliding)
        rest()
    }

    /// Says what the reader is near once the page has held still, so what is flown past is no one's work.
    private func rest() {
        guard !isResting else { return }
        isResting = true
        let was = gtk_adjustment_get_value(adjustment)
        Gtk.after(160) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.isResting = false
                guard abs(gtk_adjustment_get_value(self.adjustment) - was) < 40 else { return self.rest() }
                let edge = was + gtk_adjustment_get_page_size(self.adjustment) * (1 + Self.ahead) - Self.top
                let scenes = self.page.items(from: was - Self.top, to: edge).lazy.map(\.scene).filter { $0 >= 0 }
                guard let first = scenes.min(), let last = scenes.max() else { return }
                let to = self.story?.scenes.first { $0.id == last }?.to ?? last
                guard self.near != first...to else { return }
                self.near = first...to
                self.onNear?()
            }
        }
    }

    /// Puts a piece on the page in the place of whatever stood under its name, which fades out under it.
    private func stand(_ item: PictureStoryLayout.Item, isPaired: Bool) {
        let made = Piece(item, picture: item.picture.map { pictures[$0] }, isPaired: isPaired, page: self)
        made.at = (item.x, item.y + Self.top)
        made.to = made.at
        let before = built.updateValue(made, forKey: item.id)
        gtk_fixed_put(ptr(fixed), made.widget, made.at.x, made.at.y)
        guard let before else { return }
        made.arrive()
        before.leave(fixed)
    }

    /// Moves pieces to where they stand now: along the frame clock from where they were seen, or at once.
    private func settle(_ moved: [Piece], gliding: Bool) {
        guard !moved.isEmpty else { return }
        guard gliding, RepeatingMotion.allowed, gtk_widget_get_mapped(fixed) != 0 else {
            for piece in moved { piece.move(to: piece.to, in: fixed) }
            return
        }
        for piece in moved { piece.move(to: piece.from, in: fixed) }
        let going = (glide?.pieces ?? []).filter { piece in !moved.contains { $0 === piece } }
        for piece in going { piece.from = piece.at }
        glide = Glide(pieces: going + moved, on: fixed)
    }

    /// Asks for the pictures that are missing, the ones on screen first, a few at a time.
    fileprivate func askMore(after wait: UInt32 = 4) {
        guard !isAsking else { return }
        isAsking = true
        Gtk.after(wait) { [weak self] in
            Gtk.onMain { [weak self] in
                self?.isAsking = false
                self?.askNearest()
            }
        }
    }

    private func askNearest() {
        let now = ProcessInfo.processInfo.systemUptime
        asking = asking.filter { PictureStore.shared.isComing($0.key) || now - $0.value < 0.3 }
        let top = gtk_adjustment_get_value(adjustment)
        let middle = top + gtk_adjustment_get_page_size(adjustment) / 2
        let missing = built.values.filter { piece in piece.isMissing && piece.key.map { !tried.contains($0) } == true }
            .sorted { abs($0.middle - middle) < abs($1.middle - middle) }
        for piece in missing.prefix(max(0, Self.abreast - asking.count)) {
            guard let key = piece.key, let picture = piece.picture, tried.insert(key).inserted else { continue }
            asking[key] = now
            onWant?(picture, piece.isLarge)
        }
        if missing.count > asking.count || !asking.isEmpty { askMore(after: 400) }
    }

    fileprivate func stands(_ canvas: Widget, for picture: SeenPicture) {
        tiles.stand(canvas, for: PictureAlbum.key(of: picture), fitted: false)
    }

    fileprivate func press(_ item: PictureStoryLayout.Item, _ picture: SeenPicture?) {
        switch item.kind {
        case .more, .fewer: toggle(item.scene)
        default: picture.map { onPress?($0) }
        }
    }

    func toggle(_ scene: Int) {
        if opened.remove(scene) == nil { opened.insert(scene) }
        place()
    }

    /// Takes the pictures that came in since the last frame in together. One whose shape was not known is
    /// given its place first and then seen in it.
    func landed(_ key: String) {
        if asking.removeValue(forKey: key) != nil { askNearest() }
        guard built.values.contains(where: { $0.answers(to: key) }) else { return }
        landing.insert(key)
        guard landing.count == 1 else { return }
        Gtk.after(12) { [weak self] in Gtk.onMain { [weak self] in self?.takeLanded() } }
    }

    private func takeLanded() {
        let keys = landing
        landing = []
        func came() -> [Piece] { built.values.filter { piece in keys.contains { piece.answers(to: $0) } } }
        if came().contains(where: { $0.isLarge || $0.isGone }) { place() }
        for piece in came() { piece.draw() }
    }

    /// Whether a piece may draw a picture now. One that is new to the graphics card waits its turn, a few to
    /// a frame, so a screenful that lands together costs no frame.
    fileprivate func admits(_ texture: OpaquePointer, for piece: Piece) -> Bool {
        let bits = UInt(bitPattern: texture)
        guard !carried.contains(bits) else { return true }
        defer { takeStep() }
        guard allowance > 0 else {
            queued.append(piece.item.id)
            return false
        }
        allowance -= Int(tailscode_texture_width(texture)) * Int(tailscode_texture_height(texture))
        carried.insert(bits)
        return true
    }

    private func takeStep() {
        guard !isStepping else { return }
        isStepping = true
        Gtk.after(8) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                let waited = self.queued
                self.isStepping = false
                self.allowance = Self.step
                self.queued = []
                for id in waited { self.built[id]?.draw() }
            }
        }
    }

    /// Words that are about to change, and the room kept for them, breathe while a model writes. Where the
    /// desk asks for no motion they stand back and hold still.
    private func settleBreath() {
        guard story?.isWriting == true else {
            breath.lift()
            return wear(1)
        }
        guard !breath.isTurning else { return breathe(always: true) }
        breathed = -1
        if !breath.lay(on: fixed) { wear(0.6) }
    }

    private func breathe(always: Bool = false) {
        let turn = ProcessInfo.processInfo.systemUptime * 2 * .pi / 1.9
        let step = Int((0.5 + 0.5 * sin(turn)) * 24)
        guard always || step != breathed else { return }
        breathed = step
        wear(0.42 + 0.4 * Double(step) / 24)
    }

    private func wear(_ opacity: Double) {
        for piece in built.values {
            let waits = piece.isBlank || (story?.isWriting == true && isAwaited(piece.item))
            gtk_widget_set_opacity(piece.widget, waits ? opacity : 1)
        }
    }

    private func isAwaited(_ item: PictureStoryLayout.Item) -> Bool {
        guard case .text(let text, _) = item.kind else { return false }
        if text == .byline { return true }
        return text == .says && story?.scenes.first { $0.id == item.scene }.map { story?.isAwaited($0) == true } == true
    }

    /// What a harness reads: the scenes, who wrote them, what is folded and how much is built.
    var summary: String {
        let folded = page.items.filter { if case .more = $0.kind { true } else { false } }
        let drawn = built.values.filter(\.isDrawn).count
        return
            "scenes=\(story?.scenes.count ?? 0) named=\(story?.scenes.filter(\.isModelWritten).count ?? 0) by=\(story?.byline ?? "-") writing=\(story?.isWriting == true) breathing=\(breath.isTurning) folded=\(folded.count) pairs=\(page.paired.count) height=\(Int(page.height)) built=\(built.count) drawn=\(drawn) near=\(near.map { "\($0.lowerBound)-\($0.upperBound)" } ?? "-") title=\(story?.title ?? "-")"
    }

    /// Where each scene's pictures start, for a check that words arriving move none of them.
    var stands: [Int: Double] {
        Dictionary(page.items.filter { $0.picture != nil }.map { ($0.scene, $0.y) }, uniquingKeysWith: min)
    }

    /// Opens or folds the newest scene that has something folded, for a harness.
    func driverToggle() {
        let first = page.items.first { item in
            switch item.kind {
            case .more, .fewer: true
            default: false
            }
        }
        first.map { toggle($0.scene) }
    }
}

extension PictureStoryPage {
    /// Takes pieces from where they were seen to where they stand, on the page's frame clock.
    fileprivate final class Glide: @unchecked Sendable {
        let pieces: [Piece]
        private let began = ProcessInfo.processInfo.systemUptime
        private var motion: RepeatingMotion?
        private static let span = 0.26

        init(pieces: [Piece], on fixed: Widget) {
            self.pieces = pieces
            let motion = RepeatingMotion { [weak self] in self?.step(fixed) }
            self.motion = motion
            if !motion.lay(on: fixed) { finish(fixed) }
        }

        private func step(_ fixed: Widget) {
            let gone = (ProcessInfo.processInfo.systemUptime - began) / Self.span
            guard gone < 1 else { return finish(fixed) }
            let eased = 1 - pow(1 - gone, 3)
            for piece in pieces {
                piece.move(
                    to: (
                        piece.from.x + (piece.to.x - piece.from.x) * eased,
                        piece.from.y + (piece.to.y - piece.from.y) * eased
                    ), in: fixed)
            }
        }

        private func finish(_ fixed: Widget) {
            for piece in pieces { piece.move(to: piece.to, in: fixed) }
            motion?.lift()
        }
    }

    /// One thing on the page and the widget that shows it: words, the room of words being written, a
    /// picture at its own shape or a small square of the way there. The last square of a folded scene
    /// counts what is behind it.
    fileprivate final class Piece: @unchecked Sendable {
        let widget: Widget
        private(set) var item: PictureStoryLayout.Item
        var at = (x: 0.0, y: 0.0)
        var from = (x: 0.0, y: 0.0)
        var to = (x: 0.0, y: 0.0)

        let picture: SeenPicture?
        private weak var page: PictureStoryPage?
        private var canvas: PaintLayer?
        private var stacked: Widget?
        private var over: Widget?
        private var overWords: String?
        private var texture: OpaquePointer?

        init(_ item: PictureStoryLayout.Item, picture: SeenPicture?, isPaired: Bool, page: PictureStoryPage) {
            self.item = item
            self.picture = picture
            self.page = page
            switch item.kind {
            case .text(_, ""):
                widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
                Gtk.addClass(widget, "story-blank")
                tailscode_set_accessible_hidden(widget, 1)
            case .text(let text, let words): widget = Self.label(words, text)
            case .fewer: widget = Gtk.button(PictureStoryWords.fewer, css: ["flat", "story-fold"], onClick: {})
            case .lead, .before, .tile, .more: widget = gtk_button_new()!
            }
            gtk_widget_set_size_request(widget, Int32(item.width), Int32(item.height))
            if picture != nil { dress(isPaired: isPaired) }
            guard picture != nil || item.kind == .fewer else { return }
            Gtk.connect(UnsafeMutableRawPointer(widget), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.page?.press(self.item, self.picture)
                }
            }
        }

        deinit { if let texture { g_object_unref(UnsafeMutableRawPointer(texture)) } }

        static func label(_ words: String, _ text: PictureStoryLayout.Text) -> Widget {
            let label = Gtk.label(words, css: "story-\(text)", wrap: text.lines > 1, selectable: false)
            gtk_label_set_xalign(op(label), 0)
            gtk_label_set_yalign(op(label), 0)
            if text.lines > 1 { gtk_label_set_lines(op(label), Int32(text.lines)) }
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
            return label
        }

        var isBlank: Bool { if case .text(_, "") = item.kind { true } else { false } }
        var isDrawn: Bool { texture != nil }
        var isGone: Bool { picture.map { PictureSmall.isGone($0.file) } ?? false }

        /// What the picture it is meant to draw is filed under.
        var key: String? { picture.map { isLarge ? PictureSmall.leadKey($0.file) : PictureSmall.key($0.file) } }

        /// Whether that picture is not here and may still come.
        var isMissing: Bool {
            guard let picture, !isGone else { return false }
            let store = PictureStore.shared
            return isLarge
                ? !store.has(PictureSmall.leadKey(picture.file)) : PictureSmall.texture(picture.file, rows: picture.rows) == 0
        }

        var middle: Double { at.y + item.height / 2 }

        var isLarge: Bool {
            switch item.kind {
            case .lead, .before: true
            default: false
            }
        }

        /// Stands for an item that is laid out anew, unless it says something else now.
        func take(_ next: PictureStoryLayout.Item, isPaired: Bool) -> Bool {
            if case .text = next.kind, next.kind != item.kind { return false }
            let wasLarge = isLarge
            let isSized = next.width != item.width || next.height != item.height
            item = next
            if isSized {
                gtk_widget_set_size_request(widget, Int32(next.width), Int32(next.height))
                canvas?.redraw()
            }
            if picture != nil {
                mark(isPaired: isPaired)
                if isLarge, !wasLarge { draw() }
            }
            return true
        }

        func move(to place: (x: Double, y: Double), in fixed: Widget) {
            guard place != at else { return }
            at = place
            gtk_fixed_move(ptr(fixed), widget, place.x, place.y)
        }

        func arrive() { Gtk.addClass(widget, "story-arriving") }

        /// Fades out where it stands and is taken off the page once it cannot be seen.
        func leave(_ fixed: Widget) {
            guard RepeatingMotion.allowed else { return gtk_fixed_remove(ptr(fixed), widget) }
            gtk_widget_set_can_target(widget, 0)
            tailscode_set_accessible_hidden(widget, 1)
            Gtk.addClass(widget, "story-leaving")
            let leaving = Gtk.WeakWidget(widget)
            Gtk.after(200) {
                guard let widget = leaving.widget, let parent = gtk_widget_get_parent(widget) else { return }
                gtk_fixed_remove(ptr(parent), widget)
            }
        }

        func answers(to key: String) -> Bool {
            guard let picture else { return false }
            return key == PictureSmall.key(picture.file) || key == PictureSmall.leadKey(picture.file)
                || picture.rows.contains(key)
        }

        private func dress(isPaired: Bool) {
            guard let picture else { return }
            for name in ["flat", "feed-tile", "story-tile"] { Gtk.addClass(widget, name) }
            gtk_widget_set_overflow(widget, GTK_OVERFLOW_HIDDEN)
            var words = "\(picture.name)\n\(picture.story)"
            if case .more(let count, _) = item.kind { words = PictureStoryWords.spokenMore(count) }
            Tip.set(widget, words)
            tailscode_set_accessible_label(widget, words.replacingOccurrences(of: "\n", with: ", "))
            let canvas = PaintLayer()
            canvas.draw = { [weak self] snapshot, width, height in
                guard let texture = self?.texture else { return }
                let aspect = Double(tailscode_texture_width(texture)) / Double(max(1, tailscode_texture_height(texture)))
                let whole = PictureFlight.fill(
                    aspect: aspect, frame: PictureFlight.Rect(x: 0, y: 0, width: width, height: height))
                tailscode_snap_texture(snapshot.raw, texture, whole.x, whole.y, whole.width, whole.height)
            }
            self.canvas = canvas
            let stacked = gtk_overlay_new()!
            gtk_overlay_set_child(op(stacked), canvas.widget)
            gtk_button_set_child(ptr(widget), stacked)
            self.stacked = stacked
            if case .more = item.kind {} else { page?.stands(canvas.widget, for: picture) }
            mark(isPaired: isPaired)
            draw()
        }

        /// The word or the count that lies over the picture.
        private func mark(isPaired: Bool) {
            guard let picture, let stacked else { return }
            let isRinged = if case .tile = item.kind { picture.isShown } else { false }
            if isRinged { Gtk.addClass(widget, "feed-tile-shown") } else { Gtk.removeClass(widget, "feed-tile-shown") }
            let words: String? =
                switch item.kind {
                case .more(let count, _): PictureStoryWords.more(count)
                case .before: PictureStoryWords.before
                case .lead: isGone && !isDrawn ? ViewerWords.missing : isPaired ? PictureStoryWords.after : nil
                case .tile: isGone && !isDrawn ? ViewerWords.missing : nil
                case .text, .fewer: nil
                }
            guard words != overWords else { return }
            overWords = words
            if let over { gtk_overlay_remove_overlay(op(stacked), over) }
            over = nil
            guard let words else { return }
            let isWhole = if case .more = item.kind { true } else { words == ViewerWords.missing }
            let style = if case .more = item.kind { "story-more" } else { isWhole ? "viewer-sub" : "feed-tile-version" }
            let label = Gtk.label(words, css: style, wrap: isWhole, selectable: false)
            if isWhole {
                gtk_label_set_justify(op(label), GTK_JUSTIFY_CENTER)
                gtk_label_set_xalign(op(label), 0.5)
            } else {
                gtk_widget_set_halign(label, GTK_ALIGN_START)
                gtk_widget_set_valign(label, GTK_ALIGN_END)
            }
            gtk_widget_set_can_target(label, 0)
            gtk_overlay_add_overlay(op(stacked), label)
            over = label
        }

        /// Draws the best copy of the picture that is here and asks for the one it is meant to have. One
        /// that came while its place was being looked at fades in.
        func draw() {
            guard let picture, let canvas else { return }
            let store = PictureStore.shared
            let large = isLarge ? store.texture(forKey: PictureSmall.leadKey(picture.file)) : 0
            let bits = large != 0 ? large : PictureSmall.texture(picture.file, rows: picture.rows)
            if isMissing { page?.askMore() }
            guard let next = OpaquePointer(bitPattern: Int(bitPattern: bits)), next != texture,
                page?.admits(next, for: self) != false
            else {
                return mark(isPaired: page?.page.paired.contains(item.scene) == true)
            }
            g_object_ref(UnsafeMutableRawPointer(next))
            if let texture {
                g_object_unref(UnsafeMutableRawPointer(texture))
            } else if at != (0, 0) {
                Gtk.addClass(canvas.widget, "story-arriving")
            }
            texture = next
            canvas.redraw()
            mark(isPaired: page?.page.paired.contains(item.scene) == true)
        }
    }
}
