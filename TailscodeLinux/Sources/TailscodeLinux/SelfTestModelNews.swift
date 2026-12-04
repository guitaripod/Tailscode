import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// Catalog news in a real popover over the demo fleet: the strip says each line with its
    /// presses, a press on Add to party fills the hollow slot and takes the line away, a close
    /// takes a line away for good, the pill's spark is lit until the party has been shown, and the
    /// chooser leads with the New section. The device's party and news are put aside and put back.
    static func checkModelNews() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        var claims = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("model news: \(label)") }
            claims += 1
        }
        func pump(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                while g_main_context_iteration(nil, 0) != 0 {}
                usleep(4000)
            }
        }
        MatrixTheme.install()
        PartyDemo.seed()
        ModelNewsDemo.plant()
        defer {
            ModelNewsDemo.restore()
            PartyDemo.restore()
            SettingsFile.capture()
        }

        let lines = PartyDemo.inputs().news()
        try expect(lines.count == 3, "three lines are read: \(lines.map(\.title))")
        try expect(
            lines.map(\.detail) == [
                "New on arch · newer than GLM-4.6 Air", "Replaces Kimi K2.5 on arch",
                "Gone from arch · slot 5 ran it",
            ], "each line says what happened where: \(lines.map(\.detail))")
        try expect(
            lines.map { $0.primary?.title ?? "-" } == ["Try it", "Try it", "Pick another"],
            "a newer model is tried and a slot whose model left picks another")
        try expect(ModelNews.hasUnseen(), "the spark is lit before the party is shown")

        let window = gtk_window_new()!
        gtk_window_set_default_size(ptr(UnsafeMutableRawPointer(window)), 720, 700)
        let host = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_window_set_child(ptr(UnsafeMutableRawPointer(window)), host)
        defer { gtk_window_destroy(ptr(UnsafeMutableRawPointer(window))) }
        let party = PartyPopover(hooks: PartyDemo.hooks { _ in })
        let shell = party.prepare()
        defer { party.retire() }
        gtk_box_append(ptr(host), shell)
        gtk_window_present(ptr(UnsafeMutableRawPointer(window)))
        pump(0.4)
        try expect(!ModelNews.hasUnseen(), "showing the party puts the spark out")
        guard let strip = party.newsBox else { throw SelfTestFailure("model news: no strip") }
        func rows() -> Int {
            var count = 0
            var child = gtk_widget_get_first_child(strip)
            while let widget = child {
                if gtk_widget_has_css_class(widget, "party-news-row") != 0 { count += 1 }
                child = gtk_widget_get_next_sibling(widget)
            }
            return count
        }
        try expect(gtk_widget_get_visible(strip) != 0 && rows() == 3, "the strip draws three lines: \(rows())")

        guard case .place(let preset, let home)? = lines[0].secondary?.action else {
            throw SelfTestFailure("model news: the first line does not offer the party")
        }
        party.pressNews(.place(preset, home: home), id: lines[0].id, title: lines[0].title)
        pump(0.3)
        try expect(
            ModelParty.slot(5)?.preset.selection.modelID == "glm-5-air",
            "Add to party fills the hollow slot")
        try expect(rows() == 2, "the line is dealt with and goes: \(rows())")

        ModelNews.dismiss(lines[2].id)
        pump(0.3)
        try expect(rows() == 1, "a close takes the line away: \(rows())")
        ModelNews.dismiss(lines[1].id)
        pump(0.3)
        try expect(gtk_widget_get_visible(strip) == 0, "with nothing to say the strip is gone")

        ModelNewsDemo.plant()
        let chooser = ModelChooser(sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected)
        try expect(
            chooser.sections.first?.id == "·new"
                && chooser.sections.first?.rows.compactMap(\.selection?.modelID) == ["glm-5-air", "kimi-k3"],
            "the chooser leads with what is new on the machine: \(chooser.sections.first?.title ?? "-")")
        return claims
    }
}
