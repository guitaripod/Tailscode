import AppKit
import TailscodeCore

/// `LocalAnswerCard` on a sheet, where what was asked for has no chat to stand in: a new chat on this
/// Mac, or setting it up for its own sake. It goes away by itself when the server is there.
@MainActor
final class LocalAnswerSheet: NSObject {
    private static var active: LocalAnswerSheet?
    static var isOpen: Bool { active != nil }

    private static let width: CGFloat = 500
    private let sheet = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: LocalAnswerSheet.width, height: 200), styleMask: [.titled],
        backing: .buffered, defer: false)
    private let card = LocalAnswerCardView(width: LocalAnswerSheet.width - 40)
    private var closed: (@MainActor () -> Void)?

    static func present(over window: NSWindow?) {
        guard active == nil, let window else { return }
        let made = LocalAnswerSheet()
        active = made
        window.beginSheet(made.sheet) { _ in
            let closed = made.closed
            active = nil
            LocalAnswerDesk.shared.leave(made)
            closed?()
        }
        LocalAnswerDesk.shared.sit(made)
    }

    /// - Parameter closed: runs once the sheet is off its window, and at once when there is none, so
    ///   the next sheet never meets this one.
    static func close(then closed: @escaping @MainActor () -> Void) {
        guard let active, let host = active.sheet.sheetParent else {
            closed()
            return
        }
        active.closed = closed
        host.endSheet(active.sheet)
    }

    override private init() {
        super.init()
        sheet.isReleasedWhenClosed = false
        sheet.title = MacLocalChats.reading.setUpToAnswer
        let cancel = RowKit.ActionButton(title: Localized.text("Cancel")) { [weak self] in self?.cancel() }
        cancel.keyEquivalent = "\u{1B}"
        let buttons = NSStackView(views: [RowKit.spacer(), cancel])
        buttons.orientation = .horizontal
        let column = FillingStack(views: [card, buttons])
        column.spacing = MacTheme.Spacing.l
        column.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        column.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
        sheet.contentView = column
        redraw()
        NotificationCenter.default.addObserver(
            self, selector: #selector(redraw), name: LocalAnswerDesk.didChange, object: nil)
    }

    @objc private func redraw() {
        card.show(LocalAnswerDesk.shared.card())
        guard let column = sheet.contentView else { return }
        sheet.setContentSize(NSSize(width: Self.width, height: column.fittingSize.height))
    }

    private func cancel() {
        LocalAnswerDesk.shared.dismissSheet()
        sheet.sheetParent?.endSheet(sheet)
    }
}
