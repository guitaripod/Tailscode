import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The picture coming out of its noise, in a drawing area: it goes in steps, the way a model does,
/// each fading into the next. Frames are made away from the GTK thread, one at a time, and nothing is
/// made while the page is not on screen. A desk that asks for less motion gets each stage as a still.
private final class PictureBirthArt: @unchecked Sendable {
    let widget = gtk_drawing_area_new()!

    private static let steps = 22.0
    private static let stepPause = 0.19
    private static let stirPause = 1.5
    private static let frameHeight = 520
    private static let finishedHeight = 1_200
    private static let radius = 20.0

    private let maker = DispatchQueue(label: "tailscode.first-picture", qos: .userInitiated)
    private nonisolated(unsafe) var birth: PictureBirth?
    private var front: OpaquePointer?
    private var back: OpaquePointer?
    private var fadeStart = 0.0
    private var fadeLength = 0.0
    private var shown = 0.0
    private var target = 0.0
    private var stirs = false
    private var isWhole = false
    private var isMaking = false
    private var isWaiting = false
    private var isFading = false
    private var seed: UInt64 = 1
    private var shape = 0.0
    private var isRetired = false

    private final class Holder: @unchecked Sendable {
        let art: PictureBirthArt
        init(_ art: PictureBirthArt) { self.art = art }
    }

    init() {
        gtk_widget_set_hexpand(widget, 1)
        gtk_widget_set_vexpand(widget, 1)
        gtk_widget_set_can_target(widget, 0)
        gtk_widget_set_focusable(widget, 0)
        tailscode_set_accessible_hidden(widget, 1)
        _ = Gtk.releaseInstalled
        gtk_drawing_area_set_draw_func(
            ptr(widget),
            { _, cr, width, height, raw in
                guard let cr, let raw else { return }
                Unmanaged<Holder>.fromOpaque(raw).takeUnretainedValue().art
                    .paint(cr, width: Double(width), height: Double(height))
            }, Unmanaged.passRetained(Holder(self)).toOpaque(),
            { raw in
                guard let raw else { return }
                Unmanaged<Holder>.fromOpaque(raw).release()
            })
        Gtk.connect(UnsafeMutableRawPointer(widget), "map") { [weak self] in
            Gtk.onMain { [weak self] in self?.advance() }
        }
    }

    deinit {
        front.map(cairo_surface_destroy)
        back.map(cairo_surface_destroy)
    }

    func retire() { isRetired = true }

    func develop(to progress: Double, stirring: Bool) {
        guard target != progress || stirs != stirring else { return }
        target = progress
        stirs = stirring
        advance()
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        guard width > 0, height > 0 else { return }
        if abs(width / height - shape) > 0.04 {
            shape = width / height
            isWhole = false
            Gtk.onMain { [weak self] in self?.advance() }
        }
        let radius = min(Self.radius, width / 2, height / 2)
        cairo_new_sub_path(cr)
        cairo_arc(cr, width - radius, radius, radius, -.pi / 2, 0)
        cairo_arc(cr, width - radius, height - radius, radius, 0, .pi / 2)
        cairo_arc(cr, radius, height - radius, radius, .pi / 2, .pi)
        cairo_arc(cr, radius, radius, radius, .pi, .pi * 1.5)
        cairo_close_path(cr)
        cairo_clip(cr)
        cairo_set_source_rgb(cr, 0.16, 0.11, 0.24)
        cairo_paint(cr)
        let come = fadeLength > 0 ? min(1, max(0, (AgentsMiniOrb.now - fadeStart) / fadeLength)) : 1
        if come < 1, let back { lay(back, on: cr, width: width, height: height, alpha: 1) }
        if let front { lay(front, on: cr, width: width, height: height, alpha: come) }
    }

    /// Fills the area with a frame, whatever is over at the sides left out.
    private func lay(_ frame: OpaquePointer, on cr: OpaquePointer, width: Double, height: Double, alpha: Double) {
        let wide = Double(cairo_image_surface_get_width(frame))
        let tall = Double(cairo_image_surface_get_height(frame))
        let scale = max(width / wide, height / tall)
        cairo_save(cr)
        cairo_translate(cr, (width - wide * scale) / 2, (height - tall * scale) / 2)
        cairo_scale(cr, scale, scale)
        cairo_set_source_surface(cr, frame, 0, 0)
        cairo_pattern_set_filter(cairo_get_source(cr), CAIRO_FILTER_BILINEAR)
        cairo_paint_with_alpha(cr, alpha)
        cairo_restore(cr)
    }

