import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The prompt box, as one thing rather than as a habit each surface repeats. A question typed to
/// start a conversation and a question typed inside one are the same act, so they are the same
/// widget: a text view that is as tall as what is in it and stops at the height the settings
/// window sets, wrapping instead of scrolling sideways, wearing the composer's own type, carrying
/// the vim engine that shadows it, the ultracode aura that says the powers are on, and the
/// placeholder that says what the box is for.
///
/// It owns composition and nothing else — where the words go, what may ride with them and which
/// keys mean send are the surface's to decide, because a chat has a conversation to send into and
/// a quick ask has a machine to mint one on.
final class PromptEditor: @unchecked Sendable {
    let textView = tailscode_prompt_view_new()!
    let scroller = gtk_scrolled_window_new()!
    let widget: UnsafeMutablePointer<GtkWidget>
    let vim = VimEngine()

    private let placeholder: UnsafeMutablePointer<GtkWidget>
    private let aura = AuraPainter()
    let edge = ListeningEdge()
    let ribbon = DictationRibbon()
    private(set) var hushed = false
    private var landedToken = 0
    private var restingPlaceholder: String
    private let usualPlaceholder: String
    private var suggestion: String?
    private var writingDictation = false
    private(set) var dictating = false
    private var modeFrame: UnsafeMutablePointer<GtkWidget>
    private var height: Int32 = 0
    private var measuring = false
    private var footer: UnsafeMutablePointer<GtkWidget>?
    private var footerRoom = 0.0
    private var footerTarget = 0.0
    private var footerStepping = false
    private var puttingText = false
    private var editDepth = 0
    private var changedMeanwhile = false
    private let shiftStage = AuraShiftStage()
    private var keyHint: String?
    /// Keys waiting behind one that reads another app's clipboard, that one first.
    var heldKeys: [VimKey] = []
    var clipboardAsked = 0
    /// Vim's own words are being written, so nothing about them is news to it.
    var showingVim = false
    /// What vim last put on the clipboard, as other apps read it and as the box holds it.
    var copied: (outside: String, inside: String)?

    var onChanged: (@Sendable () -> Void)?
    /// The person changed the box with their own hands while a take was writing into it.
    var onEditDuringDictation: (@Sendable () -> Void)?
    /// The person changed the box with their own hands while no take was writing into it.
    var onEditOutsideDictation: (@Sendable () -> Void)?
    /// What vim made of a key, for the surface to send, to let go of the box, or to say the mode.
    var onVim: ((VimOutcome) -> Void)?
    /// A key wanted the clipboard and it holds files or a picture: the surface attaches them.
    var onPasteThings: (() -> Void)?
    /// Words from another app a key is about to put in, for the surface to keep beside the box when
    /// they are longer than a draft should be. Answers whether it did.
    var onLongPaste: ((String) -> Bool)?
    /// The keyboard came to the box or left it.
    var onKeyboardMoved: (() -> Void)?
    /// How words with a model's chip among them read in another app.
    var wordsForClipboard: ((String) -> String)?
    /// Fired when the box actually took a new height. A surface whose window is sized to its
    /// contents has to ask for that size again, or the box grows inside a window that did not.
    var onHeightChanged: (@Sendable () -> Void)?

    init(css: String, placeholder text: String) {
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_widget_set_hexpand(scroller, 1)
        gtk_text_view_set_wrap_mode(ptr(textView), GTK_WRAP_WORD_CHAR)
        gtk_text_view_set_monospace(ptr(textView), 1)
        gtk_text_view_set_top_margin(ptr(textView), 8)
        gtk_text_view_set_left_margin(ptr(textView), 10)
        gtk_text_view_set_right_margin(ptr(textView), 10)
        gtk_scrolled_window_set_child(op(scroller), textView)
        Gtk.addClass(textView, "dictation-fade")
        Gtk.addClass(scroller, css)
        modeFrame = scroller

        restingPlaceholder = text
        usualPlaceholder = text
        placeholder = Gtk.label(text, css: "composer-placeholder", selectable: false)
        gtk_widget_set_can_target(placeholder, 0)
        gtk_widget_set_halign(placeholder, GTK_ALIGN_START)
        gtk_widget_set_valign(placeholder, GTK_ALIGN_START)
        Gtk.margins(placeholder, top: 8, leading: 11, trailing: 10)

        let overlay = gtk_overlay_new()!
        gtk_overlay_set_child(op(overlay), scroller)
        gtk_overlay_add_overlay(op(overlay), placeholder)
        gtk_overlay_add_overlay(op(overlay), ribbon.widget)
        gtk_overlay_add_overlay(op(overlay), aura.widget)
        gtk_overlay_add_overlay(op(overlay), edge.widget)
        gtk_widget_set_hexpand(overlay, 1)
        widget = overlay

        Gtk.connect(
            UnsafeMutableRawPointer(gtk_text_view_get_buffer(ptr(textView))), "changed"
        ) { [weak self] in
            guard let self else { return }
            if self.editDepth > 0 { self.changedMeanwhile = true } else { self.tellOfChange() }
        }
        KeyLayer.shared.entering(textView) { [weak self] in self?.enter(with: VimKey(character: "i")) }
        wireVim()
    }

