import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The wake-up the runner is given: a drain request from any thread becomes one frame tick on the
/// main loop, and nothing else. It holds the pane weakly, so a runner outliving its pane for a
/// moment wakes nothing.
final class PreviewClock: HostClock, @unchecked Sendable {
    nonisolated(unsafe) weak var pane: PreviewPane?

    func now() -> TimeInterval { Double(g_get_monotonic_time()) / 1_000_000 }

    func requestDrain() {
        Gtk.onMain { [weak self] in self?.pane?.wake() }
    }
}

/// What a failed build looks like over a picture: the headline, the first problem in mono ink, and
/// the one button that hands it to the agent.
final class PreviewBanner: @unchecked Sendable {
    let widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
    var onAsk: (@Sendable () -> Void)?
    private let headline = Gtk.label("", css: "preview-banner-title", wrap: true, selectable: false)
    private let problemLabel = Gtk.label("", css: "preview-problem", wrap: true, selectable: true)
    private(set) var problem = ""

    init() {
        Gtk.addClass(widget, "preview-banner")
        gtk_widget_set_visible(widget, 0)
        let ask = Gtk.button(Localized.text("Ask the agent to fix it"), css: ["preview-chip"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.onAsk?() }
        }
        gtk_widget_set_halign(ask, GTK_ALIGN_START)
        if let child = gtk_button_get_child(ptr(ask)) {
            gtk_label_set_wrap(op(child), 1)
            gtk_label_set_wrap_mode(op(child), PANGO_WRAP_WORD_CHAR)
            gtk_label_set_max_width_chars(op(child), 14)
            gtk_label_set_justify(op(child), GTK_JUSTIFY_CENTER)
        }
        PreviewPane.capWidth(headline, 30)
        PreviewPane.capWidth(problemLabel, 36)
        gtk_box_append(ptr(widget), headline)
        gtk_box_append(ptr(widget), problemLabel)
        gtk_box_append(ptr(widget), ask)
    }

    func show(headline text: String, problem line: String?) {
        gtk_label_set_text(op(headline), text)
        problem = line ?? ""
        gtk_label_set_text(op(problemLabel), problem)
        gtk_widget_set_visible(problemLabel, problem.isEmpty ? 0 : 1)
    }
}