    /// Asks for the next frame when there is one to come and somebody to see it.
    private func advance() {
        guard !isRetired, !isMaking, !isWaiting, shape > 0, gtk_widget_get_mapped(widget) != 0 else { return }
        let isStill = !RepeatingMotion.allowed
        let gap = target - shown
        let isThere = isStill || abs(gap) <= 1 / Self.steps
        let next = isThere ? target : shown + (gap > 0 ? 1 : -2.4) / Self.steps
        let ends = next >= 1
        if ends, isWhole { return }
        if isThere, !ends, front != nil, shown == next, isStill || !stirs { return }
        isMaking = true
        seed &+= 1
        let height = ends ? Self.finishedHeight : Self.frameHeight
        let width = Int(Double(height) * shape)
        let grain = isStill ? 1 : seed
        maker.async { [weak self] in
            guard let self else { return }
            let made: NeuralSurface
            if ends {
                made = PictureBirth.finished(width: width, height: height)
            } else {
                if self.birth?.width != width { self.birth = PictureBirth(width: width, height: height) }
                guard let birth = self.birth else { return }
                made = birth.frame(progress: next, seed: grain)
            }
            nonisolated(unsafe) let surface = Self.surface(from: made)
            Gtk.onMain { [weak self] in
                guard let self else { return cairo_surface_destroy(surface) }
                self.arrived(surface, at: next, isWhole: ends, isThere: isThere)
            }
        }
    }

    private func arrived(_ surface: OpaquePointer, at progress: Double, isWhole: Bool, isThere: Bool) {
        isMaking = false
        back.map(cairo_surface_destroy)
        back = front
        front = surface
        shown = progress
        self.isWhole = isWhole
        let pause = isThere ? Self.stirPause : Self.stepPause
        fadeStart = AgentsMiniOrb.now
        fadeLength = back == nil ? 0 : isWhole ? 0.5 : isThere ? pause * 0.8 : pause
        fade()
        isWaiting = true
        Gtk.after(UInt32(pause * 1000)) { [weak self] in
            Gtk.onMain { [weak self] in
                self?.isWaiting = false
                self?.advance()
            }
        }
    }

    /// Redraws until the newest frame stands alone, thirty times a second.
    private func fade() {
        guard !isRetired else { return }
        gtk_widget_queue_draw(widget)
        guard !isFading, AgentsMiniOrb.now - fadeStart < fadeLength else { return }
        isFading = true
        Gtk.after(33) { [weak self] in
            Gtk.onMain { [weak self] in
                self?.isFading = false
                self?.fade()
            }
        }
    }

    private static func surface(from source: NeuralSurface) -> OpaquePointer {
        let made = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, Int32(source.width), Int32(source.height))!
        cairo_surface_flush(made)
        let stride = Int(cairo_image_surface_get_stride(made))
        if let destination = cairo_image_surface_get_data(made) {
            source.bytes.withUnsafeBufferPointer { bytes in
                guard let base = bytes.baseAddress else { return }
                for line in 0..<source.height {
                    memcpy(destination + line * stride, base + line * source.width * 4, source.width * 4)
                }
            }
        }
        cairo_surface_mark_dirty(made)
        return made
    }
}

/// The Studio for somebody whose computer cannot make a picture yet: what it is, what it takes and one
/// button, with a picture coming out of its noise beside it as the computer is set up. Every word is
/// Core's (`FirstPicture`).
final class FirstPicturePane: @unchecked Sendable {
    static let desk = FirstPictureDesk(setups: SetupRunner.shared.desk)

    let root = gtk_overlay_new()!
    var onReady: (@Sendable (ForgeEndpoint) -> Void)?
    var onOwn: (@Sendable () -> Void)?
    var onServers: (@Sendable () -> Void)?