    private func tellOfChange() {
        grow()
        refreshPlaceholder()
        if !writingDictation {
            if dictating { onEditDuringDictation?() } else { onEditOutsideDictation?() }
        }
        if puttingText {
            onChanged?()
        } else {
            shiftingAura(level: { nil }) { self.onChanged?() }
        }
    }

    /// Makes several edits as one: whoever follows the box hears of them once, when they are all
    /// made. A follower may edit the box itself, a chip put back into words that brought its
    /// character home, and doing that from inside GTK's own change leaves it holding places in the
    /// text that are gone.
    func editing(_ edits: () -> Void) {
        editDepth += 1
        edits()
        editDepth -= 1
        guard editDepth == 0, changedMeanwhile else { return }
        changedMeanwhile = false
        tellOfChange()
    }

    /// Which widget wears the vim mode. The chat's box is its own frame; a surface that draws a
    /// frame around the editor and its buttons hands that frame over instead, so the mode is worn
    /// by the thing a person reads as the box.
    func carryModeOn(_ widget: UnsafeMutablePointer<GtkWidget>) {
        gtk_widget_remove_css_class(modeFrame, "composer-normal")
        gtk_widget_remove_css_class(modeFrame, "composer-visual")
        modeFrame = widget
    }

    /// Which overlay wears the ultracode aura. The light belongs on the edge a person reads as the
    /// box, so a surface that frames the editor together with its buttons hands that frame's
    /// overlay over, and the ring goes around all of it instead of drawing a second box inside.
    func wearAura(on overlay: UnsafeMutablePointer<GtkWidget>) {
        for ring in [aura.widget, edge.widget] {
            g_object_ref(UnsafeMutableRawPointer(ring))
            gtk_overlay_remove_overlay(op(widget), ring)
            gtk_overlay_add_overlay(op(overlay), ring)
            g_object_unref(UnsafeMutableRawPointer(ring))
        }
    }

    /// The box's last line: what a take says about itself, inside the box under the words rather
    /// than a label outside it. It crossfades in and out, and the text keeps clear of it by the
    /// line's height while it shows, so the caret and the last words are never under it.
    func mountFooter(_ content: UnsafeMutablePointer<GtkWidget>) {
        guard footer == nil else { return }
        let revealer = gtk_revealer_new()!
        gtk_revealer_set_transition_type(op(revealer), GTK_REVEALER_TRANSITION_TYPE_CROSSFADE)
        gtk_revealer_set_transition_duration(op(revealer), Gtk.animationsAllowed ? 200 : 0)
        gtk_revealer_set_child(op(revealer), content)
        gtk_widget_set_halign(revealer, GTK_ALIGN_END)
        gtk_widget_set_valign(revealer, GTK_ALIGN_END)
        gtk_overlay_add_overlay(op(widget), revealer)
        footer = revealer
    }

    var footerShown: Bool {
        guard let footer else { return false }
        return gtk_revealer_get_reveal_child(op(footer)) != 0
    }

    func setFooterShown(_ shown: Bool) {
        guard let footer, footerShown != shown else { return }
        gtk_revealer_set_reveal_child(op(footer), shown ? 1 : 0)
        footerTarget = shown ? Self.footerLine : 0
        stepFooterRoom()
    }

    private static var footerLine: Double { 22 * Preferences.scale(.chrome) }

