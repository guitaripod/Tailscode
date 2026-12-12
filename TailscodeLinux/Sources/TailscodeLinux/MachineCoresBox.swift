import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// One change to the second switch: each field alone, nil leaves it as it is.
struct CoreAwayChange: Sendable {
    var enabled: Bool?
    var after: Int?
    var onLock: Bool?
    var holds: Bool?
}

/// A server's cores, drawn the way every client draws them (`MachineCoresReading`): one bar per
/// core, fast first, as tall as it measured, in the accent where agents may run; the switch that
/// leaves the fast ones free and how many of them to lend; the second switch with its time and
/// what counts as away; the measured sentence and Measure. While the machine measures, a light
/// sweeps the bars at the pace it times them, and when the answer lands each bar grows to its
/// height a moment after its neighbour.
final class MachineCoresBox: @unchecked Sendable {
    var onToggle: ((Bool) -> Void)?
    var onMeasure: (() -> Void)?
    var onAway: ((CoreAwayChange) -> Void)?
    var onLend: ((Int) -> Void)?
    var onGame: ((Bool) -> Void)?

    let widget: UnsafeMutablePointer<GtkWidget>

    private let toggle = gtk_switch_new()!
    private let canvas = AgentsCanvas(width: -1, height: Int32(MachineCoresBox.height))
    private let fastLabel = Gtk.label("", css: "dim", selectable: false)
    private let efficientLabel = Gtk.label("", css: "dim", selectable: false)
    private let detailLabel = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private let measurementLabel = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private let measureButton: UnsafeMutablePointer<GtkWidget>
    private let lendSection = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
    private var lendPicker: UnsafeMutablePointer<GtkWidget>
    private let lendRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
    private let lendDetail = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private var lendChoices: [Int] = []
    private let awaySection = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
    private let awayToggle = gtk_switch_new()!
    private let afterRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
    private var awayAfter: UnsafeMutablePointer<GtkWidget>
    private var afterChoices: [Int] = []
    private let awayChoices = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
    private let lockToggle = gtk_switch_new()!
    private let holdsToggle = gtk_switch_new()!
    private let holdsFixed = Gtk.label(MachineCoresReading.holdsFixed, css: "dim", wrap: true, selectable: false)
    private let awayDetail = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private let awayStatus = Gtk.label("", wrap: true, selectable: false)
    private let gameSection = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
    private let gameToggle = gtk_switch_new()!
    private let gameStatus = Gtk.label("", css: "accent", wrap: true, selectable: false)
    private var cores: MachineCores?
    private var bars: [MachineCoresReading.Bar] = []
    private var shown: [Double] = []
    private var grownFrom: [Double] = []
    private var growStart: Double?
    private var scanStart: Double?
    private var animating = false
    private var applying = false
    fileprivate static let height = 52.0

