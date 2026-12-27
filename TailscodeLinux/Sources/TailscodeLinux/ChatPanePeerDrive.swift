import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension ChatPane {
    /// The harness's way into the chips: `type:words` types at the caret, `key:tab|enter|bs|down|up|esc`
    /// presses a key in the box, `paste:words` puts words in as ⌃V does, `slot:n` is ⌃⌥⇧n, `role:check`, `copies:n` and `menu` act on the
    /// last chip as its menu would. Answers what the box, the list, the lines and the menu say.
    func peerDrive(_ argument: String) -> String {
        let parts = argument.split(separator: ":", maxSplits: 1).map(String.init)
        let verb = parts.first ?? ""
        let value = parts.count > 1 ? parts[1] : ""
        let last = peerBox.ordered(in: composerText()).last?.mark
        switch verb {
        case "type":
            gtk_widget_grab_focus(entryView)
            for character in value {
                gtk_text_buffer_insert_at_cursor(gtk_text_view_get_buffer(ptr(entryView)), String(character), -1)
            }
            vim.reset(to: composerText(), cursor: editor.caret, mode: .insert)
        case "key":
            let keys: [String: UInt32] = [
                "tab": Keymap.tab, "enter": Keymap.enter, "bs": Keymap.backspace, "down": Keymap.down,
                "up": Keymap.up, "esc": Keymap.escape,
            ]
            gtk_widget_grab_focus(entryView)
            if let keyval = keys[value], handleComposerKey(keyval: keyval, state: 0) == nil, keyval == Keymap.backspace {
                let buffer = gtk_text_view_get_buffer(ptr(entryView))
                var caret = GtkTextIter()
                gtk_text_buffer_get_iter_at_mark(buffer, &caret, gtk_text_buffer_get_insert(buffer))
                gtk_text_buffer_backspace(buffer, &caret, 1, 1)
            }
        case "paste":
            gtk_widget_grab_focus(entryView)
            if !pasteLinksChat(value) { insertAtCaret(value) }
        case "slot":
            gtk_widget_grab_focus(entryView)
            let digit = UInt32(0x30 + (Int(value) ?? 1))
            _ = handleComposerKey(keyval: digit, state: Keymap.control | Keymap.shift | KeyChord.altMask)
        case "role":
            if let last, let role = PeerRole(rawValue: value) { peerBox.update(last) { $0.role = role } }
        case "copies":
            if let last, let copies = Int(value) { peerBox.update(last) { $0.copies = copies } }
        case "menu":
            if let last { openPeerChipMenu(last) }
        case "party":
            for entry in peerCatalogs {
                for model in entry.catalog.models.prefix(Int(value) ?? 2) {
                    ModelParty.place(ModelPreset(selection: model.selection, effort: .keep), home: entry.catalog.server.id)
                }
            }
            refreshPeerCatalogs()
        case "clear":
            clearComposer()
            recordDraft()
        case "close":
            PeerChipMenu.dismiss()
        default:
            break
        }
        return peerReading
    }

    var peerReading: String {
        let words = peerBox.outgoing(composerText())
        let lines = PeerLine.lines(words.chips, facts: peerLineFacts()).map(\.text).joined(separator: " | ")
        return "PEER text=\(words.text.debugDescription) chips=\(words.chips.map { "\($0.name)x\($0.copies)/\($0.role.rawValue)" }) "
            + "selected=\(peerBox.selected != nil) list=\(peerList.reading) lines=[\(lines)] menu=\(PeerChipMenu.reading ?? "-") "
            + "candidates=\(peerCandidates.count) servers=\(peerCatalogs.map { "\($0.catalog.server.name):\($0.catalog.server.address == nil ? "own" : "far"):\($0.catalog.takesCalls):\($0.catalog.models.count)" })"
    }
}