    private let parent: UnsafeMutablePointer<GtkWidget>
    private let page = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 36)
    private let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
    private var isNarrow: Bool?
    private let art = PictureBirthArt()
    private let title = Gtk.label("", css: "first-title", wrap: true, selectable: false)
    private let body = Gtk.label("", css: "first-body", wrap: true, selectable: false)
    private let facts = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
    private let machines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
    private let bar = gtk_progress_bar_new()!
    private let measure = Gtk.label("", css: "first-fact", wrap: true, selectable: false)
    private let note = Gtk.label("", css: "first-note", wrap: true, selectable: false)
    private var button: UnsafeMutablePointer<GtkWidget>!
    private var quiet: UnsafeMutablePointer<GtkWidget>!
    private let explain = gtk_menu_button_new()!
    private let ownLine = gtk_entry_new()!
    private let ideas = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
    private let ideasTitle = Gtk.label("", css: "first-note", wrap: true, selectable: false)
    private let life = PaneLifetime()
    private var face: FirstPicture?
    private var ideaButtons: [String: UnsafeMutablePointer<GtkWidget>] = [:]

    private static let wordsWidth: Int32 = 420
    private static let sideBySide: Int32 = 860
    /// A popover taller than the room beside its button is not shown at all.
    private static let answersHeight: Int32 = 400

    init(parent: UnsafeMutablePointer<GtkWidget>, staged: FirstPicture? = nil) {
        self.parent = parent
        build()
        show((staged ?? .looking).read(by: Self.reader))
        guard staged == nil else { return }
        Self.desk.follow(lifetime: life) { [weak self] face in
            Gtk.onMain { [weak self] in self?.heard(face) }
        }
    }

    func shutdown() {
        life.cancelAll()
        art.retire()
    }

    func focusButton() { gtk_widget_grab_focus(button) }

    /// What the page says, for the headless driver.
    var summary: String {
        guard let face else { return "-" }
        return "\(face.phase) \(face.title) | \(face.measure ?? "-") | \(face.button?.title ?? "-")"
    }

    private func build() {
        Gtk.addClass(page, "first-picture")
        button = Gtk.button("", css: ["suggested-action", "first-go"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.pressed() }
        }
        quiet = Gtk.button("", css: ["flat", "first-quiet"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.quietPressed() }
        }
        buildExplain()
        let quietRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        gtk_box_append(ptr(quietRow), explain)
        gtk_box_append(ptr(quietRow), quiet)
        Gtk.addClass(bar, "first-bar")
        for label in [title, body, measure, note, ideasTitle] { gtk_label_set_max_width_chars(op(label), label == title ? 22 : 42) }
        for part in [title, body, machines, facts, bar, measure, ideas, button!, note, quietRow] { gtk_box_append(ptr(words), part) }
        gtk_box_append(ptr(page), art.widget)
        gtk_box_append(ptr(page), words)
        buildIdeas()
        arrange(width: Self.sideBySide)
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_EXTERNAL, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_child(op(scroller), page)
        gtk_overlay_set_child(op(root), scroller)
        let gauge = gtk_drawing_area_new()!
        gtk_widget_set_can_target(gauge, 0)
        gtk_widget_set_can_focus(gauge, 0)
        gtk_overlay_add_overlay(op(root), gauge)
        let held = Gtk.WeakWidget(gauge)
        Gtk.onResize(gauge) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let gauge = held.widget else { return }
                self.arrange(width: gtk_widget_get_width(gauge))
            }
        }
    }

    /// The picture beside the words where there is room for both, and over them where there is not.
    private func arrange(width: Int32) {
        let narrow = width < Self.sideBySide
        guard width > 0, narrow != isNarrow else { return }
        isNarrow = narrow
        gtk_orientable_set_orientation(op(page), narrow ? GTK_ORIENTATION_VERTICAL : GTK_ORIENTATION_HORIZONTAL)
        gtk_box_set_spacing(ptr(page), narrow ? 24 : 36)
        gtk_widget_set_size_request(art.widget, narrow ? -1 : 280, 240)
        gtk_widget_set_valign(words, narrow ? GTK_ALIGN_START : GTK_ALIGN_CENTER)
        gtk_widget_set_size_request(words, narrow ? -1 : Self.wordsWidth, -1)
        gtk_widget_set_hexpand(words, narrow ? 1 : 0)
    }

    /// What to ask for first, two to a line, for while there is nothing to do but wait.
    private func buildIdeas() {
        gtk_box_append(ptr(ideas), ideasTitle)
        let grid = gtk_grid_new()!
        gtk_grid_set_row_spacing(ptr(grid), 8)
        gtk_grid_set_column_spacing(ptr(grid), 8)
        gtk_grid_set_column_homogeneous(ptr(grid), 1)
        for (index, idea) in FirstPictureIdea.all.enumerated() {
            let button = Gtk.button(idea.title, css: ["first-choice"]) { [weak self] in
                Gtk.onMain { [weak self] in self?.pick(idea) }
            }
            ideaButtons[idea.id] = button
            gtk_widget_set_hexpand(button, 1)
            gtk_grid_attach(ptr(grid), button, Int32(index % 2), Int32(index / 2), 1, 1)
        }
        gtk_box_append(ptr(ideas), grid)
        buildOwnLine()
        markIdeas()
    }

    /// One line for a picture of somebody's own, which asks once it is done with.
    private func buildOwnLine() {
        gtk_entry_set_placeholder_text(ptr(ownLine), FirstPictureWords.ownWords)
        tailscode_set_accessible_label(ownLine, FirstPictureWords.ownWords)
        Gtk.addClass(ownLine, "first-own")
        gtk_editable_set_text(op(ownLine), Self.asked?.own ?? "")
        Gtk.connect(UnsafeMutableRawPointer(ownLine), "activate") { [weak self] in
            Gtk.onMain { [weak self] in self?.wrote() }
        }
        let focus = gtk_event_controller_focus_new()!
        Gtk.connect(UnsafeMutableRawPointer(focus), "leave") { [weak self] in
            Gtk.onMain { [weak self] in self?.wrote() }
        }
        gtk_widget_add_controller(ownLine, focus)
        gtk_box_append(ptr(ideas), ownLine)
    }

    /// The questions somebody has before a download this long, answered beside the button that opens them.
    private func buildExplain() {
        gtk_menu_button_set_child(op(explain), Gtk.label(FirstPictureWords.howItWorks, css: "first-explain", selectable: false))
        tailscode_set_accessible_label(explain, FirstPictureWords.howItWorks)
        Gtk.addClass(explain, "flat")
        Gtk.addClass(explain, "first-quiet-menu")
        let popover = gtk_popover_new()!
        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_propagate_natural_width(op(scroller), 1)
        gtk_scrolled_window_set_propagate_natural_height(op(scroller), 1)
        gtk_scrolled_window_set_max_content_height(op(scroller), Self.answersHeight)
        gtk_scrolled_window_set_child(op(scroller), FeatureGuideView.page(FirstPictureAnswer.all(for: Self.reader)))
        gtk_popover_set_position(ptr(popover), GTK_POS_TOP)
        gtk_popover_set_child(ptr(popover), scroller)
        gtk_menu_button_set_popover(op(explain), popover)
    }

    /// Asks for an idea, or takes it back when it is the one already asked for.
    private func pick(_ idea: FirstPictureIdea) {
        gtk_editable_set_text(op(ownLine), "")
        ask(for: Self.asked?.idea == idea ? nil : .idea(idea))
    }

    /// Reads the line once it is left. An empty one takes back only what was written in it, never an idea.
    private func wrote() {
        guard face?.phase == .working else { return }
        let next = FirstPictureAsk.reading(Dialogs.entryText(ownLine))
        let asked = Self.asked
        guard next != asked, next != nil || asked?.own != nil else { return }
        ask(for: next)
    }

    private func ask(for next: FirstPictureAsk?) {
        if let next { ImageStudio.shared.follow(aspect: next.idea?.aspect ?? .square) }
        FirstPictureSteps.ask(next)
        ImageStudio.shared.setWords(next?.words ?? "")
        markIdeas()
    }

    /// Words still in the line when the machine answers wait in the box for their own press.
    private func takeUnfinished() {
        let words = Dialogs.entryText(ownLine)
        guard let half = FirstPictureAsk.reading(words), half != Self.asked else { return }
        FirstPictureSteps.ask(nil)
        ImageStudio.shared.setWords(words)
    }

    /// What is in the prompt box to be painted as soon as there is something to paint it with.
    static var asked: FirstPictureAsk? { FirstPictureAsk.standing(in: ImageStudio.shared.slot.promptDraft) }

    private static var reader: FirstPicture.Reader { FirstPicture.Reader(paintsFirst: asked != nil) }

    private func markIdeas() {
        let picked = Self.asked
        for (id, button) in ideaButtons {
            if id == picked?.idea?.id { Gtk.addClass(button, "first-choice-on") } else { gtk_widget_remove_css_class(button, "first-choice-on") }
        }
        gtk_label_set_text(
            op(ideasTitle), picked == nil ? FirstPictureWords.chooseFirst : FirstPictureWords.chosenFirst(paints: true))
    }

    private func heard(_ next: FirstPicture) {
        guard next.phase == .ready, let endpoint = next.endpoint else { return show(next.read(by: Self.reader)) }
        life.cancelAll()
        takeUnfinished()
        FirstPictureSteps.begin()
        show(next.read(by: Self.reader))
        Gtk.after(1_600) { [weak self] in
            Gtk.onMain { [weak self] in self?.onReady?(endpoint) }
        }
    }

    private func show(_ next: FirstPicture) {
        guard next != face else { return }
        let last = face
        face = next
        art.develop(to: next.develops, stirring: next.stirs)
        gtk_label_set_text(op(title), next.title)
        gtk_label_set_text(op(body), next.body)
        if last?.facts != next.facts || last?.choices != next.choices { showFacts(next) }
        gtk_widget_set_visible(bar, next.fraction == nil ? 0 : 1)
        gtk_progress_bar_set_fraction(op(bar), min(max(next.fraction ?? 0, 0), 1))
        set(measure, next.measure)
        gtk_widget_set_visible(ideas, next.phase == .working ? 1 : 0)
        set(note, next.note)
        gtk_button_set_label(ptr(button), next.button?.title ?? "")
        gtk_widget_set_visible(button, next.button == nil ? 0 : 1)
        let isWorking = next.phase == .working
        let isQuiet = next.phase == .ready || next.phase == .looking
        gtk_button_set_label(ptr(quiet), isWorking ? FirstPictureWords.stop : FirstPictureWords.ownRenderer)
        gtk_widget_set_visible(quiet, isQuiet || (isWorking && !next.canStop) ? 0 : 1)
        gtk_widget_set_visible(explain, isQuiet ? 0 : 1)
        tailscode_set_accessible_label(root, next.spoken)
    }

    private func set(_ label: UnsafeMutablePointer<GtkWidget>, _ words: String?) {
        gtk_label_set_text(op(label), words ?? "")
        gtk_widget_set_visible(label, words == nil ? 0 : 1)
    }

    private func showFacts(_ face: FirstPicture) {
        for box in [facts, machines] {
            while let child = gtk_widget_get_first_child(box) { gtk_box_remove(ptr(box), child) }
        }
        let shown = face.choices.isEmpty ? face.facts : Array(face.facts.dropFirst())
        for fact in shown {
            let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
            let mark = gtk_image_new_from_icon_name(Self.icon(fact.symbol))!
            Gtk.addClass(mark, "first-mark")
            gtk_widget_set_valign(mark, GTK_ALIGN_START)
            gtk_box_append(ptr(row), mark)
            gtk_box_append(ptr(row), Gtk.label(fact.words, css: "first-fact", wrap: true, selectable: false))
            gtk_box_append(ptr(facts), row)
        }
        gtk_widget_set_visible(facts, shown.isEmpty ? 0 : 1)
        for choice in face.choices {
            let name = [choice.name, choice.card].compactMap { $0 }.joined(separator: " · ")
            let row = Gtk.button(name, css: ["first-choice", choice.chosen ? "first-choice-on" : "first-choice-off"]) {
                Task { await Self.desk.choose(choice.id) }
            }
            gtk_box_append(ptr(machines), row)
        }
        gtk_widget_set_visible(machines, face.choices.isEmpty ? 0 : 1)
    }

    private static func icon(_ symbol: String) -> String {
        switch symbol {
        case "desktopcomputer": return "computer-symbolic"
        case "arrow.down.circle": return "folder-download-symbolic"
        case "lock": return "system-lock-screen-symbolic"
        default: return "object-select-symbolic"
        }
    }

    private func pressed() {
        guard let act = face?.button?.act else { return }
        switch act {
        case .setUp, .lookAgain: Task { await Self.desk.act(act) }
        case .addServer, .openServer: onServers?()
        case .cloud, .device, .setUpDevice, .removeDevice, .computer: break
        }
    }

    private func quietPressed() {
        guard face?.phase == .working else { return onOwn?() ?? () }
        Dialogs.confirm(
            title: FirstPictureWords.stopTitle, body: FirstPictureWords.stopBody, confirmLabel: FirstPictureWords.stop,
            parent: parent
        ) {
            Task { await Self.desk.stop() }
        }
    }
}
