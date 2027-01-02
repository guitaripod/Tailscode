import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// `settings-bench` and `updates-bench`: how Settings and Software Updates open, move and scroll, as
/// numbers. Opening is the time spent building the window before the call returns and the time to
/// its first painted frame; moving is each page shown, cold and then warm, timed to the frame that
/// shows it; scrolling glides the longest page through its whole height at a steady speed with
/// every frame stamped; searching is a few words typed into the field. Each part prints one line.
enum SettingsBench {
    static func runSettings(present: @escaping @Sendable (SettingsPage?) -> Void) {
        closeAll(titled: Localized.text("Settings"))
        let began = now()
        present(.general)
        let built = now() - began
        guard let window = toplevel(titled: Localized.text("Settings")) else {
            say("SETTINGS bench no window")
            return
        }
        let run = PageRun(window: window, present: present)
        firstFrame(of: window, since: began) { first in
            say(String(format: "SETTINGS bench open build=%.1fms first-frame=%.1fms", built, first))
            Gtk.after(1200) { run.step(0) }
        }
    }

    static func runUpdates(present: @escaping @Sendable () -> Void) {
        closeAll(titled: Localized.text("Software Updates"))
        let began = now()
        present()
        let built = now() - began
        guard let window = toplevel(titled: Localized.text("Software Updates")) else {
            say("UPDATES bench no window")
            return
        }
        let held = Gtk.WeakWidget(window)
        firstFrame(of: window, since: began) { first in
            say(String(format: "UPDATES bench open build=%.1fms first-frame=%.1fms", built, first))
            Gtk.after(1200) {
                guard let window = held.widget else { return }
                scroll(window, label: "UPDATES", seconds: 4) {}
            }
        }
    }

    /// A turn's pictures: how soon the feed is up, how evenly it runs while its pictures land and a model's
    /// words arrive, and then how it scrolls. The first is measured for `seconds`, long enough for the words.
    static func runFeed(
        in window: UnsafeMutablePointer<GtkWidget>, seconds: Int, open: () -> Void,
        summary: @escaping @Sendable () -> String
    ) {
        guard tailscode_frame_meter_start(window) != 0 else { return say("FEED bench no meter") }
        let held = Gtk.WeakWidget(window)
        let began = now()
        open()
        let built = now() - began
        firstFrame(of: window, since: began) { first in
            say(String(format: "FEED bench open build=%.1fms first-frame=%.1fms", built, first))
        }
        Gtk.after(UInt32(seconds * 1000)) {
            say("FEED bench arriving " + meterLine() + " | " + summary())
            guard let window = held.widget else { return }
            scroll(window, label: "FEED", seconds: 6) { say("FEED bench scrolled " + summary()) }
        }
    }

    /// Every page shown twice, cold then warm, each timed from the call to the frame that shows it,
    /// with the window's frames stamped across the whole walk; then the longest page glides and the
    /// search is typed.
    private final class PageRun: @unchecked Sendable {
        let held: Gtk.WeakWidget
        let present: @Sendable (SettingsPage?) -> Void
        let order = SettingsPage.allCases + SettingsPage.allCases
        var lines: [String] = []
        var meterOn = false

        init(window: UnsafeMutablePointer<GtkWidget>, present: @escaping @Sendable (SettingsPage?) -> Void) {
            held = Gtk.WeakWidget(window)
            self.present = present
        }

        func step(_ index: Int) {
            guard let window = held.widget else { return }
            if index == 0 { meterOn = tailscode_frame_meter_start(window) != 0 }
            guard index < order.count else {
                finish()
                return
            }
            let page = order[index]
            let began = now()
            choose(page)
            let built = now() - began
            let run = self
            firstFrame(of: window, since: began) { first in
                let pass = index < SettingsPage.allCases.count ? "cold" : "warm"
                run.lines.append(String(format: "%@:%@=%.1f/%.1f", pass, page.rawValue, built, first))
                Gtk.after(450) { run.step(index + 1) }
            }
        }

        /// Picks the page the way a click does, through the sidebar's selection, and falls back
        /// to asking the window when no shell is open.
        private func choose(_ page: SettingsPage) {
            guard let shell = SettingsWindow.openShell, let row = shell.sidebarRow(page),
                let sidebar = gtk_widget_get_parent(row)
            else {
                present(page)
                return
            }
            gtk_list_box_select_row(op(UnsafeMutableRawPointer(sidebar)), ptr(row))
        }

