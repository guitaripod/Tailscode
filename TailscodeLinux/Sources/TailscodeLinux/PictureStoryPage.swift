import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A turn's pictures as a story (`PictureStory`): the newest scene first, its words beside the picture that
/// shows where it ended up, the way there small around it. `PictureStoryLayout` says where everything
/// stands; only what is near the screen is built.
///
/// The words arrive while the page is being read. What is under the reader's eyes stays where it is.
final class PictureStoryPage: @unchecked Sendable {
    typealias Widget = UnsafeMutablePointer<GtkWidget>

    let widget = gtk_scrolled_window_new()!
    var onPress: ((SeenPicture) -> Void)?
    /// A picture is wanted, and whether it leads a scene and so is drawn large.
    var onWant: ((SeenPicture, Bool) -> Void)?

    private let fixed = gtk_fixed_new()!
    private let tiles: PictureTiles
    private var feed: PictureFeed?
    private var pictures: [SeenPicture] = []
    private var dates: [Date] = []
    private(set) var story: PictureStory?
    private(set) var page = PictureStoryLayout(
        story: .empty, dates: [], width: 0, shape: { _ in nil }, measure: { _, _, _ in 0 })
    private var opened: Set<Int> = []
    private var built: [String: Built] = [:]
    private var rulers: [PictureStoryLayout.Text: Widget] = [:]
    private var width = 0.0
    private var isRelayDue = false

    private static let margin = 24.0
    private static let top = 12.0
    private static let bottom = 32.0
    private static let widest = 1_240.0

    private struct Built {
        let widget: Widget
        let item: PictureStoryLayout.Item
        var tile: Tile?
    }

