import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// One verb on the stage's capsule.
struct StudioVerb: Sendable {
    let id: String
    let glyph: String
    let title: String
    let hint: String
    var isDestructive = false
    var isPrimary = false
    /// The key of the Studio's own that does the same.
    var key: SurfaceKey?
    let perform: @Sendable () -> Void

    static let stopID = "stop"

    /// What the button wears where there is room for words.
    var face: String { title.isEmpty ? glyph : "\(glyph)  \(title)" }

    /// What a menu says about it when it is pointed at. A menu has the keyboard while it is open, so
    /// a row in one cannot wear the key that works once it has closed, and says it instead.
    var menuHint: String { Self.hint(hint, key) }

    static func hint(_ words: String, _ key: SurfaceKey?) -> String {
        [words, key?.chord.spelled(on: .linux)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Everything a button for it shows, to know whether one already up has to be made again.
    var look: String {
        "\(id)|\(glyph)|\(title)|\(hint)|\(isDestructive)|\(isPrimary)|\(key?.name ?? "")"
    }
}

/// The room a picture or a clip is shown in, shared by the image studio and the forge so the two
/// are the same stage: an opaque canvas with the content aspect-fit inside a 24-point margin, the
/// words for the state across its top, the progress line on its bottom edge, and — floating over
/// the canvas at the bottom and never over the picture — the verbs the finished work offers.
///
/// The stage never changes size while a job runs. The margin that holds the verbs is reserved
/// whether they are showing or not, so a render landing is a picture arriving into the rectangle
/// its sketch already used and nothing else on screen moves.
///
/// A stage too low for its margins, the least picture and the verbs under it gives the picture all of
/// that but the line of words. The verbs then stand over its lower edge while the pointer or the
/// keyboard is on them, and Stop always does.
final class StudioStageShell: @unchecked Sendable {
    let root = gtk_overlay_new()!
    let content = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let stateRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
    private let stateDot = Gtk.label("●", css: "studio-dot", selectable: false)
    private let stateLabel = Gtk.label("", css: "studio-state", selectable: false)
    private let stateDetail = Gtk.label("", css: "studio-state", selectable: false)
    private let progress = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
    private var bars: [UnsafeMutablePointer<GtkWidget>] = []
    private let verbBox = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 2)
    private var verbIDs: [String] = []
    private var verbSignature: [String] = []
    private var verbButtons: [UnsafeMutablePointer<GtkWidget>] = []
    private var compact = false
    private var sayAgain: (() -> Void)?
    private var lastVerbs: [StudioVerb] = []
    private let cards = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private let lowerCard = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private var dotTone: ActivityTone?
    private let metrics: StudioMetrics
    private let probe = gtk_drawing_area_new()!
    /// Told the stage's own size when it changes, for what the stage shows that depends on it.
    var onResize: (@Sendable (Double, Double) -> Void)?

    init(metrics: StudioMetrics = .pane) {
        self.metrics = metrics
        Gtk.addClass(root, "studio-stage")
        gtk_widget_set_hexpand(root, 1)
        gtk_widget_set_vexpand(root, 1)
        gtk_widget_set_overflow(root, GTK_OVERFLOW_HIDDEN)

        gtk_widget_set_hexpand(content, 1)
        gtk_widget_set_vexpand(content, 1)
        gtk_overlay_set_child(op(root), content)

        gtk_widget_set_halign(stateRow, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(stateRow, GTK_ALIGN_START)
        Gtk.margins(stateRow, top: 4, leading: 12, trailing: 12)
        gtk_widget_set_can_target(stateRow, 0)
        gtk_label_set_ellipsize(op(stateLabel), PANGO_ELLIPSIZE_END)
        gtk_label_set_max_width_chars(op(stateLabel), 160)
        gtk_label_set_ellipsize(op(stateDetail), PANGO_ELLIPSIZE_NONE)
        Gtk.setHidden(stateDot, true)
        gtk_box_append(ptr(stateRow), stateDot)
        gtk_box_append(ptr(stateRow), stateLabel)
        gtk_box_append(ptr(stateRow), stateDetail)
        gtk_widget_set_visible(stateRow, 0)
        gtk_overlay_add_overlay(op(root), stateRow)

        gtk_widget_set_halign(cards, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(cards, GTK_ALIGN_CENTER)
        gtk_widget_set_visible(cards, 0)
        gtk_overlay_add_overlay(op(root), cards)

        gtk_widget_set_halign(lowerCard, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(lowerCard, GTK_ALIGN_END)
        gtk_widget_set_visible(lowerCard, 0)
        gtk_overlay_add_overlay(op(root), lowerCard)

        Gtk.addClass(verbBox, "studio-verbs")
        gtk_widget_set_halign(verbBox, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(verbBox, GTK_ALIGN_END)
        gtk_widget_set_margin_bottom(verbBox, 14)
        gtk_widget_set_opacity(verbBox, 0)
        gtk_widget_set_can_target(verbBox, 0)
        gtk_overlay_add_overlay(op(root), verbBox)

        gtk_widget_set_hexpand(probe, 1)
        gtk_widget_set_vexpand(probe, 1)
        gtk_widget_set_can_target(probe, 0)
        gtk_widget_set_can_focus(probe, 0)
        Gtk.setHidden(probe, true)
        gtk_overlay_add_overlay(op(root), probe)
        gtk_overlay_set_measure_overlay(op(root), probe, 0)
        Gtk.onResize(probe) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                let height = Double(gtk_widget_get_height(self.probe))
                self.fit(height: height)
                self.onResize?(Double(gtk_widget_get_width(self.probe)), height)
            }
        }

        gtk_widget_set_valign(progress, GTK_ALIGN_END)
        gtk_widget_set_hexpand(progress, 1)
        gtk_widget_set_can_target(progress, 0)
        gtk_widget_set_visible(progress, 0)
        gtk_overlay_add_overlay(op(root), progress)
        placeContent()
    }

    private(set) var isLow = false
    private static let lowEdge: Int32 = 8

    /// Told how high the stage is, which decides who gets the room under the picture.
    func fit(height: Double) {
        let low = height < metrics.stageMinimumHeight
        guard low != isLow else { return }
        isLow = low
        if low {
            Gtk.addClass(root, "studio-stage-low")
        } else {
            gtk_widget_remove_css_class(root, "studio-stage-low")
        }
        placeContent()
    }

    private func placeContent() {
        let margin = Int32(metrics.stageMargin)
        let band = Int32(metrics.verbsBand)
        let side = isLow ? Self.lowEdge : margin
        Gtk.margins(
            content, top: margin, bottom: isLow ? Self.lowEdge : margin + band, leading: side,
            trailing: side)
        Gtk.margins(
            lowerCard, bottom: isLow ? Self.lowEdge : band + 8, leading: side, trailing: side)
    }

    /// The words for the state, across the top of the canvas, on a dot that breathes only while
    /// the machine is working. A state with nothing to say hides the line rather than leaving an
    /// empty one.
    ///
    /// - Parameter yields: the sentence is only the picture's own words, which the box below and the
    ///   pane's title say as well, so a narrow stage leaves the whole line to the detail.
    func setState(
        _ sentence: String?, detail: String? = nil, yields: Bool = false, tone: ActivityTone?,
        breathing: Bool
    ) {
        sayAgain = { [weak self] in
            self?.setState(
                sentence, detail: detail, yields: yields, tone: tone, breathing: breathing)
        }
        guard let sentence, !sentence.isEmpty else {
            gtk_widget_set_visible(stateRow, 0)
            ActivityPulse.apply(nil, to: stateDot)
            return
        }
        let alone = compact && yields && detail != nil
        gtk_widget_set_visible(stateRow, 1)
        gtk_label_set_text(op(stateLabel), sentence)
        gtk_widget_set_visible(stateLabel, alone ? 0 : 1)
        gtk_label_set_text(op(stateDetail), detail.map { (alone ? "" : "· ") + $0 } ?? "")
        gtk_label_set_ellipsize(
            op(stateDetail), alone ? PANGO_ELLIPSIZE_END : PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_visible(stateDetail, detail == nil ? 0 : 1)
        Tip.set(stateRow, [sentence, detail].compactMap { $0 }.joined(separator: " · "))
        gtk_widget_set_visible(stateDot, tone == nil ? 0 : 1)
        if let tone, tone != dotTone {
            dotTone = tone
            Gtk.setTone(stateDot, tone.glyphCSS, from: ActivityTone.allCases.map(\.glyphCSS))
        }
        ActivityPulse.apply(breathing ? ActivityKind.working.icon : nil, to: stateDot)
    }

    /// The progress line along the stage's bottom edge: hidden while there is no count to draw it
    /// from — never a bar sitting at zero — and one segment per pass when the graph has passes.
    func setProgress(_ segments: [Double]?) {
        guard let segments, !segments.isEmpty else {
            gtk_widget_set_visible(progress, 0)
            return
        }
        while bars.count < segments.count {
            let bar = gtk_progress_bar_new()!
            Gtk.addClass(bar, "studio-progress")
            gtk_widget_set_hexpand(bar, 1)
            gtk_box_append(ptr(progress), bar)
            bars.append(bar)
        }
        for (index, bar) in bars.enumerated() {
            gtk_widget_set_visible(bar, index < segments.count ? 1 : 0)
            if index < segments.count {
                gtk_progress_bar_set_fraction(op(bar), min(1, max(0, segments[index])))
            }
        }
        gtk_widget_set_visible(progress, 1)
    }

    var progressSummary: String {
        guard gtk_widget_get_visible(progress) != 0 else { return "hidden" }
        let shown = bars.filter { gtk_widget_get_visible($0) != 0 }
        let fractions = shown.map { String(format: "%.2f", gtk_progress_bar_get_fraction(op($0))) }
        return "line=\(fractions.joined(separator: "/"))"
    }

    /// The capsule of verbs a finished piece of work offers. While there is nothing to act on —
    /// the render is still out — it keeps its room, invisible and untouchable, so the stage does
    /// not change shape when the picture lands.
    ///
    /// A button never holds the action it was built with. The same verbs — Save, Continue it — are
    /// offered for every clip, so a stage that built its buttons once kept the first clip's actions
    /// for ever and wrote, or continued, whichever clip had been on the stage first. The button
    /// only remembers which verb it is, and the action is looked up in the verbs the stage holds
    /// now, at the moment of the press.
    func setVerbs(_ verbs: [StudioVerb], visible: Bool) {
        if verbs.map(\.look) != verbSignature || compact != lastCompact {
            rebuildVerbs(verbs)
        }
        lastVerbs = verbs
        isOffering = visible && !verbs.isEmpty
        gtk_widget_set_opacity(verbBox, isOffering ? 1 : 0)
        gtk_widget_set_can_target(verbBox, isOffering && restEnds == nil ? 1 : 0)
    }

    private var isOffering = false
    private var restEnds: Date?
    private static let rest: UInt32 = 500

    /// Leaves the capsule alone for a moment after Stop has given its place to the picture's verbs.
    /// A render lands when it likes, and a press already on its way to Stop would otherwise save or
    /// repeat a picture nobody has seen.
    private func restBriefly() {
        let ends = Date().addingTimeInterval(Double(Self.rest) / 1000)
        restEnds = ends
        Gtk.after(Self.rest) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.restEnds == ends else { return }
                self.restEnds = nil
                gtk_widget_set_can_target(self.verbBox, self.isOffering ? 1 : 0)
            }
        }
    }

    /// The button of a verb, for a menu that opens from it.
    func anchor(_ id: String) -> UnsafeMutablePointer<GtkWidget>? {
        verbIDs.firstIndex(of: id).flatMap { verbButtons.indices.contains($0) ? verbButtons[$0] : nil }
    }

    private var lastCompact = false

    /// A narrow stage shows each verb as its glyph and keeps the word in its tooltip and for the
    /// screen reader: seven labelled buttons do not fit a pane a third of a screen wide.
    func setCompact(_ narrow: Bool) {
        guard narrow != compact else { return }
        compact = narrow
        sayAgain?()
        if !lastVerbs.isEmpty { rebuildVerbs(lastVerbs) }
    }

    private func rebuildVerbs(_ verbs: [StudioVerb]) {
        Gtk.removeChildren(of: verbBox)
        verbButtons = []
        lastCompact = compact
        let stops = verbs.first?.id == StudioVerb.stopID
        if verbIDs.first == StudioVerb.stopID, !stops { restBriefly() }
        if stops {
            Gtk.addClass(verbBox, "studio-verbs-stop")
        } else {
            gtk_widget_remove_css_class(verbBox, "studio-verbs-stop")
        }
        verbIDs = verbs.map(\.id)
        verbSignature = verbs.map(\.look)
        for verb in verbs {
            if verb.isDestructive {
                let rule = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
                Gtk.addClass(rule, "studio-verbs-rule")
                gtk_box_append(ptr(verbBox), rule)
            }
            let id = verb.id
            let button = Gtk.button(
                compact ? verb.glyph : verb.face,
                css: ["flat", "studio-verb"] + (verb.isDestructive ? ["danger"] : [])
                    + (verb.isPrimary ? ["studio-verb-lead"] : [])
            ) { [weak self] in Gtk.onMain { [weak self] in self?.press(id) } }
            Tip.set(button, verb.hint)
            button.answers(to: verb.key)
            tailscode_set_accessible_label(button, verb.title.isEmpty ? verb.hint : verb.title)
            gtk_box_append(ptr(verbBox), button)
            verbButtons.append(button)
        }
    }

    /// Presses a verb as its button does, for the headless driver.
    func press(_ id: String) {
        lastVerbs.first(where: { $0.id == id })?.perform()
    }

    var verbSummary: String {
        let shown = gtk_widget_get_opacity(verbBox) > 0.5 ? "shown" : "reserved"
        return "\(shown) [\(verbIDs.joined(separator: ","))]"
    }

    private var cardKey: String?

    /// What the card over the stage says, for the headless driver and the checks.
    var cardSummary: String {
        cardKey?.replacingOccurrences(of: "\u{1F}", with: " · ") ?? "-"
    }

    /// A card over the middle of the stage. It is built once for as long as it says the same thing,
    /// because news arrives several times a second and a button rebuilt under the pointer loses the
    /// press; and what went wrong is told to a screen reader, which cannot see it appear.
    func setCard(_ card: StudioStageCard?) {
        guard card?.key != cardKey else { return }
        cardKey = card?.key
        Gtk.removeChildren(of: cards)
        gtk_widget_set_visible(cards, card == nil ? 0 : 1)
        guard let card else { return }
        gtk_box_append(ptr(cards), card.widget())
        if card.mark == nil { tailscode_accessible_announce(root, card.sentence, 0) }
    }

    /// A card that rises out of the dock over the stage's lower third — the rewrite — without
    /// moving the stage, because it is an overlay and takes no room.
    func setLowerCard(_ card: UnsafeMutablePointer<GtkWidget>?) {
        Gtk.removeChildren(of: lowerCard)
        if let card {
            let clamp = adw_clamp_new()!
            adw_clamp_set_maximum_size(op(clamp), 640)
            adw_clamp_set_tightening_threshold(op(clamp), 520)
            adw_clamp_set_child(op(clamp), card)
            gtk_box_append(ptr(lowerCard), clamp)
        }
    }

    func showLowerCard(_ shown: Bool) {
        gtk_widget_set_visible(lowerCard, shown ? 1 : 0)
    }

    /// What a screen reader reads for the stage: the state in words.
    func describe(_ words: String) {
        tailscode_set_accessible_label(root, words)
    }
}

/// The failure's card: one honest sentence in the failure tone, what was and was not sent, and
/// the remedies that follow from it. Holds perfectly still — a settled state never moves. With a
/// `mark` of its own it is the card for a state that is waiting rather than wrong — a clip about
/// to be continued — worn in the accent instead.
struct StudioStageCard {
    /// What it is about, because two renders can fail for one reason and each has its own remedies.
    var subject = ""
    let sentence: String
    var note: String?
    var mark: String?
    let remedies: [(title: String, primary: Bool, perform: @Sendable () -> Void)]

    var key: String {
        ([subject, sentence, note ?? ""] + remedies.map(\.title)).joined(separator: "\u{1F}")
    }

    func widget() -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        Gtk.addClass(card, "studio-card")
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        let sign = Gtk.label(mark ?? "!", css: "studio-card-mark", selectable: false)
        if mark != nil { Gtk.addClass(sign, "studio-card-mark-live") }
        gtk_label_set_xalign(op(sign), 0.5)
        gtk_widget_set_valign(sign, GTK_ALIGN_START)
        gtk_box_append(ptr(head), sign)
        let words = Gtk.label(sentence, css: "studio-card-sentence", wrap: true, selectable: false)
        gtk_label_set_max_width_chars(op(words), 46)
        gtk_box_append(ptr(head), words)
        gtk_box_append(ptr(card), head)
        if let note {
            let line = Gtk.label(note, css: "draw-toggle-detail", wrap: true, selectable: false)
            gtk_label_set_max_width_chars(op(line), 52)
            gtk_widget_set_margin_start(line, 40)
            gtk_box_append(ptr(card), line)
        }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_margin_start(row, 40)
        for remedy in remedies {
            let action = remedy.perform
            let button = Gtk.button(
                remedy.title, css: remedy.primary ? ["draw-action", "draw-action-lead"] : ["draw-action"]
            ) { Gtk.onMain { action() } }
            gtk_box_append(ptr(row), button)
        }
        gtk_box_append(ptr(card), row)
        return card
    }
}
