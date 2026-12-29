import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// The usage board in a titled window of its own, one per app: a popover the width of a phone
/// could hold one column of cards and nothing about the board, and it closed the moment the
/// keyboard moved. Held in a property by whoever presents it, because a window presented from a
/// local is dead on arrival.
@MainActor
final class UsageWindowController: NSWindowController {
    private let panel: UsagePanelViewController

    init(
        initial: [(String, UsageQuota)],
        refresh: @escaping () async -> [(String, UsageQuota)],
        onAnalytics: @escaping () -> Void,
        onUnitPage: @escaping () -> Void
    ) {
        panel = UsagePanelViewController(
            initial: initial, refresh: refresh, onAnalytics: onAnalytics, onUnitPage: onUnitPage)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: UsagePanelViewController.openingSize),
            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = Localized.text("Usage")
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 520, height: 320)
        MacTheme.Chrome.adopt(window)
        super.init(window: window)
        window.contentViewController = panel
        window.center()
        placed = window.rememberFrame(as: "TailscodeUsage")
        MacGuide.install(in: window) { .usage }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        MidgarSignals.noteScreen("usage", feature: true)
    }

    /// Whether the window has a size somebody chose — a remembered one, or the one it opened at
    /// the first time. Only a window with neither is given the size the board was drawn for.
    private var placed = false

    /// Opens at the size the board was drawn for the first time, where it was left every time
    /// after, and asks the providers again on every showing.
    func present() {
        if let window, !window.isVisible, !placed, let screen = window.screen ?? NSScreen.main {
            placed = true
            let room = screen.visibleFrame
            let size = NSSize(
                width: min(UsagePanelViewController.openingSize.width, room.width - 80),
                height: min(UsagePanelViewController.openingSize.height, room.height - 80))
            window.setFrame(
                NSRect(
                    x: room.midX - size.width / 2, y: room.midY - size.height / 2,
                    width: size.width, height: size.height),
                display: false)
        }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        panel.startRefresh()
    }
}