    /// Moves the room kept under the words toward its target a frame at a time, so the box grows
    /// and shrinks with the line rather than jumping.
    private func stepFooterRoom() {
        guard !footerStepping else { return }
        let gap = footerTarget - footerRoom
        guard abs(gap) > 0.5, Gtk.animationsAllowed else {
            footerRoom = footerTarget
            applyFooterRoom()
            return
        }
        footerRoom += gap * 0.32
        applyFooterRoom()
        footerStepping = true
        Gtk.after(16) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.footerStepping = false
                self.stepFooterRoom()
            }
        }
    }

    private func applyFooterRoom() {
        gtk_text_view_set_bottom_margin(ptr(textView), Int32(footerRoom.rounded()))
        gtk_widget_set_margin_bottom(ribbon.widget, Int32(footerRoom.rounded()) + 4)
        measure()
    }

    /// Where a take's words would go: the text before the selection and the text after it.
    func dictationAnchor() -> DictationInsertion {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var start = GtkTextIter()
        var end = GtkTextIter()
        if gtk_text_buffer_get_selection_bounds(buffer, &start, &end) == 0 {
            gtk_text_buffer_get_iter_at_mark(buffer, &start, gtk_text_buffer_get_insert(buffer))
            end = start
        }
        var first = GtkTextIter()
        var last = GtkTextIter()
        gtk_text_buffer_get_bounds(buffer, &first, &last)
        return DictationInsertion(before: slice(buffer, &first, &start), after: slice(buffer, &end, &last))
    }

    private func slice(
        _ buffer: UnsafeMutablePointer<GtkTextBuffer>?, _ from: inout GtkTextIter, _ to: inout GtkTextIter
    ) -> String {
        guard let raw = gtk_text_buffer_get_text(buffer, &from, &to, 0) else { return "" }
        defer { g_free(raw) }
        return String(cString: raw)
    }

    /// Opens or closes the box to a take: the placeholder says it is listening, and the words the
    /// take writes from here on are its own and not the person's typing.
    func setDictating(_ value: Bool) {
        dictating = value
        refreshPlaceholder()
        if !value { tailscode_text_tag_span(textView, Self.heardTag, 0, 0) }
        if !value { tailscode_text_tag_span(textView, Self.struckTag, 0, 0) }
        if !value { setHushed(false) }
    }

    static let heardTag = "dictation-heard"
    static let struckTag = "dictation-struck"
    static let landedTag = "dictation-landed"

    /// A take whose words wait for its end: the words in the box fade out and the voice's ribbon
    /// fades in over them, and the other way round when the take ends.
    func setHushed(_ value: Bool) {
        guard value != hushed else { return }
        hushed = value
        if value {
            ribbon.reset()
            Gtk.addClass(textView, "dictation-hidden")
        } else {
            gtk_widget_remove_css_class(textView, "dictation-hidden")
        }
        ribbon.setShown(value)
        refreshPlaceholder()
    }

    /// Words that just arrived from a take heard without them: lit in the accent for a moment, then
    /// dried into the box's own ink, so the eye finds what was added.
    func glowLanded(_ span: Range<Int>) {
        guard !span.isEmpty else { return }
        landedToken += 1
        let token = landedToken
        let palette = MatrixTheme.palette
        let accent = PartyInk(hex: palette.accent)
        tailscode_text_tag_style(textView, Self.landedTag, accent.red, accent.green, accent.blue, 1, 0)
        tailscode_text_tag_span(textView, Self.landedTag, Int32(span.lowerBound), Int32(span.upperBound))
        guard Gtk.animationsAllowed else {
            Gtk.after(600) { [weak self] in Gtk.onMain { [weak self] in self?.dryLanded(token: token, step: 10) } }
            return
        }
        Gtk.after(350) { [weak self] in Gtk.onMain { [weak self] in self?.dryLanded(token: token, step: 1) } }
    }

    /// One step of the landed words drying from the accent into the box's ink, ten steps over half a
    /// second, the tag lifted at the last.
    private func dryLanded(token: Int, step: Int) {
        guard token == landedToken else { return }
        guard step < 10 else {
            tailscode_text_tag_span(textView, Self.landedTag, 0, 0)
            return
        }
        let palette = MatrixTheme.palette
        let accent = PartyInk(hex: palette.accent)
        let ink = PartyInk(hex: palette.text)
        let t = Double(step) / 10
        tailscode_text_tag_style(
            textView, Self.landedTag, accent.red + (ink.red - accent.red) * t,
            accent.green + (ink.green - accent.green) * t, accent.blue + (ink.blue - accent.blue) * t, 1, 0)
        Gtk.after(50) { [weak self] in Gtk.onMain { [weak self] in self?.dryLanded(token: token, step: step + 1) } }
    }

    /// The box with a take in it, written outside the undo history: only the take's last state
    /// becomes one undo step, in `commitDictation`.
    func showDictation(_ composition: DictationComposition, struck: Bool) {
        let palette = MatrixTheme.palette
        let accent = PartyInk(hex: palette.accent)
        let dim = PartyInk(hex: palette.textDim)
        tailscode_text_tag_style(textView, Self.heardTag, accent.red, accent.green, accent.blue, 0.9, 0)
        tailscode_text_tag_style(textView, Self.struckTag, dim.red, dim.green, dim.blue, 0.8, 1)
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        writingDictation = true
        gtk_text_buffer_begin_irreversible_action(buffer)
        if text != composition.text { gtk_text_buffer_set_text(buffer, composition.text, -1) }
        gtk_text_buffer_end_irreversible_action(buffer)
        writingDictation = false
        let heard = composition.heardScalars
        tailscode_text_tag_span(textView, Self.heardTag, Int32(heard.lowerBound), Int32(heard.upperBound))
        let take = composition.takeScalars
        tailscode_text_tag_span(
            textView, Self.struckTag, struck ? Int32(take.lowerBound) : 0, struck ? Int32(take.upperBound) : 0)
        var caret = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(buffer, &caret, Int32(composition.caretScalars))
        gtk_text_buffer_place_cursor(buffer, &caret)
        gtk_text_view_scroll_to_mark(ptr(textView), gtk_text_buffer_get_insert(buffer), 0, 0, 0, 0)
    }

    /// The take's last words, written as one undo step from the box as it was before the take.
    func commitDictation(_ composition: DictationComposition, from original: String) {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        writingDictation = true
        gtk_text_buffer_begin_irreversible_action(buffer)
        gtk_text_buffer_set_text(buffer, original, -1)
        gtk_text_buffer_end_irreversible_action(buffer)
        if composition.text != original {
            gtk_text_buffer_begin_user_action(buffer)
            var start = GtkTextIter()
            var end = GtkTextIter()
            gtk_text_buffer_get_bounds(buffer, &start, &end)
            gtk_text_buffer_delete(buffer, &start, &end)
            gtk_text_buffer_get_start_iter(buffer, &start)
            gtk_text_buffer_insert(buffer, &start, composition.text, -1)
            gtk_text_buffer_end_user_action(buffer)
        }
        writingDictation = false
        setDictating(false)
        var caret = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(buffer, &caret, Int32(composition.caretScalars))
        gtk_text_buffer_place_cursor(buffer, &caret)
        tellVim()
    }

    /// The box exactly as it was before a take that was thrown away.
    func restoreDictation(_ original: String, caret: Int) {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        writingDictation = true
        gtk_text_buffer_begin_irreversible_action(buffer)
        gtk_text_buffer_set_text(buffer, original, -1)
        gtk_text_buffer_end_irreversible_action(buffer)
        writingDictation = false
        setDictating(false)
        var iter = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(buffer, &iter, Int32(caret))
        gtk_text_buffer_place_cursor(buffer, &iter)
        tellVim()
    }

    var text: String {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var start = GtkTextIter()
        var end = GtkTextIter()
        gtk_text_buffer_get_bounds(buffer, &start, &end)
        guard let raw = gtk_text_buffer_get_text(buffer, &start, &end, 0) else { return "" }
        defer { g_free(raw) }
        return String(cString: raw)
    }

    /// The caret as GTK counts it, in Unicode scalars.
    var cursor: Int {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var iter = GtkTextIter()
        gtk_text_buffer_get_iter_at_mark(buffer, &iter, gtk_text_buffer_get_insert(buffer))
        return Int(gtk_text_iter_get_offset(&iter))
    }

    func setText(_ text: String, caretAtEnd: Bool = true) {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        puttingText = true
        gtk_text_buffer_set_text(buffer, text, -1)
        puttingText = false
        guard caretAtEnd else { return }
        var end = GtkTextIter()
        gtk_text_buffer_get_end_iter(buffer, &end)
        gtk_text_buffer_place_cursor(buffer, &end)
    }

    /// Puts the caret at an offset, for words written with a place left for the person.
    func placeCaret(at offset: Int) {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var iter = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(buffer, &iter, gint(offset))
        gtk_text_buffer_place_cursor(buffer, &iter)
        tellVim()
    }

    func insertAtEnd(_ text: String) {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var end = GtkTextIter()
        gtk_text_buffer_get_end_iter(buffer, &end)
        gtk_text_buffer_insert(buffer, &end, text, -1)
        focus()
    }

    /// Where a paste actually lands, which is at the caret and never at the end, or in place of what
    /// is selected: the box is a document a person moves around in. Vim is told, so its next key
    /// edits this text and `u` takes the paste back whole; over a selection of its own the paste is
    /// vim's to make, because it knows whether whole lines go.
    func insertAtCaret(_ text: String) {
        focus()
        if hasVim, vim.mode.isVisual {
            vim.offerClipboard(text)
            _ = playPaste()
            return
        }
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        editing {
            gtk_text_buffer_begin_user_action(buffer)
            gtk_text_buffer_delete_selection(buffer, 1, 1)
            gtk_text_buffer_insert_at_cursor(buffer, text, -1)
            gtk_text_buffer_end_user_action(buffer)
        }
        gtk_text_view_scroll_mark_onscreen(ptr(textView), gtk_text_buffer_get_insert(buffer))
        tellVim()
    }

    /// Takes a run of characters out of the box, leaving the rest and the caret where they were.
    func delete(_ span: Range<Int>) {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var start = GtkTextIter()
        var end = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(buffer, &start, gint(span.lowerBound))
        gtk_text_buffer_get_iter_at_offset(buffer, &end, gint(span.upperBound))
        editing {
            gtk_text_buffer_begin_user_action(buffer)
            gtk_text_buffer_delete(buffer, &start, &end)
            gtk_text_buffer_end_user_action(buffer)
        }
        tellVim()
        focus()
    }

    func selection() -> String? {
        let buffer = gtk_text_view_get_buffer(ptr(textView))
        var start = GtkTextIter()
        var end = GtkTextIter()
        guard gtk_text_buffer_get_selection_bounds(buffer, &start, &end) != 0,
            let raw = gtk_text_buffer_get_text(buffer, &start, &end, 0)
        else { return nil }
        defer { g_free(raw) }
        return String(cString: raw)
    }

    func clear() {
        setText("")
        vim.reset(to: "", cursor: 0, mode: .insert)
        refreshMode()
    }

    func focus() {
        gtk_widget_grab_focus(textView)
    }

    func hasFocus(in window: UnsafeMutablePointer<GtkWidget>?) -> Bool {
        guard let window, let focused = tailscode_focused_widget(window) else { return false }
        return focused == textView
    }

    func setSensitive(_ sensitive: Bool) {
        gtk_widget_set_sensitive(textView, sensitive ? 1 : 0)
    }

    /// Alongside any badge a surface keeps, the box itself says which mode this is: a blinking beam
    /// where letters type, a block on the character a command would act on, and the box's own edge
    /// lit while commands or a selection have it.
    func refreshMode() {
        gtk_widget_remove_css_class(modeFrame, "composer-normal")
        gtk_widget_remove_css_class(modeFrame, "composer-visual")
        showCaret()
        guard hasVim, hasKeyboard else { return }
        switch vim.mode {
        case .normal: Gtk.addClass(modeFrame, "composer-normal")
        case .visual, .visualLine: Gtk.addClass(modeFrame, "composer-visual")
        case .insert, .replace: break
        }
    }

    /// The settings changed underneath a live box: switching vim off must leave normal mode, so
    /// no draft ends up trapped behind a hidden caret, and a new ceiling re-measures the height.
    func applyPreferences() {
        if !Preferences.vimComposer, vim.mode != .insert {
            vim.reset(to: text, cursor: caret, mode: .insert)
        }
        refreshMode()
        height = 0
        grow()
    }

    /// Whether the box burns ultracode's form, which the transcript's cascade and the orb read.
    var auraActive: Bool { aura.tier == .top }

    var auraTier: PowerTier { aura.tier }

    /// The form the box wears at `effort` with its own draft: ultracode's whenever Core says that
    /// power is on, else the level's own.
    func auraTier(effort: String?, inFlight: Bool) -> PowerTier {
        PowerTier.read(
            effort: effort, summoned: Ultracode.auraActive(effort: effort, draft: text, inFlightInvoked: inFlight))
    }

    /// Wears `form` with a crossfade; the box never transforms, since the agent powers up only
    /// when a message goes out at a higher level, and answers a pick through `shiftingAura`.
    func wearAura(_ tier: PowerTier) {
        aura.wear(tier)
    }

    /// Runs `change`, a pick of the level or a keystroke that types or takes away the word that
    /// summons ultracode, and lets the box answer what it did in the form's own manner
    /// (`PowerShift`), `level` read before and after it. Words the app puts back are not answered.
    @discardableResult
    func shiftingAura<Result>(level: () -> String?, _ change: () -> Result) -> Result {
        let old = aura.tier, was = level()
        let result = change()
        if let shift = Power.current.shift(from: old, to: aura.tier, moved: level() != was) {
            shiftStage.answer(shift, from: old, box: gtk_widget_get_parent(aura.widget) ?? widget, aura: aura)
        }
        return result
    }

    /// Plays what a message just sent set off on the frame that wears the ring, with the agent lifted
    /// out of the title where the box has one, or `calledUp` out of the box when the chat came into the
    /// window with the message.
    func transform(_ up: SentEffort.PowerUp, calledUp: Bool = false) {
        let box = gtk_widget_get_parent(aura.widget) ?? widget
        var lift = lifting?(up.from, up.move.tier)
        lift?.box = box
        lift?.begins = up.begins
        lift?.calledUp = calledUp
        TransformationStage.play(up.move, from: box, aura: aura, lift: lift)
    }

    /// The title's face to lift out for a climb from one form to another, where the box has a
    /// title with a face in it.
    var lifting: ((PowerTier, PowerTier) -> TransformationLift.Face?)?

    /// Puts the light out whatever the draft says — for a surface that is being let go of, where
    /// the words are about to stop being anybody's.
    func stopAura() {
        aura.wear(.rest)
    }

    /// The box is as tall as what is in it, and it stops growing at the height the settings
    /// window sets. Measured on the next idle, never inline: a view that was just emptied still
    /// reports the height it had until the next layout.
    func grow() {
        guard !measuring else { return }
        measuring = true
        Gtk.onMain { [weak self] in
            guard let self else { return }
            self.measuring = false
            self.measure()
        }
        settleAfterLayout()
    }

    /// The box was just emptied by a send: it is one line tall, which needs no layout to know, so
    /// it takes that height in this frame — the same frame the prompt starts to rise — rather than
    /// one idle later, when the transcript is already moving.
    func settleEmptied() {
        guard text.isEmpty else { return }
        measure()
    }

    /// A text view validates the lines of a document written whole in its own idle passes, and
    /// until they are validated it reports the height of the lines it has already laid out. Words
    /// arriving a keystroke at a time are measured again by the next keystroke; a document set in
    /// one write (a starter, an errand with the clipboard under it, a restored draft) has no next
    /// keystroke, so the box is measured once more after the view has laid the document out.
    private func settleAfterLayout() {
        Gtk.after(80) { [weak self] in
            Gtk.onMain { [weak self] in self?.measure() }
        }
    }

    private func measure() {
        let line = 20.0 * Preferences.scale(.mono)
        let room = Int32(footerRoom.rounded())
        let ceiling = Int32(line * Double(Preferences.composerLines) + 18) + room
        let floor = Int32(line + 18) + room
        var minimum: Int32 = 0
        var natural: Int32 = 0
        let width = gtk_widget_get_width(textView)
        gtk_widget_measure(
            textView, GTK_ORIENTATION_VERTICAL, width > 0 ? width : -1, &minimum, &natural,
            nil, nil)
        let wanted = text.isEmpty ? floor : max(floor, min(ceiling, natural + 18))
        guard wanted != height else { return }
        height = wanted
        gtk_widget_set_size_request(scroller, -1, wanted)
        onHeightChanged?()
    }

    private func refreshPlaceholder() {
        if let suggestion, text.isEmpty, !hushed, !dictating {
            gtk_label_set_text(op(placeholder), suggestion)
            gtk_widget_set_visible(placeholder, 1)
        } else {
            gtk_label_set_text(
                op(placeholder),
                dictating ? DictationReading.listeningPlaceholder : keyHint ?? restingPlaceholder)
            gtk_widget_set_visible(placeholder, text.isEmpty && !hushed ? 1 : 0)
        }
    }

    /// The words an empty box shows when nothing is being suggested or heard; nil puts back the
    /// box's usual words.
    func setRestingPlaceholder(_ text: String?) {
        let words = text ?? usualPlaceholder
        guard restingPlaceholder != words else { return }
        restingPlaceholder = words
        refreshPlaceholder()
    }

    /// What an empty box says once a key has taken the keyboard out of it, in place of its usual
    /// words; nil puts those back.
    func showKeyHint(_ words: String?) {
        guard keyHint != words else { return }
        keyHint = words
        refreshPlaceholder()
    }

    func showSuggestion(_ text: String?) {
        guard suggestion != text else { return }
        suggestion = text
        refreshPlaceholder()
    }
}