        private func finish() {
            let frames = meterOn ? meterLine() : "no meter"
            say("SETTINGS bench pages " + lines.joined(separator: " ") + " | " + frames)
            say("SETTINGS bench builds " + builds())
            let run = self
            Gtk.after(600) {
                run.present(.keyboard)
                Gtk.after(900) {
                    guard let window = run.held.widget else { return }
                    scroll(window, label: "SETTINGS", seconds: 4) { search() }
                }
            }
        }
    }

    /// What each page costs to build on its own, every widget type already met, so the number is
    /// the page's rows and the defaults they read rather than a first-time cost.
    private static func builds() -> String {
        guard let window = toplevel(titled: Localized.text("Settings")) else { return "no window" }
        let context = SettingsContext(
            window: Gtk.WeakWidget(window), onLayoutChanged: {}, onShortcutsChanged: {},
            onShowCheatsheet: {}, onOrbChanged: {}, onUsageKeysChanged: {}, onServersChanged: {},
            onOpenUpdates: {}, isPaneShown: { _ in true }, setPaneShown: { _, _ in })
        return SettingsPage.allCases.map { page in
            let began = now()
            let widget = page.build(context)
            let spent = now() - began
            let held = g_object_ref_sink(UnsafeMutableRawPointer(widget))
            g_object_unref(held)
            return String(format: "%@=%.1f", page.rawValue, spent)
        }.joined(separator: " ")
    }

    /// Glides the tallest scroller in the window from its top to its end and back at 1600 px/s.
    private static func scroll(
        _ window: UnsafeMutablePointer<GtkWidget>, label: String, seconds: Double,
        then: @escaping @Sendable () -> Void
    ) {
        guard let scroller = tallestScroller(in: window),
            let adjustment = gtk_scrolled_window_get_vadjustment(op(UnsafeMutableRawPointer(scroller)))
        else {
            say("\(label) bench scroll nothing to scroll")
            then()
            return
        }
        let span = gtk_adjustment_get_upper(adjustment) - gtk_adjustment_get_page_size(adjustment)
        guard span > 1, tailscode_frame_meter_start(window) != 0 else {
            say("\(label) bench scroll span=\(Int(span))")
            then()
            return
        }
        let glide = Glide(adjustment: adjustment, span: span, seconds: seconds) {
            say(String(format: "%@ bench scroll span=%.0fpx ", label, span) + meterLine())
            then()
        }
        let box = Unmanaged.passRetained(glide).toOpaque()
        _ = Gtk.releaseInstalled
        _ = tailscode_add_owned_tick(
            scroller,
            { raw in
                guard let raw else { return 0 }
                return Unmanaged<Glide>.fromOpaque(raw).takeUnretainedValue().tick() ? 1 : 0
            }, box)
    }

    private final class Glide: @unchecked Sendable {
        let adjustment: UnsafeMutablePointer<GtkAdjustment>
        let span: Double
        let seconds: Double
        let done: @Sendable () -> Void
        var start = 0.0

        init(
            adjustment: UnsafeMutablePointer<GtkAdjustment>, span: Double, seconds: Double,
            done: @escaping @Sendable () -> Void
        ) {
            self.adjustment = adjustment
            self.span = span
            self.seconds = seconds
            self.done = done
            g_object_ref(UnsafeMutableRawPointer(adjustment))
        }

        deinit { g_object_unref(UnsafeMutableRawPointer(adjustment)) }

        func tick() -> Bool {
            let time = now()
            if start == 0 { start = time }
            let elapsed = (time - start) / 1000
            guard elapsed < seconds else {
                gtk_adjustment_set_value(adjustment, 0)
                done()
                return false
            }
            let travelled = (elapsed * 1600).truncatingRemainder(dividingBy: span * 2)
            gtk_adjustment_set_value(adjustment, travelled <= span ? travelled : span * 2 - travelled)
            return true
        }
    }