    init() {
        let root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        widget = root
        gtk_widget_set_hexpand(root, 1)
        measureButton = Gtk.button(Localized.text("Measure")) {}
        awayAfter = Self.dropdown([])
        lendPicker = Self.dropdown([])

        gtk_box_append(ptr(root), Self.line(MachineCoresReading.toggle, control: toggle, strong: true))

        canvas.paint = { [weak self] cr, width, height in self?.paint(cr, width: width, height: height) }
        gtk_widget_set_hexpand(canvas.layer.widget, 1)
        gtk_box_append(ptr(root), canvas.layer.widget)

        let groups = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_label_set_xalign(op(fastLabel), 0)
        gtk_widget_set_hexpand(fastLabel, 1)
        gtk_label_set_xalign(op(efficientLabel), 1)
        gtk_box_append(ptr(groups), fastLabel)
        gtk_box_append(ptr(groups), efficientLabel)
        gtk_box_append(ptr(root), groups)

        gtk_label_set_xalign(op(detailLabel), 0)
        gtk_box_append(ptr(root), detailLabel)
        buildLend(in: root)
        buildAway(in: root)
        buildGame(in: root)

        let footer = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        gtk_label_set_xalign(op(measurementLabel), 0)
        gtk_widget_set_hexpand(measurementLabel, 1)
        gtk_widget_set_valign(measureButton, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(footer), measurementLabel)
        gtk_box_append(ptr(footer), measureButton)
        gtk_box_append(ptr(root), footer)

        Gtk.connect(UnsafeMutableRawPointer(measureButton), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.onMeasure?() }
        }
        Gtk.onNotify(UnsafeMutableRawPointer(toggle), property: "active") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.applying else { return }
                self.onToggle?(gtk_switch_get_active(op(self.toggle)) != 0)
            }
        }
    }

    /// A setting's line: its words on the left, its control on the right, centred on each other.
    private static func line(
        _ title: String, control: UnsafeMutablePointer<GtkWidget>, strong: Bool = false,
        into row: UnsafeMutablePointer<GtkWidget>? = nil
    ) -> UnsafeMutablePointer<GtkWidget> {
        let line = row ?? Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let label = Gtk.label(title, css: strong ? "row-title" : nil, wrap: true, selectable: false)
        gtk_widget_set_hexpand(label, 1)
        gtk_label_set_xalign(op(label), 0)
        gtk_widget_set_valign(control, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(control, title)
        gtk_box_append(ptr(line), label)
        gtk_box_append(ptr(line), control)
        return line
    }

    /// Game mode under both: its own switch, what it does, and the live line naming the game.
    private func buildGame(in root: UnsafeMutablePointer<GtkWidget>) {
        gtk_box_append(ptr(gameSection), Self.line(MachineCoresReading.gameToggle, control: gameToggle, strong: true))
        let detail = Gtk.label(MachineCoresReading.gameDetail, css: "dim", wrap: true, selectable: false)
        gtk_label_set_xalign(op(detail), 0)
        gtk_label_set_xalign(op(gameStatus), 0)
        gtk_box_append(ptr(gameSection), detail)
        gtk_box_append(ptr(gameSection), gameStatus)
        gtk_widget_set_margin_top(gameSection, 10)
        gtk_widget_set_visible(gameSection, 0)
        gtk_box_append(ptr(root), gameSection)
        Gtk.onNotify(UnsafeMutableRawPointer(gameToggle), property: "active") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.applying else { return }
                self.onGame?(gtk_switch_get_active(op(self.gameToggle)) != 0)
            }
        }
    }

    private func applyGame(_ cores: MachineCores) {
        let shown = MachineCoresReading.showsGame(cores)
        gtk_widget_set_visible(gameSection, shown ? 1 : 0)
        guard shown, let game = cores.game else { return }
        gtk_switch_set_active(op(gameToggle), game.enabled ? 1 : 0)
        let status = MachineCoresReading.gameStatus(cores)
        gtk_label_set_text(op(gameStatus), status ?? "")
        gtk_widget_set_visible(gameStatus, status == nil ? 0 : 1)
    }

    /// The fast cores agents may borrow while the person is here, under the first switch.
    private func buildLend(in root: UnsafeMutablePointer<GtkWidget>) {
        _ = Self.line(MachineCoresReading.lendTitle, control: lendPicker, into: lendRow)
        gtk_box_append(ptr(lendSection), lendRow)
        gtk_label_set_xalign(op(lendDetail), 0)
        gtk_box_append(ptr(lendSection), lendDetail)
        gtk_widget_set_margin_top(lendSection, 6)
        gtk_widget_set_visible(lendSection, 0)
        gtk_box_append(ptr(root), lendSection)
        watchLend()
    }

    private func watchLend() {
        Gtk.onNotify(UnsafeMutableRawPointer(lendPicker), property: "selected") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.applying else { return }
                let index = Int(gtk_drop_down_get_selected(op(self.lendPicker)))
                guard self.lendChoices.indices.contains(index) else { return }
                self.onLend?(self.lendChoices[index])
            }
        }
    }

    /// The second switch under the first: its words, how long counts as away, whether a lock and
    /// a screen held awake count, and the live line that says when agents have every core.
    private func buildAway(in root: UnsafeMutablePointer<GtkWidget>) {
        gtk_box_append(ptr(awaySection), Self.line(MachineCoresReading.awayToggle, control: awayToggle, strong: true))
        gtk_label_set_xalign(op(awayDetail), 0)
        gtk_label_set_xalign(op(awayStatus), 0)
        gtk_box_append(ptr(awaySection), awayDetail)
        gtk_box_append(ptr(awaySection), awayStatus)

        _ = Self.line(MachineCoresReading.awayAfterTitle, control: awayAfter, into: afterRow)
        gtk_box_append(ptr(awayChoices), afterRow)
        gtk_box_append(ptr(awayChoices), Self.line(MachineCoresReading.lockToggle, control: lockToggle))
        gtk_box_append(ptr(awayChoices), Self.line(MachineCoresReading.holdsToggle, control: holdsToggle))
        gtk_label_set_xalign(op(holdsFixed), 0)
        gtk_box_append(ptr(awayChoices), holdsFixed)
        Gtk.addClass(awayChoices, "cores-choices")
        gtk_widget_set_margin_start(awayChoices, 14)
        gtk_widget_set_margin_top(awayChoices, 2)
        gtk_box_append(ptr(awaySection), awayChoices)

        gtk_widget_set_margin_top(awaySection, 10)
        gtk_widget_set_visible(awaySection, 0)
        gtk_box_append(ptr(root), awaySection)

        for which in AwaySwitch.allCases { watch(which) }
        watchAfter()
    }

    private enum AwaySwitch: CaseIterable {
        case enabled, lock, holds
    }

    private func toggle(_ which: AwaySwitch) -> UnsafeMutablePointer<GtkWidget> {
        switch which {
        case .enabled: return awayToggle
        case .lock: return lockToggle
        case .holds: return holdsToggle
        }
    }

    private func watch(_ which: AwaySwitch) {
        Gtk.onNotify(UnsafeMutableRawPointer(toggle(which)), property: "active") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.applying else { return }
                let on = gtk_switch_get_active(op(self.toggle(which))) != 0
                switch which {
                case .enabled: self.onAway?(CoreAwayChange(enabled: on))
                case .lock: self.onAway?(CoreAwayChange(onLock: on))
                case .holds: self.onAway?(CoreAwayChange(holds: on))
                }
            }
        }
    }

    private func watchAfter() {
        Gtk.onNotify(UnsafeMutableRawPointer(awayAfter), property: "selected") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, !self.applying else { return }
                let index = Int(gtk_drop_down_get_selected(op(self.awayAfter)))
                guard self.afterChoices.indices.contains(index) else { return }
                self.onAway?(CoreAwayChange(after: self.afterChoices[index]))
            }
        }
    }

    /// A picker in place of `old` holding `labels`, for when the choices it offers changed.
    private static func refill(
        _ old: UnsafeMutablePointer<GtkWidget>, in row: UnsafeMutablePointer<GtkWidget>, labels: [String]
    ) -> UnsafeMutablePointer<GtkWidget> {
        let fresh = dropdown(labels)
        gtk_widget_set_valign(fresh, GTK_ALIGN_CENTER)
        gtk_box_insert_child_after(ptr(row), fresh, gtk_widget_get_prev_sibling(old))
        gtk_box_remove(ptr(row), old)
        return fresh
    }

    private func applyLend(_ cores: MachineCores) {
        let shown = MachineCoresReading.showsLend(cores)
        gtk_widget_set_visible(lendSection, shown ? 1 : 0)
        guard shown else { return }
        let choices = MachineCoresReading.lendChoices(cores)
        if choices != lendChoices {
            lendChoices = choices
            lendPicker = Self.refill(lendPicker, in: lendRow, labels: choices.map(MachineCoresReading.lendLabel))
            watchLend()
            tailscode_set_accessible_label(lendPicker, MachineCoresReading.lendTitle)
        }
        gtk_drop_down_set_selected(op(lendPicker), UInt32(choices.firstIndex(of: cores.lend ?? 0) ?? 0))
        gtk_label_set_text(op(lendDetail), MachineCoresReading.lendDetail(cores))
    }

    private func applyAway(_ cores: MachineCores) {
        let shown = MachineCoresReading.showsAway(cores)
        gtk_widget_set_visible(awaySection, shown ? 1 : 0)
        guard shown, let away = cores.away else { return }
        let choices = MachineCoresReading.afterChoices(cores)
        if choices != afterChoices {
            afterChoices = choices
            awayAfter = Self.refill(awayAfter, in: afterRow, labels: choices.map(MachineCoresReading.afterLabel))
            watchAfter()
            tailscode_set_accessible_label(awayAfter, MachineCoresReading.awayAfterTitle)
        }
        gtk_switch_set_active(op(awayToggle), away.enabled ? 1 : 0)
        let nearest = choices.min { abs($0 - away.after) < abs($1 - away.after) } ?? away.after
        gtk_drop_down_set_selected(op(awayAfter), UInt32(choices.firstIndex(of: nearest) ?? 0))
        gtk_switch_set_active(op(lockToggle), away.countsLock ? 1 : 0)
        gtk_switch_set_active(op(holdsToggle), away.countsHolds ? 1 : 0)
        gtk_widget_set_visible(awayChoices, away.enabled ? 1 : 0)
        let choosing = MachineCoresReading.showsAwayChoices(cores)
        gtk_widget_set_visible(gtk_widget_get_parent(lockToggle), choosing ? 1 : 0)
        gtk_widget_set_visible(gtk_widget_get_parent(holdsToggle), choosing ? 1 : 0)
        let adjustable = MachineCoresReading.holdsAdjustable(cores)
        gtk_widget_set_sensitive(holdsToggle, adjustable ? 1 : 0)
        gtk_widget_set_visible(holdsFixed, choosing && !adjustable ? 1 : 0)
        gtk_label_set_text(op(awayDetail), MachineCoresReading.awayDetail(cores))
        let status = MachineCoresReading.awayStatus(cores)
        gtk_label_set_text(op(awayStatus), status ?? "")
        gtk_widget_set_visible(awayStatus, status == nil ? 0 : 1)
        Gtk.setTone(awayStatus, away.isAway ? "accent" : "dim", from: ["accent", "dim"])
    }

    private static func dropdown(_ items: [String]) -> UnsafeMutablePointer<GtkWidget> {
        var pointers: [UnsafePointer<CChar>?] = items.map { UnsafePointer(strdup($0)) }
        pointers.append(nil)
        let widget = pointers.withUnsafeBufferPointer { buffer in
            gtk_drop_down_new_from_strings(buffer.baseAddress)!
        }
        for pointer in pointers where pointer != nil {
            free(UnsafeMutableRawPointer(mutating: pointer))
        }
        return widget
    }

    /// One answer painted in. Bars that were measured before keep their place and grow or shrink
    /// to the new heights; a first measurement grows them from the even unmeasured line.
    func apply(_ cores: MachineCores) {
        let wasMeasured = self.cores?.probe?.at
        self.cores = cores
        applying = true
        gtk_switch_set_active(op(toggle), cores.yielding ? 1 : 0)
        applying = false
        gtk_label_set_text(op(fastLabel), MachineCoresReading.groupLabel(efficient: false, cores))
        gtk_label_set_text(op(efficientLabel), MachineCoresReading.groupLabel(efficient: true, cores))
        gtk_label_set_text(op(detailLabel), MachineCoresReading.detail(cores))
        gtk_label_set_text(op(measurementLabel), MachineCoresReading.measurement(cores))
        Gtk.setTone(measurementLabel, "dim", from: ["dim", "glyph-error"])
        gtk_button_set_label(ptr(measureButton), MachineCoresReading.measure(cores))
        gtk_widget_set_sensitive(measureButton, 1)
        tailscode_set_accessible_label(canvas.layer.widget, MachineCoresReading.accessibility(cores))
        applying = true
        applyLend(cores)
        applyAway(cores)
        applyGame(cores)
        applying = false
        bars = MachineCoresReading.bars(cores)
        scanStart = nil
        if shown.count != bars.count { shown = bars.map { _ in MachineCoresReading.unmeasuredHeight } }
        if cores.probe?.at != wasMeasured, cores.probe != nil {
            grownFrom = shown
            growStart = CascadePainter.now
            run()
        } else if growStart == nil {
            shown = bars.map(\.height)
        }
        canvas.redraw()
    }

    /// The press was taken: the switch and the button wait, and the sweep starts.
    func beginMeasuring() {
        gtk_button_set_label(ptr(measureButton), MachineCoresReading.measuring)
        gtk_widget_set_sensitive(measureButton, 0)
        scanStart = CascadePainter.now
        run()
    }

    func showFailed() {
        scanStart = nil
        gtk_label_set_text(op(measurementLabel), MachineCoresReading.failed)
        Gtk.setTone(measurementLabel, "glyph-error", from: ["dim", "glyph-error"])
        if let cores { gtk_button_set_label(ptr(measureButton), MachineCoresReading.measure(cores)) }
        gtk_widget_set_sensitive(measureButton, 1)
        canvas.redraw()
    }

    private final class Link: @unchecked Sendable {
        weak var box: MachineCoresBox?
        init(_ box: MachineCoresBox) { self.box = box }
    }

    /// Frames from the display's own clock for as long as something moves, and none after.
    private func run() {
        guard !animating else { return }
        animating = true
        _ = Gtk.releaseInstalled
        _ = tailscode_add_owned_tick(
            canvas.layer.widget,
            { raw in
                guard let raw, let box = Unmanaged<Link>.fromOpaque(raw).takeUnretainedValue().box
                else { return 0 }
                return box.frame() ? 1 : 0
            }, Unmanaged.passRetained(Link(self)).toOpaque())
    }

    private func frame() -> Bool {
        let now = CascadePainter.now
        var moving = scanStart != nil
        if let growStart {
            let stagger = Self.seconds(MachineCoresReading.growStagger)
            let duration = Self.seconds(MachineCoresReading.growDuration)
            var done = true
            for index in bars.indices where index < grownFrom.count {
                let t = min(1, max(0, (now - growStart - Double(index) * stagger) / duration))
                if t < 1 { done = false }
                let eased = 1 - pow(1 - t, 3)
                shown[index] = grownFrom[index] + (bars[index].height - grownFrom[index]) * eased
            }
            if done { self.growStart = nil } else { moving = true }
        }
        canvas.redraw()
        if !moving { animating = false }
        return moving
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private func paint(_ cr: OpaquePointer, width: Double, height: Double) {
        guard !bars.isEmpty else { return }
        let inks = AgentsInks()
        let gaps = bars.dropFirst().reduce(0.0) { $0 + ($1.startsKind ? 12 : $1.startsCore ? 4 : 2) }
        let barWidth = max(2, (width - gaps) / Double(bars.count))
        let radius = min(3, barWidth / 2)
        let scanning = scanStart.map { Int((CascadePainter.now - $0) / Self.seconds(MachineCoresReading.scanStep)) % bars.count }
        var x = 0.0
        for (index, bar) in bars.enumerated() {
            if index > 0 { x += bar.startsKind ? 12 : bar.startsCore ? 4 : 2 }
            inks.text.set(cr, alpha: 0.06)
            BrainPainter.round(cr, x, 0, barWidth, height, radius)
            cairo_fill(cr)
            var level = index < shown.count ? shown[index] : bar.height
            var alpha = bar.isAgents ? (bar.measured ? 1 : 0.55) : 0.3
            if let scanning {
                let behind = (scanning - index + bars.count) % bars.count
                if behind < 3 {
                    let glow = 1 - Double(behind) / 3
                    level = max(level, 0.35 + 0.65 * glow)
                    alpha = max(alpha, glow)
                }
            }
            let ink = bar.isAgents || scanning != nil ? inks.live : inks.quiet
            ink.set(cr, alpha: alpha)
            let barHeight = max(radius * 2, level * height)
            BrainPainter.round(cr, x, height - barHeight, barWidth, barHeight, radius)
            cairo_fill(cr)
            x += barWidth
        }
    }
}
