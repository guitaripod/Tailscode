import AppKit
import TailscodeCore

extension PartyPanelView: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        guard !settingSearch else { return }
        searchChanged()
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            if showsResults { moveCursor(by: 1) } else { focusCards() }
            return true
        case #selector(NSResponder.moveUp(_:)):
            guard showsResults else { return false }
            moveCursor(by: -1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            guard showsResults else { return true }
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                addFocusedToParty()
            } else {
                activateRow()
            }
            return true
        case #selector(NSResponder.insertTab(_:)):
            guard showsResults else { return false }
            turnRoute(by: 1)
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            guard showsResults else { return false }
            turnRoute(by: -1)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            escape()
            return true
        default:
            return false
        }
    }
}
