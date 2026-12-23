import AppKit
import TailscodeCore

/// A closer look at one agent, beside where it stands, so nothing in the world has to make room for
/// it. It goes away by itself after twenty seconds without a press, a key or a scroll in it, and
/// never while a nudge is half written.
@MainActor
final class ColosseumCloserLook: NSObject, NSPopoverDelegate {
    static let lasts: TimeInterval = 20

    let peek: AgentPeekViewController
    private let popover = NSPopover()
    private var lastTouch = Date()
    private var monitor: Any?
    private(set) var key: String?
    var onClose: (() -> Void)?

    init(context: AgentsContext) {
        peek = AgentPeekViewController(context: context)
        super.init()
        popover.ground(peek)
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
    }

    var isShown: Bool { key != nil }

    /// Shows `subject` beside `rect` of `view`, or in the place of whoever was being looked at. A window
    /// that is not on a screen has nowhere to put it, and what it says can be read all the same.
    func show(_ subject: AgentsSubject, beside rect: CGRect, of view: NSView) {
        key = subject.key
        lastTouch = Date()
        peek.show(subject)
        if popover.isShown {
            popover.positioningRect = rect
        } else if view.window?.isVisible == true {
            popover.show(relativeTo: rect, of: view, preferredEdge: .maxX)
            watchForTouches()
        }
    }

    func close() {
        if popover.isShown { popover.close() } else if isShown { closed() }
    }

    private func closed() {
        EventLine.remove(monitor)
        monitor = nil
        key = nil
        onClose?()
    }

    /// Closes it when nobody has touched it for as long as a look lasts; true when it did.
    @discardableResult
    func expire(at now: Date) -> Bool {
        guard isShown, now.timeIntervalSince(lastTouch) >= Self.lasts, peek.nudgeText.isEmpty, !KeyLayer.shared.isHinting else {
            return false
        }
        close()
        return true
    }

    private func watchForTouches() {
        guard monitor == nil else { return }
        monitor = EventLine.add([.leftMouseDown, .keyDown, .scrollWheel], ahead: true) { [weak self] event in
            MainThread.call {
                guard let self, event.window === self.peek.view.window else { return event }
                self.lastTouch = Date()
                return event
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        MainThread.call { closed() }
    }
}
