import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// Names what a pointer can press and the letters would miss. It looks at the widgets themselves,
/// at their types and at the gestures on them, and never at the list the letters are made from, so
/// a control the layer has not been taught about is found the first time it is on screen.
enum KeyAudit {
    struct Miss: CustomStringConvertible {
        let kind: String
        let words: String
        let classes: String
        let frame: SplitRect
        var description: String {
            String(
                format: "%@ “%@” [%@] at %.0f,%.0f %.0fx%.0f", kind, words, classes, frame.x, frame.y, frame.width,
                frame.height)
        }
    }

    struct Finding {
        /// Everything on the surface that answers a pointer.
        let answering: Int
        let misses: [Miss]
    }

    static func look(at native: UnsafeMutablePointer<GtkWidget>) -> Finding {
        let targets = Set(KeyTarget.all(on: native).compactMap { $0.widget.widget.map(UInt.init(bitPattern:)) })
        var answering = 0
        var misses: [Miss] = []
        walk(native, in: native) { widget in
            guard let kind = answer(of: widget), let frame = pressable(widget, on: native) else { return }
            answering += 1
            guard !targets.contains(UInt(bitPattern: widget)), !answersWithoutLetters(widget),
                !KeyLayer.shared.drawings.hasPieces(widget), !isAnsweredFor(widget),
                rowSpeaking(for: widget).map({ targets.contains(UInt(bitPattern: $0)) }) != true
            else { return }
            misses.append(
                Miss(
                    kind: "\(kind) \(Tip.typeName(widget))",
                    words: String((Tip.text(of: widget) ?? Tip.visibleWords(in: widget)).prefix(48)),
                    classes: Tip.classes(of: widget), frame: frame))
        }
        return Finding(answering: answering, misses: misses)
    }

    /// The one beside it does the same, or it is left to Tab and Enter because it cannot be undone.
    private static func answersWithoutLetters(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        switch tailscode_key_part(widget) {
        case TAILSCODE_KEY_TWIN: return true
        case TAILSCODE_KEY_GUARDED: return gtk_widget_get_focusable(widget) != 0
        default: return false
        }
    }

    /// Whether clear buttons stand over it, one for each thing drawn on it that can be pressed. Those are
    /// looked at one by one like any other button.
    private static func isAnsweredFor(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        var child = gtk_widget_get_first_child(widget)
        while let current = child {
            if tailscode_key_part(current) == TAILSCODE_KEY_STAND_IN { return true }
            child = gtk_widget_get_next_sibling(current)
        }
        return false
    }

    private static func walk(
        _ widget: UnsafeMutablePointer<GtkWidget>, in native: UnsafeMutablePointer<GtkWidget>,
        _ visit: (UnsafeMutablePointer<GtkWidget>) -> Void
    ) {
        guard gtk_widget_get_mapped(widget) != 0, gtk_widget_is_sensitive(widget) != 0 else { return }
        if widget != native, isA(widget, gtk_native_get_type()) { return }
        visit(widget)
        var child = gtk_widget_get_first_child(widget)
        while let current = child {
            walk(current, in: native, visit)
            child = gtk_widget_get_next_sibling(current)
        }
    }

    /// How this widget answers a pointer, or nothing when it does not. The parts the toolkit builds
    /// a control from are the control's, and are left to it.
    private static func answer(of widget: UnsafeMutablePointer<GtkWidget>) -> String? {
        let name = Tip.typeName(widget)
        let parent = gtk_widget_get_parent(widget)
        if isA(widget, gtk_button_get_type()) {
            return parent.map { isA($0, gtk_menu_button_get_type()) } == true ? nil : "button"
        }
        if isA(widget, gtk_menu_button_get_type()) { return "menu" }
        if isA(widget, gtk_check_button_get_type()) { return "check" }
        if isA(widget, gtk_switch_get_type()) { return "switch" }
        if isA(widget, gtk_text_get_type()) { return gtk_editable_get_editable(op(widget)) != 0 ? "field" : nil }
        if isA(widget, gtk_text_view_get_type()) { return gtk_text_view_get_editable(ptr(widget)) != 0 ? "editor" : nil }
        if isA(widget, gtk_scale_get_type()) { return "slider" }
        if isA(widget, gtk_expander_get_type()) { return "expander" }
        if isExpanderTitle(widget) { return nil }
        if name == "GtkModelButton" { return "item" }
        if name == "GtkListItemWidget" { return parent.map { isA($0, gtk_list_base_get_type()) } == true ? "item" : nil }
        if let parent, isA(parent, gtk_entry_get_type()) || isA(parent, gtk_search_entry_get_type()) { return nil }
        if ["AdwEntryRow", "AdwPasswordEntryRow", "AdwSpinRow"].contains(name) { return nil }
        if isA(widget, gtk_list_box_row_get_type()) {
            return gtk_list_box_row_get_activatable(ptr(widget)) != 0 && isPressable(widget) ? "row" : nil
        }
        if name.hasPrefix("Adw") || ownGestures.contains(name) { return nil }
        return clicks(widget) ?? (wearsAHand(widget) ? "hand" : nil)
    }

