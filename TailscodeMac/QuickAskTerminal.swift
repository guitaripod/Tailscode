import AppKit
import CodingAgentKit
import TailscodeCore

/// The quick ask's shell: the same server-held terminal the conversation's pane shows, raised over
/// the list from the foot of the card. It is built the first time it is asked for, keeps a desk of
/// its own on the server so the window's pane and this one never fight over the shell's size, and
/// lets go of its connection when it goes back down — the shell keeps running for the next raise.
///
/// The drawer's content is laid out at its final height before it is shown, and the drawer itself
/// is revealed by growing a clipped frame upwards: the shell gets its rows once rather than new
/// ones on every frame of the slide, and the grid it draws is the grid it will have.
@MainActor
final class QuickAskTerminalDrawer: NSView {
    private let pane = TerminalPane(client: "mac ask")
    private let content = NSView()
    private let rule = NSBox()
    private let close = SymbolChip()
    private var contentHeight: NSLayoutConstraint!
    private(set) var isUp = false
    private var shownProfileID: String?
    var onClose: (() -> Void)?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = true
        isHidden = true

        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        contentHeight = content.heightAnchor.constraint(equalToConstant: 0)

        rule.boxType = .separator
        rule.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(rule)

        let terminal = pane.view
        terminal.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(terminal)
        pane.setCaptionTrailing(38)

        close.symbol = "xmark"
        close.text = ""
        close.translatesAutoresizingMaskIntoConstraints = false
        close.setAccessibilityLabel(QuickAskTerminal.close)
        close.toolTip = QuickAskTerminal.close
        close.wears("pane.terminal")
        close.onTap = { [weak self] in self?.onClose?() }
        content.addSubview(close)

        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            contentHeight,
            rule.topAnchor.constraint(equalTo: content.topAnchor),
            rule.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            rule.heightAnchor.constraint(equalToConstant: 1),
            terminal.topAnchor.constraint(equalTo: rule.bottomAnchor),
            terminal.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            terminal.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            terminal.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            close.topAnchor.constraint(equalTo: content.topAnchor, constant: 7),
            close.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -9),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func raise(height: CGFloat) {
        guard height > 0 else { return }
        isUp = true
        contentHeight.constant = height
        rule.isHidden = false
        close.isHidden = false
        isHidden = false
    }

    /// How tall the shell stands, for a card resized while the drawer is already up.
    func resize(height: CGFloat) {
        guard isUp, height > 0 else { return }
        contentHeight.constant = height
    }

    /// Puts the drawer away at once, for the panel going with it.
    func lowerNow() {
        isUp = false
        isHidden = true
        suspend()
    }

    /// Lets go of the shell once the slide down is over, unless the drawer was raised again.
    func lowerIfStillDown() {
        guard !isUp else { return }
        isHidden = true
        suspend()
    }

    func show(profileID: String, server: String, backend: any CodingAgentBackend) {
        guard shownProfileID != profileID else { return }
        if shownProfileID != nil { pane.suspend() }
        shownProfileID = profileID
        pane.applyTypeScale()
        pane.show(
            profileID: profileID, server: server, backend: backend, directory: nil, sessionID: nil)
        pane.setCaptionTrailing(38)
    }

    func suspend() {
        pane.suspend()
        shownProfileID = nil
    }

    func applyTypeScale() {
        pane.applyTypeScale()
    }

    func takeFocus() {
        pane.takeFocus()
    }

    func ownsFocus(in window: NSWindow?) -> Bool {
        pane.ownsFocus(in: window)
    }
}
