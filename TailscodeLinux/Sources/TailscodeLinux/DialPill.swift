import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The one pill for model and effort, wherever a prompt is aimed: a tinted dot, the model's
/// word, the level's word in its own heat and the five-bar meter, opening the dial on a press and
/// stepping the level under the wheel. The chat's composer and the quick ask both wear it, so a
/// person learns the control once.
final class DialPill: @unchecked Sendable {
    let button: UnsafeMutablePointer<GtkWidget>
    let dial: ModelDialPopover
    let party: PartyPopover?
    private let markSlot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let dot = Gtk.label("●", css: "dial-dot", selectable: false)
    private let modelLabel = Gtk.label("", css: "dial-model", selectable: false)
    private var wornMark: BrandMark?
    private let separator = Gtk.label("·", css: "dial-sep", selectable: false)
    private let effortLabel = Gtk.label("", css: "dial-effort", selectable: false)
    private let meterSlot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    /// A spark on the pill while a server has news about a model no surface has shown yet
    /// (`ModelNews.hasUnseen`); opening the party shows it and puts the spark out.
    private let newsDot = Gtk.label("●", css: "dial-news", selectable: false)
    private var newsObserver: ObserverToken?
    private var wordObservers: [ObserverToken] = []
    /// The party's names or the naming setting changed, so the face the host rendered may be
    /// stale. Called on the main loop.
    var onRestate: (@Sendable () -> Void)?
    /// The pointer is on the pill, a moment before it is pressed: what it opens is made ready.
    var onNear: (@Sendable () -> Void)?
    private var isNear = false
    /// The power's word is lit letter by letter from the rainbow, and the rainbow travels along
    /// it on the frame clock — the one level that is a power rather than a heat is the one that
    /// moves, on the same clock and under the same reduced-motion answer as the aura.
    private var shimmerPhase = -1
    private var powerWord: String?

    convenience init(
        css: [String] = [], dial: ModelDialPopover, onStep: @escaping @Sendable (Int) -> Void
    ) {
        self.init(css: css, dial: dial, party: nil, onStep: onStep)
    }

    /// The pill a chat wears: a press opens the party, and the dial, which the pill's own wheel
    /// and the level chords already serve, stays one key away for the level and the long list.
    init(
        css: [String] = [], dial: ModelDialPopover, party: PartyPopover?,
        onStep: @escaping @Sendable (Int) -> Void
    ) {
        self.dial = dial
        self.party = party
        button = gtk_menu_button_new()!
        Gtk.addClass(button, "dial-pill")
        for name in css { Gtk.addClass(button, name) }
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        gtk_widget_set_valign(markSlot, GTK_ALIGN_CENTER)
        gtk_widget_set_visible(markSlot, 0)
        gtk_box_append(ptr(line), markSlot)
        for widget in [dot, modelLabel, separator, effortLabel] {
            gtk_widget_set_valign(widget, GTK_ALIGN_CENTER)
            gtk_label_set_ellipsize(
            op(widget), widget == modelLabel ? PANGO_ELLIPSIZE_END : PANGO_ELLIPSIZE_NONE)
            gtk_box_append(ptr(line), widget)
        }
        gtk_label_set_wrap(op(modelLabel), 1)
        gtk_label_set_wrap_mode(op(modelLabel), PANGO_WRAP_WORD)
        gtk_label_set_xalign(op(effortLabel), 0)
        for widget in [separator, effortLabel, meterSlot] { gtk_widget_set_visible(widget, 0) }
        Gtk.addClass(meterSlot, "dial-meter-slot")
        gtk_widget_set_valign(meterSlot, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(line), meterSlot)
        gtk_widget_set_valign(newsDot, GTK_ALIGN_START)
        gtk_widget_set_visible(newsDot, 0)
        gtk_box_append(ptr(line), newsDot)
        gtk_menu_button_set_child(op(button), line)
        gtk_menu_button_set_popover(op(button), party?.popover ?? dial.popover)
        if let party {
            watchNews()
            holdDial()
            party.owner = { [weak self] in
                guard let self else { return }
                gtk_menu_button_popdown(op(self.button))
            }
            gtk_menu_button_set_create_popup_func(
                op(button),
                { _, raw in
                    guard let raw else { return }
                    Unmanaged<PartyPopover>.fromOpaque(raw).takeUnretainedValue().fillForPopup()
                }, Unmanaged.passRetained(party).toOpaque(),
                { raw in
                    guard let raw else { return }
                    Unmanaged<PartyPopover>.fromOpaque(raw).release()
                })
        }
        Gtk.onClaimedPress(button) { [weak self] in
            Gtk.onMain { [weak self] in self?.pressed() }
        }
        Gtk.onPointer(
            button,
            move: { [weak self] _, _ in self?.near() },
            leave: { [weak self] in self?.isNear = false })
        Gtk.onScroll(button) { dy in
            guard dy != 0 else { return false }
            Gtk.onMain { onStep(dy < 0 ? 1 : -1) }
            return true
        }
        RepeatingMotion.watch(effortLabel) { [weak self] in self?.relayShimmer() }
    }