    /// The line the toolkit draws at the top of an expander, which opens it.
    private static func isExpanderTitle(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard gtk_widget_get_css_name(widget).map({ String(cString: $0) }) == "title",
            let holder = gtk_widget_get_parent(widget).flatMap({ gtk_widget_get_parent($0) })
        else { return false }
        return isA(holder, gtk_expander_get_type())
    }

    /// Whether the pointer turns into a hand over it, which is how the app says a thing is pressed.
    private static func wearsAHand(_ widget: UnsafeMutablePointer<GtkWidget>) -> Bool {
        guard let cursor = gtk_widget_get_cursor(widget), let name = gdk_cursor_get_name(cursor) else { return false }
        return String(cString: name) == "pointer"
    }

    /// Kinds that come with click gestures of the toolkit's own, for selecting, dragging and focus.
    private static let ownGestures: Set<String> = [
        "GtkApplicationWindow", "GtkWindow", "GtkPopover", "GtkPopoverMenu", "GtkListBox", "GtkFlowBox",
        "GtkScrolledWindow", "GtkWindowHandle", "GtkHeaderBar", "GtkPaned", "GtkScrollbar", "GtkRange",
        "GtkTreeExpander", "GtkSpinButton", "GtkPasswordEntry", "GtkSearchEntry", "GtkEntry", "GtkVideo",
        "GtkWindowControls", "GtkColumnView", "GtkListView", "GtkGridView",
    ]

    /// Whether a list row looks to a pointer like something that can be pressed: the toolkit lights
    /// one that is and leaves the rest alone.
    private static func isPressable(_ row: UnsafeMutablePointer<GtkWidget>) -> Bool {
        gtk_widget_has_css_class(row, "activatable") != 0
    }

    /// The settings row that does what this control at its end does, when there is one.
    private static func rowSpeaking(for widget: UnsafeMutablePointer<GtkWidget>) -> UnsafeMutablePointer<GtkWidget>? {
        var up = gtk_widget_get_parent(widget)
        while let current = up {
            if isA(current, adw_action_row_get_type()) {
                return adw_action_row_get_activatable_widget(ptr(current)) == widget ? current : nil
            }
            up = gtk_widget_get_parent(current)
        }
        return nil
    }

    /// Whether somebody put a click on this widget that is not only watching presses go by on their
    /// way to what is inside it. A click taken on its way in to nothing is one on a drawing, which
    /// says by itself what is under the pointer.
    private static func clicks(_ widget: UnsafeMutablePointer<GtkWidget>) -> String? {
        guard let controllers = gtk_widget_observe_controllers(widget) else { return nil }
        defer { g_object_unref(UnsafeMutableRawPointer(controllers)) }
        var found: String?
        for index in 0..<g_list_model_get_n_items(controllers) {
            guard let item = g_list_model_get_item(controllers, index) else { continue }
            defer { g_object_unref(item) }
            let instance = item.assumingMemoryBound(to: GTypeInstance.self)
            guard g_type_check_instance_is_a(instance, gtk_gesture_click_get_type()) != 0 else { continue }
            let phase = gtk_event_controller_get_propagation_phase(OpaquePointer(item))
            if phase == GTK_PHASE_NONE { continue }
            if phase == GTK_PHASE_CAPTURE {
                if gtk_widget_get_first_child(widget) == nil { found = found ?? "drawn" }
                continue
            }
            if isA(widget, gtk_label_get_type()), gtk_label_get_selectable(op(widget)) != 0 { continue }
            let button = gtk_gesture_single_get_button(OpaquePointer(item))
            found = button == 3 ? found ?? "secondary click" : "click"
        }
        return found
    }

    /// The part of the widget a pointer can really reach, looked for at twenty-five points. What a
    /// button stands in for is reached under it.
    private static func pressable(
        _ widget: UnsafeMutablePointer<GtkWidget>, on native: UnsafeMutablePointer<GtkWidget>
    ) -> SplitRect? {
        guard let frame = KeyTarget.shown(widget, on: native) else { return nil }
        let reached = tailscode_key_part(widget) == TAILSCODE_KEY_STAND_IN ? gtk_widget_get_parent(widget) : widget
        for row in 0..<5 {
            for column in 0..<5 {
                let x = frame.x + frame.width * (0.1 + 0.2 * Double(column))
                let y = frame.y + frame.height * (0.1 + 0.2 * Double(row))
                guard let under = gtk_widget_pick(native, x, y, GTK_PICK_DEFAULT) else { continue }
                if under == reached || gtk_widget_is_ancestor(under, reached) != 0 { return frame }
            }
        }
        return nil
    }

    private static func isA(_ widget: UnsafeMutablePointer<GtkWidget>, _ type: GType) -> Bool {
        g_type_check_instance_is_a(
            UnsafeMutableRawPointer(widget).assumingMemoryBound(to: GTypeInstance.self), type) != 0
    }
}
