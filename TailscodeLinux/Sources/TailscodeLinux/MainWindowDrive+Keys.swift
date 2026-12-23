import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension MainWindow {
    /// The verbs that work the keyboard's own layer: letters on everything, the sheet under `?`, the
    /// keys on the controls, and a walk over what is on screen that names whatever the letters miss.
    /// Whether the verb was one of them.
    func driveKeys(_ verb: String, _ argument: String) -> Bool {
        switch verb {
        case "hints":
            guard let front = KeyLayer.windows.first(where: { argument.isEmpty ? $0 == window : title($0).contains(argument) })
            else { return true }
            KeyLayer.shared.begin(in: front)
            say("HINTS \(KeyLayer.shared.readout.count)")
            for hint in KeyLayer.shared.readout { say("HINT \(hint.label) \(hint.words)") }
        case "caps":
            if (argument == "on") != Preferences.showsKeys, !argument.isEmpty { toggleKeyCaps() }
            for front in KeyLayer.windows {
                let cost = KeyLayer.shared.timing(on: front)
                say(String(format: "CAPCOST found %.3f ms, laid %.3f ms", cost.found, cost.laid))
                for cap in KeyLayer.shared.standing(on: front) {
                    say(
                        String(
                            format: "CAP %@ %@ on %.0f,%.0f %.0fx%.0f at %.0f,%.0f covers %.0f%%", cap.worn.cap, cap.worn.id,
                            cap.worn.frame.x, cap.worn.frame.y, cap.worn.frame.width, cap.worn.frame.height, cap.spot.x,
                            cap.spot.y, cap.covered * 100))
                }
            }
        case "keyink":
            guard let window, let worn = KeyLayer.shared.worn(on: window).first(where: { $0.id == argument }) else { return true }
            say("KEYINK \(argument) \(worn.frame)")
            for ink in KeyLayer.ground(near: [worn.frame], on: window).words {
                say(String(format: "INK %.0f,%.0f %.0fx%.0f", ink.x, ink.y, ink.width, ink.height))
            }
        case "keysheet":
            if !keySheet.isUp { toggleKeySheet() }
            say("KEYSHEET \(keySheet.reading)")
        case "keyaudit":
            for front in KeyLayer.windows { audit(front, called: title(front)) }
        case "keystate":
            say(
                "KEYSTATE hinting=\(KeyLayer.shared.isHinting) caps=\(Preferences.showsKeys) card=\(keyCard.isUp) sheet=\(keySheet.reading) ring=\(window.map { gtk_window_get_focus_visible(ptr($0)) } ?? 0) focus=\(focusName)"
            )
        default: return false
        }
        return true
    }

    /// A window and the popover that is open over it, each looked at on its own.
    private func audit(_ front: UnsafeMutablePointer<GtkWidget>, called name: String) {
        let menu = tailscode_key_popover(front)
        for surface in [front, menu].compactMap({ $0 }) {
            let finding = KeyAudit.look(at: surface)
            say(
                "KEYAUDIT “\(name)”\(surface == front ? "" : " menu") answering=\(finding.answering) missed=\(finding.misses.count)"
            )
            for miss in finding.misses { say("KEYMISS \(miss)") }
        }
    }

    /// What has the keyboard in the main window, and in every other window that is open.
    private var focusName: String {
        let main = window.flatMap(tailscode_key_focus).map { "\(named($0)) in \(place(of: $0))" } ?? "-"
        let others = KeyLayer.windows.filter { $0 != window }.map { other in
            "\(title(other)): \(tailscode_key_focus(other).map(named) ?? "-")"
        }
        return ([main] + others).joined(separator: " | ")
    }

    private func named(_ widget: UnsafeMutablePointer<GtkWidget>) -> String {
        let words = (Tip.text(of: widget) ?? Tip.visibleWords(in: widget)).trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(Tip.typeName(widget)) [\(Tip.classes(of: widget))]" + (words.isEmpty ? "" : " “\(words.prefix(40))”")
    }

    private func place(of widget: UnsafeMutablePointer<GtkWidget>) -> String {
        if let sidebarColumn, gtk_widget_is_ancestor(widget, sidebarColumn) != 0 { return "chats" }
        if gtk_widget_is_ancestor(widget, terminal.widget) != 0 { return "terminal" }
        let pane = splitHost.orderedPanes.firstIndex { gtk_widget_is_ancestor(widget, $0.frame) != 0 }
        return pane.map { "pane \($0 + 1)" } ?? "the window"
    }

    private func title(_ window: UnsafeMutablePointer<GtkWidget>) -> String {
        gtk_window_get_title(ptr(window)).map { String(cString: $0) } ?? "untitled"
    }

    private func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }
}