    private static func search() {
        guard let shell = SettingsWindow.openShell else {
            say("SETTINGS bench search no shell")
            return
        }
        var parts: [String] = []
        for words in ["v", "vim", "notif", "theme", "zzqx"] {
            let began = now()
            let found = shell.search(words)
            parts.append(String(format: "%@=%.1fms/%d", words, now() - began, found.count))
        }
        let began = now()
        shell.search("")
        parts.append(String(format: "clear=%.1fms", now() - began))
        say("SETTINGS bench search " + parts.joined(separator: " "))
    }

    private static func meterLine() -> String {
        let capacity = 65536
        var gaps = [Double](repeating: 0, count: capacity)
        var cycles = [Double](repeating: 0, count: capacity)
        var layouts = [Double](repeating: 0, count: capacity)
        var cpu = 0.0
        var elapsed = 0.0
        var refresh = 0.0
        let count = Int(
            tailscode_frame_meter_stop(&gaps, &cycles, &layouts, Int32(capacity), &cpu, &elapsed, &refresh))
        let gap = Array(gaps.prefix(count)).sorted()
        let cost = Array(cycles.prefix(count)).sorted()
        let laid = Array(layouts.prefix(count)).sorted()
        func at(_ values: [Double], _ fraction: Double) -> Double {
            values.isEmpty ? 0 : values[min(values.count - 1, Int(Double(values.count) * fraction))]
        }
        let target = refresh > 0 ? refresh : 16.67
        let late = gap.filter { $0 > target * 1.5 }.count
        return String(
            format:
                "frames=%d fps=%.1f refresh=%.2f gap p50=%.2f p99=%.2f max=%.2f late=%d cycle p50=%.2f p99=%.2f max=%.2f layout p99=%.2f max=%.2f cpu=%.0fms/s",
            count + 1, Double(count) / max(elapsed, 0.001), refresh, at(gap, 0.5), at(gap, 0.99),
            gap.last ?? 0, late, at(cost, 0.5), at(cost, 0.99), cost.last ?? 0, at(laid, 0.99),
            laid.last ?? 0, cpu / max(elapsed, 0.001))
    }

    /// Calls back with the milliseconds from `since` to the end of the next frame the window's
    /// clock paints.
    private static func firstFrame(
        of window: UnsafeMutablePointer<GtkWidget>, since: Double,
        _ done: @escaping @Sendable (Double) -> Void
    ) {
        guard let clock = gtk_widget_get_frame_clock(window) else {
            done(-1)
            return
        }
        let once = Once()
        Gtk.connect(UnsafeMutableRawPointer(clock), "after-paint") {
            guard once.take() else { return }
            done(now() - since)
        }
        gtk_widget_queue_draw(window)
    }

    private final class Once: @unchecked Sendable {
        private var taken = false
        func take() -> Bool {
            guard !taken else { return false }
            taken = true
            return true
        }
    }

    private static func tallestScroller(in root: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        var best: (UnsafeMutablePointer<GtkWidget>, Double)?
        var pending = [root]
        while let widget = pending.popLast() {
            if gtk_widget_get_mapped(widget) != 0, SettingsSearch.isA(widget, gtk_scrolled_window_get_type()),
                let adjustment = gtk_scrolled_window_get_vadjustment(op(UnsafeMutableRawPointer(widget)))
            {
                let span = gtk_adjustment_get_upper(adjustment) - gtk_adjustment_get_page_size(adjustment)
                if span > (best?.1 ?? 0) { best = (widget, span) }
            }
            var child = gtk_widget_get_first_child(widget)
            while let current = child {
                pending.append(current)
                child = gtk_widget_get_next_sibling(current)
            }
        }
        return best?.0
    }

    private static func toplevel(titled title: String) -> UnsafeMutablePointer<GtkWidget>? {
        guard let list = gtk_window_list_toplevels() else { return nil }
        defer { g_list_free(list) }
        var node: UnsafeMutablePointer<GList>? = list
        while let current = node {
            if let data = current.pointee.data {
                let widget = data.assumingMemoryBound(to: GtkWidget.self)
                if let raw = gtk_window_get_title(ptr(UnsafeMutableRawPointer(widget))),
                    String(cString: raw) == title, gtk_widget_get_visible(widget) != 0
                {
                    return widget
                }
            }
            node = current.pointee.next
        }
        return nil
    }

    private static func closeAll(titled title: String) {
        while let window = toplevel(titled: title) { gtk_window_destroy(ptr(window)) }
    }

    private static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

    private static func say(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
        AppLog.write(.ui, line)
    }
}
