import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The videos of one turn as a strip of small squares (`VideoStrip`), so a turn that rendered ten
/// clips costs the height a turn's pictures do. Each tile is a first frame with a play mark, its
/// length, and its name under it. A press opens the clip on the viewer's sheet, a square being too
/// small to watch one in; the last tile counts the ones the row could not hold and opens them.
///
/// The tiles sit in a scroller that never scrolls its width, for the reason `PictureGalleryView`
/// gives, and are laid out again whenever the row's width changes.
enum VideoStripView {
    static func make(
        _ videos: [TranscriptRow.GalleryPicture], key: String, context: TranscriptContext
    ) -> UnsafeMutablePointer<GtkWidget> {
        let outer = gtk_overlay_new()!
        Gtk.addClass(outer, "picture-gallery")
        gtk_widget_set_hexpand(outer, 1)
        gtk_widget_set_vexpand(outer, 0)
        let fixed = gtk_fixed_new()!
        gtk_widget_set_halign(fixed, GTK_ALIGN_START)
        gtk_widget_set_valign(fixed, GTK_ALIGN_START)
        let clip = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(clip), GTK_POLICY_EXTERNAL, GTK_POLICY_NEVER)
        gtk_scrolled_window_set_propagate_natural_height(op(clip), 1)
        gtk_widget_set_can_focus(clip, 0)
        gtk_scrolled_window_set_child(op(clip), fixed)
        gtk_overlay_set_child(op(outer), clip)
        let watch = Gtk.widthWatch()
        gtk_overlay_add_overlay(op(outer), watch)
        let board = Board(videos, key: key, context: context, fixed: fixed)
        Gtk.onAreaResize(watch) { [board] width, _ in board.reflow(width) }
        board.reflow(Int32(ImagePreview.deskWidth))
        return outer
    }

    /// One strip, kept alive with its row: its videos, the tiles it has placed with the play marks they
    /// wear, which draw only while something holds them, and the arrangement it placed them in, so a resize that changes nothing costs nothing.
    private final class Board: @unchecked Sendable {
        private static let markSide = 36.0

        private let videos: [TranscriptRow.GalleryPicture]
        private let key: String
        private let context: TranscriptContext
        private let fixed: UnsafeMutablePointer<GtkWidget>
        private var placed: [UnsafeMutablePointer<GtkWidget>] = []
        private var marks: [MediaPlayMark] = []
        private var arrangement: PictureGalleryLayout.Arrangement = .empty
        private var width: Int32 = 0
        private var isOpen: Bool

        init(
            _ videos: [TranscriptRow.GalleryPicture], key: String, context: TranscriptContext,
            fixed: UnsafeMutablePointer<GtkWidget>
        ) {
            self.videos = videos
            self.key = key
            self.context = context
            self.fixed = fixed
            isOpen = context.isExpanded(key)
        }

        func reflow(_ available: Int32) {
            guard available > 1 else { return }
            width = available
            let room = Double(available)
            let next = VideoStrip.grid(
                count: videos.count,
                side: PictureGalleryLayout.side(metrics: TranscriptGaps.metrics, width: room),
                available: room, isOpen: isOpen
            ).snapped()
            guard next != arrangement || placed.isEmpty else { return }
            arrangement = next
            for widget in placed { gtk_widget_unparent(widget) }
            placed = []
            marks = []
            gtk_widget_set_size_request(
                fixed, Int32(next.width), Int32(VideoStrip.height(of: next).rounded(.up)))
            for tile in next.tiles {
                let hidden = tile.index == next.tiles.count - 1 ? next.hidden : 0
                let made = column(videos[tile.index], tile: tile, hidden: hidden)
                gtk_fixed_put(ptr(UnsafeMutableRawPointer(fixed)), made, tile.x, tile.y)
                placed.append(made)
            }
        }

        private func openAll() {
            isOpen = true
            context.onToggle?(key, true)
            reflow(width)
        }

        /// A tile and the name under it, no wider than the tile whatever the name is.
        private func column(
            _ video: TranscriptRow.GalleryPicture, tile: PictureGalleryLayout.Tile, hidden: Int
        ) -> UnsafeMutablePointer<GtkWidget> {
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
            gtk_widget_set_size_request(column, Int32(tile.width), -1)
            gtk_box_append(ptr(column), button(video, tile: tile, hidden: hidden))
            let label = Gtk.label(
                MediaTileReading.name(of: video.reference), css: "video-strip-name", selectable: false)
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_MIDDLE)
            gtk_label_set_width_chars(op(label), 1)
            gtk_label_set_max_width_chars(op(label), 1)
            gtk_widget_set_hexpand(label, 1)
            gtk_widget_set_halign(label, GTK_ALIGN_FILL)
            gtk_box_append(ptr(column), label)
            return column
        }

        private func button(
            _ video: TranscriptRow.GalleryPicture, tile: PictureGalleryLayout.Tile, hidden: Int
        ) -> UnsafeMutablePointer<GtkWidget> {
            let deck = MediaDeck.shared
            let state = deck.state(video.key, url: video.reference.url)
            if state == nil { context.requestMedia?(video.reference, video.key, false) }
            let name = MediaTileReading.name(of: video.reference)
            let opener = gtk_button_new()!
            Gtk.addClass(opener, "flat")
            Gtk.addClass(opener, "picture-gallery-tile")
            gtk_widget_set_size_request(opener, Int32(tile.width), Int32(tile.height))
            gtk_widget_set_overflow(opener, GTK_OVERFLOW_HIDDEN)
            gtk_button_set_child(ptr(opener), face(video, state: state, tile: tile, hidden: hidden))
            var tip = name
            if case .failed(let failure)? = state { tip = MediaTileReading.words(failure, name: name) }
            let said = VideoStrip.spoken(name: name, index: tile.index, count: videos.count, hidden: hidden)
            Tip.set(opener, hidden > 0 ? said : tip)
            tailscode_set_accessible_label(opener, said)
            if hidden > 0 {
                Gtk.connect(UnsafeMutableRawPointer(opener), "clicked") { [weak self] in
                    Gtk.onMain { [weak self] in self?.openAll() }
                }
            } else {
                let open = context.openMedia
                let reference = video.reference
                let key = video.key
                Gtk.connect(UnsafeMutableRawPointer(opener), "clicked") { open?(reference, key) }
                let menu = context.presentClipMenu
                let bits = UInt(bitPattern: opener)
                Gtk.onRightClickCapture(opener) { x, y in menu?(reference, key, bits, x, y) }
            }
            return opener
        }

        /// The first frame filling the square under the play mark, the length and the count, or what
        /// stands for it while it is on its way or could not be had.
        private func face(
            _ video: TranscriptRow.GalleryPicture, state: MediaDeck.State?, tile: PictureGalleryLayout.Tile,
            hidden: Int
        ) -> UnsafeMutablePointer<GtkWidget> {
            let stage = gtk_overlay_new()!
            gtk_widget_set_size_request(stage, Int32(tile.width), Int32(tile.height))
            var ready: MediaDeck.Ready?
            var word: String? = "…"
            switch state {
            case .ready(let held)?:
                ready = held
                word = nil
            case .failed(let failure)?: word = failure.isRetryable ? "↻" : "⚠"
            default: break
            }
            gtk_overlay_set_child(op(stage), poster(video, ready: ready, tile: tile))
            if let word {
                let label = Gtk.label(word, css: "dim", selectable: false)
                gtk_widget_set_halign(label, GTK_ALIGN_CENTER)
                gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
                gtk_overlay_add_overlay(op(stage), label)
            } else {
                let mark = MediaPlayMark(side: Self.markSide)
                marks.append(mark)
                gtk_widget_set_halign(mark.widget, GTK_ALIGN_CENTER)
                gtk_widget_set_valign(mark.widget, GTK_ALIGN_CENTER)
                gtk_overlay_add_overlay(op(stage), mark.widget)
            }
            if let length = MediaTileReading.progress(at: nil, of: ready?.duration) {
                corner(length, css: "media-length", align: GTK_ALIGN_START, on: stage)
            }
            if let words = PictureGalleryReading.badge(hidden: hidden) {
                corner(words, css: "video-strip-more", align: GTK_ALIGN_END, on: stage)
            }
            return stage
        }

        private func corner(
            _ words: String, css: String, align: GtkAlign, on stage: UnsafeMutablePointer<GtkWidget>
        ) {
            let label = Gtk.label(words, css: css, selectable: false)
            gtk_widget_set_halign(label, align)
            gtk_widget_set_valign(label, GTK_ALIGN_END)
            Gtk.margins(label, Int32(PictureGalleryLayout.chipInset))
            gtk_widget_set_can_target(label, 0)
            gtk_overlay_add_overlay(op(stage), label)
        }

        private func poster(
            _ video: TranscriptRow.GalleryPicture, ready: MediaDeck.Ready?, tile: PictureGalleryLayout.Tile
        ) -> UnsafeMutablePointer<GtkWidget> {
            let bits = context.texture(forKey: MediaDeck.posterKey(video.key))
            if bits != 0, let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)),
                let drawn = tailscode_picture_for_texture_sized(texture, Int32(tile.width), Int32(tile.height))
            {
                gtk_picture_set_content_fit(op(drawn), GTK_CONTENT_FIT_COVER)
                gtk_widget_set_size_request(drawn, Int32(tile.width), Int32(tile.height))
                return drawn
            }
            if let path = ready?.poster { MediaDeck.shared.restorePoster(video.key, from: path) }
            let waiting = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            Gtk.addClass(waiting, "picture-gallery-waiting")
            gtk_widget_set_size_request(waiting, Int32(tile.width), Int32(tile.height))
            return waiting
        }
    }
}
