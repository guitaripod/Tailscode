import AppKit
import TailscodeCore

/// How the chats should look, asked once over the window as a newcomer's first machine lands: the
/// same picker Settings has, already on the detailed rows, so Return alone goes on.
@MainActor
final class ChatLookSheet: NSObject {
    private static var open: ChatLookSheet?

    private let sheet = ChatLookWindow(
        contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
    private let picker = ChatLookPicker()
    private let explanation = MacDialogs.detailLabel("", wraps: true)

    private static let size = NSSize(width: 820, height: 430)

    /// Asks when it is still due and returns once it is answered, at once when it is not.
    static func askIfDue(over host: NSWindow?) async {
        guard ChatLookOffer.isDue(holding: ServerDirectory.shared.profiles), let host, host.attachedSheet == nil else { return }
        await present(over: host)
    }

    static func present(over host: NSWindow) async {
        guard open == nil else { return }
        ChatLookOffer.noteAsked()
        let made = ChatLookSheet()
        open = made
        await withCheckedContinuation { (answered: CheckedContinuation<Void, Never>) in
            host.beginSheet(made.sheet) { _ in
                MainThread.call {
                    open = nil
                    answered.resume()
                }
            }
        }
    }

    private override init() {
        super.init()
        sheet.isReleasedWhenClosed = false
        sheet.title = ChatListSettingsWords.offerTitle
        sheet.onCancel = { [weak self] in self?.finish() }
        sheet.contentView = makeContent()
        picker.onPick = { [weak self] preset in
            ChatListSettingsStore.update { $0.preset = preset }
            self?.show()
        }
        show()
        if let content = sheet.contentView {
            content.layoutSubtreeIfNeeded()
            sheet.setContentSize(content.fittingSize)
        }
    }

    private func show() {
        let preset = ChatListSettingsStore.current.preset
        picker.show(preset)
        explanation.stringValue = preset.explanation
    }

    private func finish() {
        sheet.sheetParent?.endSheet(sheet)
    }

    private func makeContent() -> NSView {
        let title = NSTextField(wrappingLabelWithString: ChatListSettingsWords.offerTitle)
        title.font = MacTheme.Ramp.font(.panelTitle)
        title.textColor = MacTheme.Color.label
        let detail = MacDialogs.detailLabel(ChatListSettingsWords.offerDetail, wraps: true)
        let go = RowKit.ActionButton(title: ChatListSettingsWords.offerConfirm) { [weak self] in self?.finish() }
        go.keyEquivalent = "\r"
        go.setContentHuggingPriority(.required, for: .horizontal)
        let root = NSView()
        for view in [title, detail, picker, explanation, go] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        let inset = MacTheme.Spacing.l
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: Self.size.width),
            title.topAnchor.constraint(equalTo: root.topAnchor, constant: inset),
            title.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            title.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            detail.topAnchor.constraint(equalTo: title.bottomAnchor, constant: MacTheme.Spacing.xs),
            detail.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            detail.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            picker.topAnchor.constraint(equalTo: detail.bottomAnchor, constant: inset),
            picker.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            picker.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            go.topAnchor.constraint(equalTo: picker.bottomAnchor, constant: inset),
            go.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            go.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
            explanation.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            explanation.trailingAnchor.constraint(equalTo: go.leadingAnchor, constant: -inset),
            explanation.centerYAnchor.constraint(equalTo: go.centerYAnchor),
        ])
        return root
    }
}

/// Escape goes on like the button does: the look that is on stays on.
private final class ChatLookWindow: NSWindow {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}
