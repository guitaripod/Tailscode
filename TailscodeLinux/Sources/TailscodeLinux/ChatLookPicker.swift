import CAdw
import CGtkShim
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The looks of the chat list side by side, each a small list drawn by the real row, over what the
/// one that is on does: four across, and two by two in a window too narrow for that. Settings and a
/// newcomer's first machine show the same picker.
final class ChatLookPicker: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>
    private let explanation = Gtk.label("", css: "dim", wrap: true, selectable: false)
    private var tiles: [Tile] = []
    private var watch: ObserverToken?
    /// How many chats each look shows at a time, for a harness that proves the four differ.
    private(set) var counts: [Int] = []

    private struct Tile {
        let preset: ChatRowPreset
        let button: UnsafeMutablePointer<GtkWidget>
        let check: UnsafeMutablePointer<GtkWidget>
    }

    private static let tallestScreen: Int32 = 212

    /// A list's height at a tile's width, short enough that the one-line look still runs past it.
    private static func screenHeight(for width: Int32) -> Int32 { min(tallestScreen, width * 6 / 5) }
    /// The width of the list a tile is a picture of.
    private static let listWidth = 290.0
    private static let margin = 6.0
    /// What stands over and under the rows in the window a list is in: its search and its headings.
    private static let chrome = 150.0

    /// - Parameter tileWidth: how wide one look is drawn, which decides how much smaller its rows are.
    init(tileWidth: Int32, near parent: UnsafeMutablePointer<GtkWidget>?) {
        widget = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 10)
        let grid = gtk_flow_box_new()!
        let flow: OpaquePointer = op(grid)
        gtk_flow_box_set_selection_mode(flow, GTK_SELECTION_NONE)
        gtk_flow_box_set_homogeneous(flow, 1)
        gtk_flow_box_set_min_children_per_line(flow, 2)
        gtk_flow_box_set_max_children_per_line(flow, UInt32(ChatRowPreset.allCases.count))
        gtk_flow_box_set_column_spacing(flow, 10)
        gtk_flow_box_set_row_spacing(flow, 12)
        Gtk.addClass(grid, "chat-looks")
        tailscode_set_accessible_label(grid, ChatListSettingsWords.rowsTitle)
        gtk_box_append(ptr(widget), grid)
        gtk_box_append(ptr(widget), explanation)
        let height = Self.listHeight(near: parent)
        for preset in ChatRowPreset.allCases {
            let made = makeTile(preset, width: tileWidth, listHeight: height)
            gtk_flow_box_insert(flow, made.button, -1)
            if let cell = gtk_widget_get_parent(made.button) { gtk_widget_set_focusable(cell, 0) }
            tiles.append(made)
        }
        show(ChatListSettingsStore.current.preset)
        let observer = NotificationCenter.default.addObserver(
            forName: ChatListSettingsStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in
            Gtk.onMain { [weak self] in self?.show(ChatListSettingsStore.current.preset) }
        }
        watch = ObserverToken(observer)
        SettingsRows.keep(self, alive: widget)
    }

    deinit {
        if let watch { NotificationCenter.default.removeObserver(watch.observer) }
    }

    private func show(_ chosen: ChatRowPreset) {
        for tile in tiles {
            let on = tile.preset == chosen
            if on { Gtk.addClass(tile.button, "on") } else { Gtk.removeClass(tile.button, "on") }
            gtk_label_set_text(op(tile.check), on ? "●" : "○")
        }
        gtk_label_set_text(op(explanation), chosen.explanation)
    }

    private func makeTile(_ preset: ChatRowPreset, width: Int32, listHeight: Double) -> Tile {
        let button = gtk_button_new()!
        for name in ["flat", "chat-look"] { Gtk.addClass(button, name) }
        gtk_widget_set_name(button, "chat look \(preset.rawValue)")
        let (screen, fits) = Self.screen(preset, width: width, listHeight: listHeight)
        counts.append(fits)
        let count = ChatListSettingsWords.fits(fits)

        let name = Gtk.label(preset.title, css: "row-title-unread", selectable: false)
        gtk_widget_set_hexpand(name, 1)
        let check = Gtk.word("○", css: "chat-look-check")
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_box_append(ptr(head), name)
        gtk_box_append(ptr(head), check)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
        Gtk.margins(head, top: 7, leading: 2, trailing: 2)
        gtk_box_append(ptr(column), screen)
        gtk_box_append(ptr(column), head)
        let under = Gtk.label(count, css: "row-detail", selectable: false)
        Gtk.margins(under, leading: 2, trailing: 2)
        gtk_box_append(ptr(column), under)
        gtk_button_set_child(ptr(button), column)
        Tip.set(button, preset.explanation)
        tailscode_set_accessible_label(button, "\(preset.title), \(count). \(preset.explanation)")
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") {
            Gtk.onMain { ChatListSettingsStore.update { $0.preset = preset } }
        }
        return Tile(preset: preset, button: button, check: check)
    }

    /// A small list of real rows at the list's own width, drawn smaller and cut off at its foot the
    /// way a list runs on past a window, and how many of them that window shows.
    private static func screen(
        _ preset: ChatRowPreset, width: Int32, listHeight: Double
    ) -> (widget: UnsafeMutablePointer<GtkWidget>, fits: Int) {
        let scale = Double(width) / (listWidth + margin * 2)
        let list = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_size_request(list, Int32(listWidth), -1)
        var heights: [Double] = []
        let vocabulary = ChatListFixture.vocabulary()
        for row in ChatLookPreview.rows() {
            let made = SidebarRow.make(
                row.model, focused: false, vocabulary: vocabulary, section: row.section, news: row.news, preset: preset,
                onOpen: {}, onMenu: { _, _, _ in })
            let face = SidebarRow.face(
                row.model, focused: false, marked: false, vocabulary: vocabulary, section: row.section, news: row.news,
                preset: preset)
            gtk_box_append(ptr(list), made)
            SidebarRow.fit(made, plan: face.plan, listWidth: listWidth)
            var natural: Int32 = 0
            gtk_widget_measure(made, GTK_ORIENTATION_VERTICAL, Int32(listWidth), nil, &natural, nil, nil)
            heights.append(Double(natural))
        }
        let stage = gtk_fixed_new()!
        gtk_fixed_put(ptr(stage), list, 0, 0)
        tailscode_fixed_place_scaled(stage, list, margin * scale, margin * scale, scale)
        let screen = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(screen), GTK_POLICY_EXTERNAL, GTK_POLICY_EXTERNAL)
        gtk_scrolled_window_set_child(op(screen), stage)
        gtk_widget_set_size_request(screen, width, screenHeight(for: width))
        gtk_widget_set_halign(screen, GTK_ALIGN_CENTER)
        gtk_widget_set_overflow(screen, GTK_OVERFLOW_HIDDEN)
        gtk_widget_set_can_target(screen, 0)
        gtk_widget_set_can_focus(screen, 0)
        Gtk.addClass(screen, "chat-look-screen")
        return (screen, ChatLookPreview.fits(heights, in: listHeight))
    }

    private static func listHeight(near parent: UnsafeMutablePointer<GtkWidget>?) -> Double {
        let stands = gtk_window_get_toplevels().map { list in
            (0..<g_list_model_get_n_items(list)).compactMap { index -> Double? in
                guard let item = g_list_model_get_item(list, index) else { return nil }
                defer { g_object_unref(item) }
                return Double(gtk_widget_get_height(item.assumingMemoryBound(to: GtkWidget.self)))
            }.max() ?? 0
        } ?? 0
        return max(420, (stands > 0 ? stands : 860) - chrome)
    }
}

