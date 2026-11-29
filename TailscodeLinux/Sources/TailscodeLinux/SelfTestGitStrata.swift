import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The repository panel as layers and owners, asserted on the widgets GTK builds: the working
    /// tree by whose it is, the history as the lines git draws with the chats inside them, no row
    /// leading with a hash, and every class the panel wears styled.
    static func checkGitStrata() throws -> Int {
        guard gtk_init_check() != 0 else { return 0 }
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("git strata: \(label)") }
            checks += 1
        }
        func words(in widget: UnsafeMutablePointer<GtkWidget>) -> [String] {
            var found: [String] = []
            if tailscode_is_label(widget) != 0, let text = gtk_label_get_text(op(widget)) {
                found.append(String(cString: text))
            }
            var child = gtk_widget_get_first_child(widget)
            while let next = child {
                found.append(contentsOf: words(in: next))
                child = gtk_widget_get_next_sibling(next)
            }
            return found
        }
        let parent = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        g_object_ref_sink(UnsafeMutableRawPointer(parent))
        defer { g_object_unref(UnsafeMutableRawPointer(parent)) }
        let strata = GitStrataDemo.strata()
        let now = GitPanel.now(strata, parent: parent, patch: { _ in nil }, openChat: nil)
        g_object_ref_sink(UnsafeMutableRawPointer(now))
        defer { g_object_unref(UnsafeMutableRawPointer(now)) }
        let nowSaid = words(in: now)
        try expect(nowSaid.first == "NOW", "the working tree is headed Now")
        try expect(nowSaid.contains("This chat") && nowSaid.contains("“Tests time out on CI” · running") && nowSaid.contains("Not traced to a chat"), "and read by whose it is")
        let layers = GitPanel.layers(strata, parent: parent, commit: { _ in nil }, openChat: nil)
        g_object_ref_sink(UnsafeMutableRawPointer(layers))
        defer { g_object_unref(UnsafeMutableRawPointer(layers)) }
        let said = words(in: layers)
        try expect(said.contains("NOT PUSHED · 2") && said.contains("ORIGIN/RECONNECT-BACKOFF") && said.contains("V2.3 · 3D AGO"), "the history is its layers")
        try expect(said.contains("Fix the flaky WebSocket reconnect test") && said.contains("this chat"), "a chat's run names it, and this chat as this chat")
        try expect(said.contains("Why do drops say nothing") && said.contains("laptop · 1d ago"), "another machine's chat says where and when")
        try expect(said.contains("Merge branch 'main' into reconnect-backoff"), "a commit no chat made stands under its own words")
        try expect(said.contains("… 3 more"), "a long run shows two and says how many more")
        try expect(!said.contains { $0.contains("9f3a21c8") }, "no row leads with a hash")
        let css = MatrixTheme.css(for: MatrixTheme.palette)
        for rule in [".git-stratum {", ".git-stratum-name {", ".git-run-title {", ".git-run-mark {", ".git-commit-line {", ".git-whose {"] {
            try expect(css.contains(rule), "the stylesheet has \(rule)")
        }
        return checks
    }
}
