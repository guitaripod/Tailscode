import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The brief dock: the one thing a person writes, and everything that shapes what comes back, in
/// two rows under the stage.
///
///     [start from]  [ words …                         ✦ Enhance ]  [ Generate |▾]
///     [ chip ] [ chip ] [ chip ] [ chip ] …                    about 1 min 20 s on arch
///
/// The words are the largest control on the page — two lines tall, growing to six, set in the
/// canvas face — with Enhance and the helper that would write beside them at the trailing edge;
/// Generate sits at the end of the row, with several at once a press away beside it; the chips below
/// are Core's own list, wrapping rather than clipping; and what the render should cost is quiet text
/// at the foot. The dock is the image studio's and the forge's alike: each fills the same places
/// with its own decisions. The words are never locked. What a render was made from went with it, so
/// what is typed while one is out is what the next is made from.
final class StudioDock: @unchecked Sendable {
    let root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: Int32(StudioDock.rowSpacing))
    let slotHolder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    let promptView = gtk_text_view_new()!
    let enhance: UnsafeMutablePointer<GtkWidget>
    let helper: UnsafeMutablePointer<GtkWidget>
    let go: UnsafeMutablePointer<GtkWidget>
    /// Several from the same words, beside the button that asks for one.
    private let several: UnsafeMutablePointer<GtkWidget>
    private let goBox = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    let tray: StudioChipTray
    private let foot = Gtk.label("", css: "studio-foot", selectable: false)
    private let placeholder = Gtk.label("", css: "studio-placeholder", selectable: false)
    private let wordsFrame = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let scroller: UnsafeMutablePointer<GtkWidget>
    private var typing = false
    private let trailingBox = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let firstRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
    private let actionsRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
    private let chipsRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
    private static let rowSpacing: Double = 10
    private var compact = false
    private var across: Double = 0

    /// The words changed, typed by a person or put there by the studio.
    var onChange: (@Sendable () -> Void)?
    /// Return was pressed in the words box.
    var onSubmit: (@Sendable () -> Void)?
    /// Paste was pressed in the words box. Answers whether what is on the clipboard was something
    /// other than words, and taken.
    var onPaste: (@Sendable () -> Bool)?
    /// What several would come to, said under each count in the menu.
    var severalNote: (@Sendable (Int) -> String?)?
    /// Several were asked for at once. Nothing offers it until somebody listens.
    var onSeveral: (@Sendable (Int) -> Void)? {
        didSet {
            gtk_widget_set_visible(several, onSeveral == nil ? 0 : 1)
            Gtk.addClass(goBox, "studio-gobox-split")
        }
    }

    init(helper: UnsafeMutablePointer<GtkWidget>) {
        self.helper = helper
        let me = Weak<StudioDock>(nil)
        several = Gtk.menuButton("", css: ["studio-several"]) {
            ImageGenJobWords.severalCounts.map { count in
                (
                    title: ImageGenJobWords.several(count),
                    detail: StudioVerb.hint(
                        me.value?.severalNote?(count) ?? "",
                        count == ImageGenAction.severalCount ? ImageGenCommand.submitSeveral.key : nil),
                    action: { @Sendable in Gtk.onMain { me.value?.onSeveral?(count) } }
                )
            }
        }
        enhance = Gtk.button(ImageGenWords.enhanceTitle, css: ["draw-link", "studio-enhance"], onClick: {})
        go = Gtk.button("", css: ["draw-go", "studio-go"], onClick: {})
        scroller = Gtk.boundedScroller(promptView, minimum: 56, maximum: 156)
        tray = StudioChipTray(trailing: foot)
        me.value = self
        build()
    }

    private func build() {
        Gtk.addClass(root, "studio-dock")
        gtk_widget_set_hexpand(root, 1)
        gtk_widget_set_size_request(root, -1, -1)

        let first = firstRow
        gtk_widget_set_size_request(slotHolder, 56, 56)
        gtk_widget_set_valign(slotHolder, GTK_ALIGN_START)
        gtk_box_append(ptr(first), slotHolder)

        gtk_text_view_set_wrap_mode(ptr(promptView), GTK_WRAP_WORD_CHAR)
        gtk_text_view_set_accepts_tab(ptr(promptView), 0)
        gtk_text_view_set_top_margin(ptr(promptView), 10)
        gtk_text_view_set_bottom_margin(ptr(promptView), 10)
        gtk_text_view_set_left_margin(ptr(promptView), 14)
        gtk_text_view_set_right_margin(ptr(promptView), 8)
        Gtk.addClass(promptView, "studio-words")
        Gtk.addClass(wordsFrame, "draw-textarea")
        Gtk.addClass(wordsFrame, "studio-wordsbox")
        gtk_widget_set_hexpand(wordsFrame, 1)

        let overlay = gtk_overlay_new()!
        gtk_widget_set_hexpand(overlay, 1)
        gtk_overlay_set_child(op(overlay), scroller)
        gtk_label_set_xalign(op(placeholder), 0)
        gtk_label_set_ellipsize(op(placeholder), PANGO_ELLIPSIZE_END)
        gtk_widget_set_halign(placeholder, GTK_ALIGN_START)
        gtk_widget_set_valign(placeholder, GTK_ALIGN_START)
        Gtk.margins(placeholder, top: 10, leading: 14, trailing: 8)
        gtk_widget_set_can_target(placeholder, 0)
        Gtk.setHidden(placeholder, true)
        gtk_overlay_add_overlay(op(overlay), placeholder)
        gtk_box_append(ptr(wordsFrame), overlay)

        let trailing = trailingBox
        gtk_widget_set_valign(trailing, GTK_ALIGN_END)
        Gtk.margins(trailing, bottom: 6, trailing: 10)
        gtk_widget_set_halign(enhance, GTK_ALIGN_END)
        gtk_widget_set_halign(helper, GTK_ALIGN_END)
        Gtk.addClass(helper, "draw-link")
        Gtk.addClass(helper, "draw-helper-link")
        gtk_menu_button_set_can_shrink(op(helper), 0)
        gtk_menu_button_set_always_show_arrow(op(helper), 1)
        enhance.answers(to: ImageGenCommand.enhance.key)
        gtk_box_append(ptr(trailing), enhance)
        gtk_box_append(ptr(trailing), helper)
        gtk_box_append(ptr(wordsFrame), trailing)
        gtk_box_append(ptr(first), wordsFrame)

        gtk_widget_set_size_request(go, 112, 40)
        Gtk.addClass(goBox, "studio-gobox")
        gtk_widget_set_valign(goBox, GTK_ALIGN_START)
        gtk_menu_button_set_always_show_arrow(op(several), 1)
        gtk_widget_set_visible(several, 0)
        Tip.set(several, ImageGenJobWords.severalHint)
        tailscode_set_accessible_label(several, ImageGenJobWords.severalTitle)
        gtk_box_append(ptr(goBox), go)
        gtk_box_append(ptr(goBox), several)
        gtk_box_append(ptr(first), goBox)
        gtk_box_append(ptr(root), first)
        gtk_widget_set_visible(actionsRow, 0)
        gtk_box_append(ptr(root), actionsRow)

        gtk_box_append(ptr(chipsRow), tray.container)
        gtk_label_set_xalign(op(foot), 1)
        gtk_label_set_width_chars(op(foot), Self.footChars)
        gtk_label_set_max_width_chars(op(foot), Self.footChars)
        gtk_label_set_ellipsize(op(foot), PANGO_ELLIPSIZE_END)
        gtk_widget_set_halign(foot, GTK_ALIGN_END)
        gtk_widget_set_valign(foot, GTK_ALIGN_END)
        gtk_widget_set_hexpand(foot, 0)
        gtk_box_append(ptr(root), chipsRow)

        Gtk.connect(
            UnsafeMutableRawPointer(gtk_text_view_get_buffer(ptr(promptView))!), "changed"
        ) { [weak self] in
            guard let self else { return }
            self.refreshPlaceholder()
            if !self.typing { self.onChange?() }
        }
        promptView.wears("composer.write")
        Gtk.onKey(promptView) { [weak self] keyval, state in
            let held = state & (KeyChord.controlMask | KeyChord.altMask | KeyChord.shiftMask)
            if held == KeyChord.controlMask, Keymap.scalar(keyval) == "v" {
                return self?.onPaste?() ?? false
            }
            guard keyval == Keymap.enter || keyval == Keymap.keypadEnter,
                state & KeyChord.shiftMask == 0
            else { return false }
            self?.onSubmit?()
            return true
        }
    }

    /// The fewest letters a line of the words is worth writing on.
    private static let leastLetters: Double = 24

    /// Settles into a room this wide inside the dock's own sides: the words and what stands beside
    /// them, and where the chips break.
    func fit(across width: Double) {
        across = width
        setCompact(width - besideWords < Self.leastLetters * letterWidth)
        settleActions()
        tray.layout(available: width)
    }

    /// Puts the chips in their lines or folds them into one control, whose row then leaves the quiet
    /// word at its end only the width there is.
    func fold(_ folds: Bool) {
        tray.fold(folds)
        gtk_label_set_width_chars(op(foot), folds ? -1 : Self.footChars)
        settleActions()
    }

    /// Whether the picture is short of room even with the chips folded. The one control they fold into
    /// then stands in the row of Generate, if everything in it still has its width, because a row less
    /// here is a row more of picture. What the render should cost goes unsaid at the foot, and
    /// Generate's own help says it.
    var isTight = false {
        didSet { if isTight != oldValue { settleActions() } }
    }

    /// Whether the row of Generate has the width for one control more.
    private var hasPlaceBesideGo: Bool {
        compact
            ? actionsWidth + tray.settingsWidth + 8 <= across
            : across - besideWords - tray.settingsWidth - 12 >= Self.leastLetters * letterWidth
    }

    private var actionsWidth: Double {
        Gtk.naturalSize(of: enhance).width + Gtk.naturalSize(of: goBox).width + 8
    }

    private func settleActions() {
        let shares = isTight && tray.isFolded && hasPlaceBesideGo
        tray.lend(
            to: !shares ? nil : compact ? actionsRow : firstRow,
            after: compact ? trailingBox : wordsFrame, beside: shares && !compact ? go : nil)
        gtk_widget_set_visible(chipsRow, shares ? 0 : 1)
        let beside = actionsWidth + 8 + (shares ? tray.settingsWidth + 8 : 0)
        gtk_widget_set_visible(helper, compact && across - beside < Self.leastHelper ? 0 : 1)
    }

    /// What the chips add to the dock's height: laid out, folded into a row of their own, folded into
    /// Generate's where that has the width, and as they stand now.
    var chipHeights: (laidOut: Double, folded: Double, shared: Double, now: Double) {
        let chips = tray.heights(available: across)
        let folded = Self.rowSpacing + chips.folded
        let now = tray.isLent
            ? 0 : Self.rowSpacing + Gtk.naturalHeight(of: tray.container, width: across)
        return (Self.rowSpacing + chips.laidOut, folded, hasPlaceBesideGo ? 0 : folded, now)
    }

    /// Less than this names nobody: a letter and a dot beside an arrow.
    private static let leastHelper: Double = 96

    /// What the row of words gives to everything that is not the words while they all stand in it.
    private var besideWords: Double {
        let writes = max(Gtk.naturalSize(of: enhance).width, Gtk.naturalSize(of: helper).width)
        let sides = 14.0 + 8 + 10
        return Gtk.naturalSize(of: slotHolder).width + Gtk.naturalSize(of: goBox).width + writes
            + sides + 2 * 12
    }

    /// The width of a letter as the words are set right now, at the size somebody chose to read at.
    private var letterWidth: Double {
        guard let layout = gtk_widget_create_pango_layout(placeholder, "nnnnnnnnnn") else { return 9 }
        defer { g_object_unref(UnsafeMutableRawPointer(layout)) }
        var width: Int32 = 0
        pango_layout_get_pixel_size(layout, &width, nil)
        return max(1, Double(width) / 10)
    }

    /// In a narrow pane the words keep the whole width of their row: Enhance, the helper that
    /// would write and Generate move to a row of their own beneath it, by reference. Nothing is
    /// rebuilt, so what is typed and what is open survives the pane being narrowed.
    private func setCompact(_ narrow: Bool) {
        guard narrow != compact else { return }
        compact = narrow
        for widget in [trailingBox, goBox] {
            g_object_ref(UnsafeMutableRawPointer(widget))
            if let parent = gtk_widget_get_parent(widget) { gtk_box_remove(ptr(parent), widget) }
        }
        gtk_widget_set_visible(actionsRow, narrow ? 1 : 0)
        gtk_menu_button_set_can_shrink(op(helper), narrow ? 1 : 0)
        if narrow {
            gtk_orientable_set_orientation(op(trailingBox), GTK_ORIENTATION_HORIZONTAL)
            gtk_box_set_spacing(ptr(trailingBox), 8)
            gtk_widget_set_valign(trailingBox, GTK_ALIGN_CENTER)
            gtk_widget_set_hexpand(trailingBox, 1)
            Gtk.margins(trailingBox)
            gtk_widget_set_halign(enhance, GTK_ALIGN_START)
            gtk_widget_set_halign(helper, GTK_ALIGN_START)
            gtk_widget_set_valign(goBox, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(actionsRow), trailingBox)
            gtk_box_append(ptr(actionsRow), goBox)
        } else {
            gtk_orientable_set_orientation(op(trailingBox), GTK_ORIENTATION_VERTICAL)
            gtk_box_set_spacing(ptr(trailingBox), 0)
            gtk_widget_set_valign(trailingBox, GTK_ALIGN_END)
            gtk_widget_set_hexpand(trailingBox, 0)
            Gtk.margins(trailingBox, bottom: 6, trailing: 10)
            gtk_widget_set_halign(enhance, GTK_ALIGN_END)
            gtk_widget_set_halign(helper, GTK_ALIGN_END)
            gtk_widget_set_valign(goBox, GTK_ALIGN_START)
            gtk_box_append(ptr(wordsFrame), trailingBox)
            gtk_box_append(ptr(firstRow), goBox)
        }
        g_object_unref(UnsafeMutableRawPointer(trailingBox))
        g_object_unref(UnsafeMutableRawPointer(goBox))
    }

    /// The words, wherever they came from. Writing them is not an edit, so it does not tell the
    /// owner a person typed.
    var words: String {
        get {
            let buffer = gtk_text_view_get_buffer(ptr(promptView))
            var start = GtkTextIter()
            var end = GtkTextIter()
            gtk_text_buffer_get_bounds(buffer, &start, &end)
            guard let raw = gtk_text_buffer_get_text(buffer, &start, &end, 0) else { return "" }
            defer { g_free(raw) }
            return String(cString: raw)
        }
        set {
            guard newValue != words else { return }
            typing = true
            gtk_text_buffer_set_text(gtk_text_view_get_buffer(ptr(promptView)), newValue, -1)
            typing = false
            refreshPlaceholder()
        }
    }

    /// Puts the caret at the end of the words, which is where somebody about to add to them
    /// expects to be.
    func placeCaretAtEnd() {
        let buffer = gtk_text_view_get_buffer(ptr(promptView))
        var end = GtkTextIter()
        gtk_text_buffer_get_end_iter(buffer, &end)
        gtk_text_buffer_place_cursor(buffer, &end)
    }

    func setPlaceholder(_ text: String) {
        gtk_label_set_text(op(placeholder), text)
        refreshPlaceholder()
    }

    private func refreshPlaceholder() {
        gtk_widget_set_visible(placeholder, words.isEmpty ? 1 : 0)
    }

    /// What the render should cost, as quiet text at the foot — or nothing, when nothing has been
    /// learned yet to say it from.
    func setFoot(_ text: String?, tooltip: String? = nil) {
        gtk_label_set_text(op(foot), text ?? "")
        Tip.set(foot, tooltip ?? text)
    }

    /// The foot keeps its width whether it has anything to say or not, so the chips break their
    /// lines in the same places before the first render, during one and after it — a render
    /// landing may not move a thing on the page.
    static let footChars: Int32 = 30

    /// What the button at the end of the row does. A clip is one at a time, so for the forge the same
    /// control is Stop while one is out; pictures wait in line, so for them it never is.
    func setGo(title: String, stopping: Bool = false) {
        gtk_button_set_label(ptr(go), title)
        go.answers(to: (stopping ? ImageGenCommand.stop : .submit).key)
        if stopping {
            Gtk.addClass(go, "stopping")
        } else {
            gtk_widget_remove_css_class(go, "stopping")
        }
    }

    private var surveyShown: Date?

    /// The one control that writes words rather than choosing a value, so it says which model will
    /// write them and never runs on its own: press once to have the brief written out, press again
    /// while it writes to stop it, and press once more after taking it to get your own sentence
    /// back. The link beside it names who would write — the helper, or where the survey stands.
    func showEnhance(host: HelperHost, enhancing: Bool, canUndo: Bool) {
        let helper = host.helper
        gtk_button_set_label(
            ptr(enhance),
            "✦ " + (enhancing ? ImageGenWords.enhancingTitle
                : (canUndo ? ImageGenWords.undoTitle : ImageGenWords.enhanceTitle)))
        Tip.set(
            enhance,
            enhancing ? ImageGenRewriteWords.stopTitle
                : helper.map(ImageGenWords.enhanceHint) ?? ImageGenWords.enhanceLookingHint)
        let name: String
        if let helper {
            name = helper.enabled ? helper.chip : "\(helper.chip) · \(ImageGenWords.offMark)"
        } else if host.surveying {
            name = ImageGenRewriteWords.lookingTitle
        } else {
            name = ImageGenRewriteWords.chooseTitle
        }
        gtk_menu_button_set_label(op(self.helper), ImageGenRewriteWords.withLine(name))
        Tip.set(self.helper, HelperMenu.tooltip(host))
        reopenHelperMenuIfSurveyLanded(host)
    }

    /// A menu opened before the survey came back was a "Looking…" row; when the answer lands while
    /// it is still open, it is rebuilt in place rather than left to be closed and opened.
    private func reopenHelperMenuIfSurveyLanded(_ host: HelperHost) {
        guard let landed = host.surveyedAt, landed != surveyShown else { return }
        surveyShown = landed
        guard let popover = gtk_menu_button_get_popover(op(helper)),
            gtk_widget_get_mapped(UnsafeMutableRawPointer(popover).assumingMemoryBound(to: GtkWidget.self)) != 0
        else { return }
        gtk_menu_button_popdown(op(helper))
        gtk_menu_button_popup(op(helper))
    }

    func focus() {
        gtk_widget_grab_focus(promptView)
    }

    var hasFocus: Bool { gtk_widget_has_focus(promptView) != 0 }

    /// The dock's own height, which the stage reserves rather than runs under.
    var height: Double { Double(gtk_widget_get_height(root)) }
}