/// How the chats should look, asked once over the window as a newcomer's first machine lands: the
/// same picker Settings has, already on the detailed rows, so Enter alone goes on.
enum ChatLookDialog {
    /// Asks when it is still due and goes on once it is answered, at once when it is not.
    static func askIfDue(
        over parent: UnsafeMutablePointer<GtkWidget>?, holding profiles: [ConnectionProfile],
        then goOn: @escaping @Sendable () -> Void
    ) {
        guard ChatLookOffer.isDue(holding: profiles) else { return goOn() }
        present(over: parent, then: goOn)
    }

    static func present(
        over parent: UnsafeMutablePointer<GtkWidget>?, then goOn: @escaping @Sendable () -> Void
    ) {
        ChatLookOffer.noteAsked()
        SettingsFile.capture()
        let (dialog, content, actions) = Dialogs.windowWithActions(
            title: ChatListSettingsWords.offerTitle, parent: parent, width: 860)
        gtk_box_append(
            ptr(content), Gtk.label(ChatListSettingsWords.offerDetail, css: "dim", wrap: true, selectable: false))
        gtk_box_append(ptr(content), ChatLookPicker(tileWidth: 190, near: parent).widget)
        let held = Gtk.WeakWidget(content)
        let go = Gtk.button(ChatListSettingsWords.offerConfirm, css: ["suggested-action"]) {
            Gtk.onMain {
                guard let content = held.widget else { return }
                Dialogs.close(content)
            }
        }
        go.closesItsWindow()
        gtk_box_append(ptr(actions), go)
        Gtk.connect(UnsafeMutableRawPointer(dialog), "destroy") { Gtk.onMain { goOn() } }
        gtk_window_set_default_widget(ptr(dialog), go)
        gtk_window_present(ptr(dialog))
        gtk_widget_grab_focus(go)
    }
}