    init(tiles: PictureTiles) {
        self.tiles = tiles
        gtk_scrolled_window_set_policy(op(widget), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        gtk_widget_set_focusable(widget, 1)
        Gtk.addClass(widget, "viewer-canvas")
        gtk_widget_set_halign(fixed, GTK_ALIGN_CENTER)
        gtk_scrolled_window_set_child(op(widget), fixed)
        Gtk.connect(UnsafeMutableRawPointer(adjustment), "value-changed") { [weak self] in self?.reveal() }
    }

    deinit { for ruler in rulers.values { g_object_unref(UnsafeMutableRawPointer(ruler)) } }

    private var adjustment: UnsafeMutablePointer<GtkAdjustment> { gtk_scrolled_window_get_vadjustment(op(widget)) }

    func show(_ next: PictureStory, of feed: PictureFeed) {
        guard self.feed != feed || story != next else { return }
        if self.feed != feed {
            self.feed = feed
            pictures = feed.pictures
            dates = feed.sections.flatMap { section in section.pictures.map { _ in section.at } }
        }
        let isRetold = story != nil && story?.scenes != next.scenes
        story = next
        place()
        if isRetold { fade() }
    }

    /// The room the sheet gives the page, said each time it changes.
    func measured(_ whole: Double) {
        let next = min(whole - 2 * Self.margin, Self.widest)
        guard next > 40, next != width else { return }
        width = next
        place()
    }

    func scrollToTop() { gtk_adjustment_set_value(adjustment, 0) }

    func scroll(by distance: Double) {
        gtk_adjustment_set_value(adjustment, gtk_adjustment_get_value(adjustment) + distance)
    }

    /// Lays the page out again, and holds the first picture on screen where it stands.
    private func place() {
        guard let story, width > 0 else { return }
        let seen = gtk_adjustment_get_value(adjustment)
        let held = seen > 40 ? page.items.first { $0.picture != nil && $0.y + Self.top >= seen } : nil
        page = PictureStoryLayout(
            story: story, dates: dates, width: width, opened: opened, shape: { [unowned self] in shape(of: $0) },
            isGone: { [unowned self] in isGone($0) }, measure: { [unowned self] in height(of: $0, $1, $2) })
        let height = page.height + Self.top + Self.bottom
        gtk_widget_set_size_request(fixed, Int32(width), Int32(height))
        if let held, let now = page.items.first(where: { $0.picture == held.picture }), now.y != held.y {
            gtk_adjustment_configure(
                adjustment, seen + now.y - held.y, 0, max(height, gtk_adjustment_get_page_size(adjustment)),
                gtk_adjustment_get_step_increment(adjustment), gtk_adjustment_get_page_increment(adjustment),
                gtk_adjustment_get_page_size(adjustment))
        }
        reveal()
    }

    private func fade() {
        Gtk.removeClass(fixed, "story-told")
        Gtk.after(1) { [weak self] in Gtk.onMain { [weak self] in self.map { Gtk.addClass($0.fixed, "story-told") } } }
    }

    private func height(of text: PictureStoryLayout.Text, _ words: String, _ width: Double) -> Double {
        let ruler = rulers[text] ?? {
            let made = Self.label("", text)
            g_object_ref_sink(UnsafeMutableRawPointer(made))
            rulers[text] = made
            return made
        }()
        gtk_label_set_text(op(ruler), words)
        var natural: Int32 = 0
        gtk_widget_measure(ruler, GTK_ORIENTATION_VERTICAL, Int32(width), nil, &natural, nil, nil)
        return Double(natural)
    }

    private static func label(_ words: String, _ text: PictureStoryLayout.Text) -> Widget {
        let label = Gtk.label(words, css: "story-\(text)", wrap: text.lines > 1, selectable: false)
        gtk_label_set_xalign(op(label), 0)
        gtk_label_set_yalign(op(label), 0)
        if text.lines > 1 { gtk_label_set_lines(op(label), Int32(text.lines)) }
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
        return label
    }

    fileprivate static func texture(_ picture: SeenPicture, leads: Bool) -> UInt {
        let large = leads ? PictureStore.shared.texture(forKey: PictureSmall.leadKey(picture.file)) : 0
        return large != 0 ? large : PictureSmall.texture(picture.file, rows: picture.rows)
    }

    private func shape(of index: Int) -> Double? {
        guard pictures.indices.contains(index) else { return nil }
        let bits = Self.texture(pictures[index], leads: true)
        guard bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)) else { return nil }
        return Double(tailscode_texture_width(texture)) / Double(max(1, tailscode_texture_height(texture)))
    }

    private func isGone(_ index: Int) -> Bool {
        guard pictures.indices.contains(index) else { return true }
        return Self.isGone(pictures[index]) && shape(of: index) == nil
    }

    fileprivate static func isGone(_ picture: SeenPicture) -> Bool {
        PictureStore.shared.isGone(PictureSmall.key(picture.file))
            || PictureStore.shared.isGone(PictureSmall.leadKey(picture.file))
    }

    /// Builds what is near the screen, and takes away what is not. A widget whose item is what it was
    /// is only moved.
    func reveal() {
        guard width > 0 else { return }
        let seen = gtk_adjustment_get_value(adjustment)
        let tall = max(gtk_adjustment_get_page_size(adjustment), 400)
        var near: Set<String> = []
        for item in page.items(from: seen - tall * 0.5 - Self.top, to: seen + tall * 1.5 - Self.top) {
            near.insert(item.id)
            if let held = built[item.id], held.item.kind == item.kind, held.item.width == item.width,
                held.item.height == item.height, held.tile?.isPaired == held.tile.map({ _ in isPaired(item.scene) })
            {
                if held.item != item {
                    gtk_fixed_move(ptr(fixed), held.widget, item.x, item.y + Self.top)
                    built[item.id] = Built(widget: held.widget, item: item, tile: held.tile)
                }
                wear(held.widget, item)
                continue
            }
            remove(item.id)
            let made = make(item)
            gtk_widget_set_size_request(made.widget, Int32(item.width), Int32(item.height))
            gtk_fixed_put(ptr(fixed), made.widget, item.x, item.y + Self.top)
            built[item.id] = made
            wear(made.widget, item)
        }
        for id in built.keys where !near.contains(id) { remove(id) }
    }

    private func remove(_ id: String) {
        guard let held = built.removeValue(forKey: id) else { return }
        gtk_fixed_remove(ptr(fixed), held.widget)
    }

    /// The line that says who is reading stands back until they have.
    private func wear(_ widget: Widget, _ item: PictureStoryLayout.Item) {
        guard case .text(.byline, _) = item.kind else { return }
        gtk_widget_set_opacity(widget, story?.isWriting == true ? 0.55 : 1)
    }

    private func isPaired(_ scene: Int) -> Bool {
        page.items.contains { if $0.scene == scene, case .before = $0.kind { true } else { false } }
    }

    private func make(_ item: PictureStoryLayout.Item) -> Built {
        switch item.kind {
        case .text(let text, let words):
            return Built(widget: Self.label(words, text), item: item, tile: nil)
        case .fewer:
            let button = Gtk.button(PictureStoryWords.fewer, css: ["flat", "story-fold"]) { [weak self] in
                Gtk.onMain { [weak self] in self?.toggle(item.scene) }
            }
            return Built(widget: button, item: item, tile: nil)
        case .lead(let index), .before(let index), .tile(let index), .more(_, let index):
            let tile = Tile(pictures[index], item: item, isPaired: isPaired(item.scene), page: self)
            return Built(widget: tile.widget, item: item, tile: tile)
        }
    }

    func toggle(_ scene: Int) {
        if opened.remove(scene) == nil { opened.insert(scene) }
        place()
        fade()
    }

    func landed(_ key: String) {
        var isShaping = false
        for held in built.values {
            guard let tile = held.tile, tile.answers(to: key) else { continue }
            tile.draw()
            if tile.isLarge || Self.isGone(tile.picture) { isShaping = true }
        }
        guard isShaping, !isRelayDue else { return }
        isRelayDue = true
        Gtk.after(60) { [weak self] in
            Gtk.onMain { [weak self] in
                self?.isRelayDue = false
                self?.place()
            }
        }
    }

    /// What a harness reads: the scenes, who wrote them, what is folded and how much is built.
    var summary: String {
        let folded = page.items.filter { if case .more = $0.kind { true } else { false } }
        let pairs = page.items.filter { if case .before = $0.kind { true } else { false } }
        return
            "scenes=\(story?.scenes.count ?? 0) by=\(story?.byline ?? "-") writing=\(story?.isWriting == true) folded=\(folded.count) pairs=\(pairs.count) height=\(Int(page.height)) built=\(built.count) title=\(story?.title ?? "-")"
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
    /// A picture of a story: a scene's own at its own shape, or a small square of the way there. The last
    /// square of a folded scene counts what is behind it.
    fileprivate final class Tile: @unchecked Sendable {
        let widget = gtk_button_new()!
        let picture: SeenPicture
        let isPaired: Bool
        private let item: PictureStoryLayout.Item
        private weak var page: PictureStoryPage?

        init(_ picture: SeenPicture, item: PictureStoryLayout.Item, isPaired: Bool, page: PictureStoryPage) {
            self.picture = picture
            self.item = item
            self.isPaired = isPaired
            self.page = page
            Gtk.addClass(widget, "flat")
            Gtk.addClass(widget, "feed-tile")
            if picture.isShown, case .tile = item.kind { Gtk.addClass(widget, "feed-tile-shown") }
            gtk_widget_set_overflow(widget, GTK_OVERFLOW_HIDDEN)
            var words = "\(picture.name)\n\(picture.story)"
            if case .more(let count, _) = item.kind { words = PictureStoryWords.spokenMore(count) }
            Tip.set(widget, words)
            tailscode_set_accessible_label(widget, words.replacingOccurrences(of: "\n", with: ", "))
            Gtk.connect(UnsafeMutableRawPointer(widget), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in self?.press() }
            }
            draw()
        }

        private func press() {
            if case .more = item.kind { page?.toggle(item.scene) } else { page?.onPress?(picture) }
        }

        var isLarge: Bool {
            switch item.kind {
            case .lead, .before: true
            default: false
            }
        }

        func answers(to key: String) -> Bool {
            key == PictureSmall.key(picture.file) || key == PictureSmall.leadKey(picture.file)
                || key == PictureAlbum.key(of: picture)
        }

        func draw() {
            let wide = Int32(item.width), tall = Int32(item.height)
            let bits = PictureStoryPage.texture(picture, leads: isLarge)
            let key = isLarge ? PictureSmall.leadKey(picture.file) : PictureSmall.key(picture.file)
            if PictureStore.shared.texture(forKey: key) == 0, !PictureStoryPage.isGone(picture) {
                page?.onWant?(picture, isLarge)
            }
            let stacked = gtk_overlay_new()!
            if bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)),
                let drawn = tailscode_picture_for_texture_sized(texture, wide, tall)
            {
                gtk_picture_set_content_fit(op(drawn), GTK_CONTENT_FIT_COVER)
                gtk_widget_set_size_request(drawn, wide, tall)
                if case .more = item.kind {} else { page?.tiles.stand(drawn, for: PictureAlbum.key(of: picture), fitted: false) }
                gtk_overlay_set_child(op(stacked), drawn)
            } else {
                gtk_overlay_set_child(op(stacked), waiting(wide, tall))
            }
            switch item.kind {
            case .more(let count, _):
                let veil = Gtk.label(PictureStoryWords.more(count), css: "story-more", selectable: false)
                gtk_label_set_xalign(op(veil), 0.5)
                lay(veil, over: stacked)
            case .before: chip(PictureStoryWords.before, over: stacked)
            case .lead: if isPaired { chip(PictureStoryWords.after, over: stacked) }
            case .tile, .text, .fewer: break
            }
            gtk_button_set_child(ptr(widget), stacked)
        }

        private func waiting(_ wide: Int32, _ tall: Int32) -> Widget {
            let waiting = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.addClass(waiting, "feed-tile-waiting")
            gtk_widget_set_size_request(waiting, wide, tall)
            guard PictureStoryPage.isGone(picture) else { return waiting }
            let words = Gtk.label(ViewerWords.missing, css: "viewer-sub", wrap: true, selectable: false)
            gtk_label_set_justify(op(words), GTK_JUSTIFY_CENTER)
            gtk_label_set_max_width_chars(op(words), 14)
            gtk_widget_set_vexpand(words, 1)
            gtk_widget_set_halign(words, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(waiting), words)
            return waiting
        }

        private func chip(_ words: String, over stacked: Widget) {
            let chip = Gtk.label(words, css: "feed-tile-version", selectable: false)
            gtk_widget_set_halign(chip, GTK_ALIGN_START)
            gtk_widget_set_valign(chip, GTK_ALIGN_END)
            lay(chip, over: stacked)
        }

        private func lay(_ over: Widget, over stacked: Widget) {
            gtk_widget_set_can_target(over, 0)
            gtk_overlay_add_overlay(op(stacked), over)
        }
    }
}