    /// The pill opens as it is pressed and not as it is let go, the way a menu does: the time a
    /// finger spends on a button is a tenth of a second nobody has to wait.
    private func pressed() {
        gtk_widget_grab_focus(button)
        if gtk_widget_get_mapped(party?.popover ?? dial.popover) != 0 {
            gtk_menu_button_popdown(op(button))
        } else {
            open()
        }
    }

    private func near() {
        guard !isNear else { return }
        isNear = true
        Gtk.onMain { [weak self] in self?.onNear?() }
    }

    func open() {
        gtk_menu_button_popup(op(button))
    }

    deinit {
        if let newsObserver { NotificationCenter.default.removeObserver(newsObserver.observer) }
        for token in wordObservers { NotificationCenter.default.removeObserver(token.observer) }
    }

    private func watchNews() {
        showNews()
        wordObservers = ModelPill.changes.map { name in
            ObserverToken(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) {
                    [weak self] _ in
                    Gtk.onMain { [weak self] in self?.onRestate?() }
                })
        }
        newsObserver = ObserverToken(
            NotificationCenter.default.addObserver(
                forName: ModelNews.didChange, object: nil, queue: nil
            ) { [weak self] _ in
                Gtk.onMain { [weak self] in self?.showNews() }
            })
    }

    private func showNews() {
        let waiting = ModelNews.hasUnseen()
        gtk_widget_set_visible(newsDot, waiting ? 1 : 0)
        Tip.set(newsDot, waiting ? Localized.text("A server has news about your models") : "")
    }

    /// The dial, beside the party: parented on the pill so it opens over it, and let go of when the
    /// pill is, so no widget is finalized with a child still on it.
    private func holdDial() {
        gtk_widget_set_parent(dial.popover, button)
        gtk_popover_set_position(ptr(dial.popover), GTK_POS_TOP)
        let hold = Gtk.WeakWidget(dial.popover)
        Gtk.connect(UnsafeMutableRawPointer(button), "destroy") {
            guard let held = hold.widget, gtk_widget_get_parent(held) != nil else { return }
            gtk_widget_unparent(held)
        }
    }

    func openDial() {
        guard party != nil else {
            open()
            return
        }
        dial.fill()
        gtk_popover_popup(ptr(dial.popover))
    }

    /// The pill wears the same colours the list chips do — the family's hue on the dot, the
    /// tier's heat on the level and its bars — swapped as one class out of the set, so a change
    /// of model repaints the pill it already has. The power's word is set letter by letter from
    /// the shared rainbow and its bars each take a stop of it.
    func render(_ face: DialFace, modelTint: String?) {
        tailscode_set_accessible_label(button, face.spoken)
        wearMark(for: face.modelWord)
        Self.swapClass(on: dot, among: Self.modelTintClasses, chosen: modelTint)
        gtk_label_set_text(op(modelLabel), face.modelWord)
        Gtk.fitWrap(modelLabel, to: face.modelWord, ceiling: 20)
        for widget in [separator, effortLabel, meterSlot] {
            gtk_widget_set_visible(widget, face.showsMeter ? 1 : 0)
        }
        gtk_label_set_width_chars(op(effortLabel), Int32(face.slotWidth))
        let effortTint = face.effortWord.flatMap(ModelTint.effortClass)
        Self.swapClass(
            on: effortLabel, among: Self.effortTintClasses + ["dial-effort-server"],
            chosen: face.isServer ? "dial-effort-server" : effortTint)
        if face.isPower, let word = face.effortWord {
            powerWord = word
            shimmerPhase = -1
            gtk_label_set_markup(op(effortLabel), ModelDialPopover.rainbowMarkup(word))
            shimmer.lay(on: effortLabel, meaning: .working)
        } else {
            powerWord = nil
            shimmer.lift()
            gtk_label_set_text(op(effortLabel), face.effortWord ?? "")
        }
        Gtk.removeChildren(of: meterSlot)
        gtk_box_append(
            ptr(meterSlot),
            ModelDialPopover.meter(
                heat: face.heat, tint: effortTint, rainbow: face.isPower, ember: face.isEmber))
        for cls in ["dial-pill-power", "dial-pill-server"] {
            gtk_widget_remove_css_class(button, cls)
        }
        if face.isPower { gtk_widget_add_css_class(button, "dial-pill-power") }
        if face.isServer { gtk_widget_add_css_class(button, "dial-pill-server") }
    }

    /// The company's own mark in front of the model's word where it can be placed, and the family
    /// dot where it cannot. A mark is taken down and put up only when the model changes maker, so
    /// a pill redrawn for an effort keeps the drawing area it already has.
    private func wearMark(for modelWord: String) {
        let mark = BrandMark.maker(id: modelWord)
        guard mark != wornMark else { return }
        wornMark = mark
        Gtk.removeChildren(of: markSlot)
        if let mark {
            gtk_box_append(ptr(markSlot), BrandMarkView.widget(mark, side: BrandMarkView.rowSide))
        }
        gtk_widget_set_visible(markSlot, mark == nil ? 0 : 1)
        gtk_widget_set_visible(dot, mark == nil ? 1 : 0)
    }

    /// The one lap the pill ever runs. A pill is drawn again whenever what it names changes — a
    /// quick ask draws it once when it opens and again when the aimed machine's models arrive — and
    /// a lap made fresh for every drawing released the one still turning with its clock still on
    /// the label, which then called into freed memory on the next frame. So the pill keeps one,
    /// and laying it again takes the old clock off first.
    private lazy var shimmer = RepeatingMotion(holding: false) { [weak self] in
        self?.shimmerStep()
    }

    /// One step of the rainbow every ninety milliseconds, read off the monotonic clock rather
    /// than counted, so a dropped frame costs a frame and not the rhythm; the markup is rewritten
    /// only when the step actually changes, which keeps a pill that is merely on screen cheap.
    private func shimmerStep() {
        guard let word = powerWord else { return }
        let phase = Int(g_get_monotonic_time() / 90_000) % max(1, word.count)
        guard phase != shimmerPhase else { return }
        shimmerPhase = phase
        gtk_label_set_markup(op(effortLabel), ModelDialPopover.rainbowMarkup(word, phase: phase))
    }

    /// The desk changing its mind about movement mid-wait: a shimmering word stops where it
    /// stands and is drawn whole, and one that was held still starts to travel.
    private func relayShimmer() {
        guard let word = powerWord, !shimmer.lay(on: effortLabel, meaning: .working) else { return }
        shimmerPhase = -1
        gtk_label_set_markup(op(effortLabel), ModelDialPopover.rainbowMarkup(word))
    }

    /// Whether the power's word is travelling right now, for a harness that has to prove the pill
    /// holds one clock however many times it is drawn.
    var isShimmering: Bool { shimmer.isTurning }

    static let modelTintClasses: [String] =
        ModelTint.Family.allCases.map(ModelTint.cssClass) + (0..<12).map { "model-hue-\($0)" }
        + ["model-plain"]

    static let effortTintClasses: [String] =
        ModelTint.effortTiers.map { "effort-\($0)" } + ["effort-ultracode"]

    static func swapClass(
        on widget: UnsafeMutablePointer<GtkWidget>, among all: [String], chosen: String?
    ) {
        for cls in all where cls != chosen { gtk_widget_remove_css_class(widget, cls) }
        if let chosen { gtk_widget_add_css_class(widget, chosen) }
    }
}
