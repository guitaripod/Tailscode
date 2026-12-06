import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A server's cores, drawn the way every client draws them (`MachineCoresReading`): one bar per
/// core, fast first, as tall as it measured, in the accent where agents may run; the switch that
/// leaves the fast ones free; the measured sentence and Measure. While the machine measures, a
/// light sweeps the bars at the pace it times them, and when the answer lands each bar grows to
/// its height a moment after its neighbour.
final class MachineCoresBox: @unchecked Sendable {
    var onToggle: ((Bool) -> Void)?
    var onMeasure: (() -> Void)?

    let widget: UnsafeMutablePointer<GtkWidget>

    private let toggle = gtk_switch_new()!
    private let canvas = AgentsCanvas(width: -1, height: Int32(MachineCoresBox.height))
    private let fastLabel = Gtk.label("", css: "dim", selectable: false)
    private let efficientLabel = Gtk.label("", css: "dim", selectable: false)
    private let detailLabel = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private let measurementLabel = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private let measureButton: UnsafeMutablePointer<GtkWidget>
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

        let header = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let title = Gtk.label(MachineCoresReading.title, css: "row-title", selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_label_set_xalign(op(title), 0)
        let toggleLabel = Gtk.label(MachineCoresReading.toggle, selectable: false)
        gtk_widget_set_valign(toggle, GTK_ALIGN_CENTER)
        tailscode_set_accessible_label(toggle, MachineCoresReading.toggle)
        gtk_box_append(ptr(header), title)
        gtk_box_append(ptr(header), toggleLabel)
        gtk_box_append(ptr(header), toggle)
        gtk_box_append(ptr(root), header)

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
