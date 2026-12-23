import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension ModelChooserSheet: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard entries.indices.contains(row) else { return 24 }
        switch entries[row] {
        case .header: return 26 * MacTheme.UIScale.factor
        case .row(let value, _): return (value.detail.isEmpty ? 26 : 40) * MacTheme.UIScale.factor
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        guard entries.indices.contains(row) else { return false }
        if case .header = entries[row] { return false }
        return true
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { TintedRowView() }

    func tableView(
        _ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int
    ) -> NSView? {
        guard entries.indices.contains(row) else { return nil }
        switch entries[row] {
        case .header(let section):
            return ModelChooserHeaderView(section: section)
        case .row(let value, let index):
            return ModelChooserRowView(
                row: value, slots: chooser.policy.capabilitySlots,
                onExpand: expandAction(index), onTogglePin: togglePinAction(index))
        }
    }
}

extension ModelChooserSheet: KeyRows {
    /// A heading folds what is under it, where that can be folded.
    func answersPress(onRow row: Int, of list: NSView) -> Bool {
        guard entries.indices.contains(row) else { return false }
        guard case .header(let section) = entries[row] else { return true }
        return section.canCollapse
    }
}

extension ModelChooserSheet: NSSearchFieldDelegate {
    func controlTextDidChange(_ notification: Notification) {
        chooser.search(field.stringValue)
        rebuild()
        revealCursor()
    }

    func control(
        _ control: NSControl, textView: NSTextView, doCommandBy selector: Selector
    ) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            move(by: 1)
            return true
        case #selector(NSResponder.moveUp(_:)):
            move(by: -1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            guard let focused = chooser.focused else { return true }
            pick(focused)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            dismiss()
            return true
        default:
            return false
        }
    }
}

/// The chooser's table, which asks the sheet for a row's context menu rather than keeping one of
/// its own: a row's menu depends on what the row is.
@MainActor
final class ModelChooserTable: NSTableView {
    var menuForRow: ((Int) -> NSMenu?)?
    /// The row the pointer is over, or nil once it has left the list.
    var onHover: ((Int?) -> Void)?
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let at = row(at: convert(event.locationInWindow, from: nil))
        onHover?(at >= 0 ? at : nil)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onHover?(nil)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        return menuForRow?(row) ?? super.menu(for: event)
    }
}

/// The window the chooser stands in over a panel or another sheet. It is there when it is asked for:
/// a sheet's own way down takes a quarter of a second in which nothing in it can be used.
@MainActor
final class ChooserWindow: NSWindow {
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0 }
}

/// The room the chooser lays out in, telling its owner each new width so the week's column can
/// come and go with the space.
@MainActor
final class ChooserRoom: NSView {
    var onWidth: ((CGFloat) -> Void)?

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width
        super.setFrameSize(newSize)
        if changed { onWidth?(newSize.width) }
    }
}

/// The chooser's search, which keeps a width of its own when a toolbar lays it out by its size.
@MainActor
final class ChooserSearchField: NSSearchField {
    var preferredWidth: CGFloat? {
        didSet { invalidateIntrinsicContentSize() }
    }

    override var intrinsicContentSize: NSSize {
        let natural = super.intrinsicContentSize
        guard let preferredWidth else { return natural }
        return NSSize(width: preferredWidth, height: natural.height)
    }
}
