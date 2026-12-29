import AppKit
import TailscodeCore

/// Escape puts the sheet away, which is never an answer to what it asks.
private final class CloudSheetWindow: NSWindow {
    var onCancel: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// A page about the cloud as a sheet no taller than what it says: words that scroll where the screen is low, and at
/// the foot what can be pressed, which never scrolls away.
@MainActor
class CloudSheet: NSObject {
    private static var open: [CloudSheet] = []

    static let margin: CGFloat = 24
    static let width: CGFloat = 460
    /// How wide a line of the page is.
    static var inside: CGFloat { width - 2 * margin }

    let window: NSWindow
    let column = NSStackView()
    let foot = NSStackView()
    private let scroll: NSScrollView
    private let scrollHeight: NSLayoutConstraint
    private var after: (@MainActor () -> Void)?
    /// While something is on its way that a closed sheet would lose.
    var isHeld = false

    init(title: String) {
        let sheet = CloudSheetWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window = sheet
        scroll = MacDialogs.scrollColumn(holding: column)
        scrollHeight = scroll.heightAnchor.constraint(equalToConstant: 200)
        super.init()
        sheet.isReleasedWhenClosed = false
        sheet.title = title
        sheet.appearance = MacTheme.Chrome.appearance
        sheet.onCancel = { [weak self] in self?.cancel() }
        assemble()
        fill()
        settle()
    }

    private func assemble() {
        for stack in [column, foot] {
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.translatesAutoresizingMaskIntoConstraints = false
        }
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(top: 22, left: Self.margin, bottom: MacTheme.Spacing.m, right: Self.margin)
        foot.spacing = MacTheme.Spacing.s
        let content = NSView()
        content.addSubview(scroll)
        content.addSubview(foot)
        window.contentView = content
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: Self.width),
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scrollHeight,
            foot.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: MacTheme.Spacing.s),
            foot.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: Self.margin),
            foot.widthAnchor.constraint(equalToConstant: Self.inside),
            foot.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
        ])
    }

    /// Puts the page together. Called once.
    func fill() {}

    /// Has the window follow its words, up to what the screen has room for.
    func settle() {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let screen = (window.sheetParent ?? window).screen ?? NSScreen.main
        let room = max(320, (screen?.visibleFrame.height ?? 800) - 140)
        let feet = foot.fittingSize.height + MacTheme.Spacing.s + 20
        scrollHeight.constant = min(ceil(column.fittingSize.height), room - feet)
        let size = NSSize(width: Self.width, height: ceil(scrollHeight.constant + feet))
        guard abs(content.frame.height - size.height) > 0.5 else { return }
        window.setContentSize(size)
    }

    /// Shows the page over a window, or over the sheet that already stands on it.
    func rise(over host: NSWindow?) {
        guard var front = host ?? NSApp.keyWindow ?? NSApp.mainWindow else { return }
        while let sheet = front.attachedSheet { front = sheet }
        guard !Self.open.contains(where: { type(of: $0) == type(of: self) }) else { return }
        Self.open.append(self)
        front.beginSheet(window) { [weak self] _ in
            MainThread.call {
                guard let self else { return }
                Self.open.removeAll { $0 === self }
                self.after?()
                self.after = nil
            }
        }
        settle()
    }

    /// - Parameter then: goes on once the sheet is out of the way.
    func close(then: (@MainActor () -> Void)? = nil) {
        guard let parent = window.sheetParent else { return }
        after = then
        parent.endSheet(window)
    }

    func cancel() {
        guard !isHeld else { return }
        close()
    }
}

/// What a page is made of.
extension CloudSheet {
    func add(_ part: NSView, gap: CGFloat? = nil) {
        column.addArrangedSubview(part)
        if let gap { column.setCustomSpacing(gap, after: part) }
    }

    /// Words as wide as the room they are given, which they are measured by before anything is laid out.
    static func words(
        _ text: String, _ role: TypeRole, _ color: NSColor = MacTheme.Color.label, width: CGFloat = inside
    ) -> NSTextField {
        let label = RowKit.wrapping(text, font: MacTheme.Ramp.font(role), color: color)
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width
        label.widthAnchor.constraint(equalToConstant: width).isActive = true
        return label
    }

    static func headline(_ text: String, width: CGFloat = inside) -> NSTextField {
        let label = words(text, .panelTitle, width: width)
        label.font = .systemFont(ofSize: 20 * MacTheme.UIScale.factor, weight: .bold)
        label.setAccessibilityRole(.staticText)
        label.setAccessibilitySubrole(.init(rawValue: "AXHeading"))
        return label
    }

    static func stack(_ views: [NSView], spacing: CGFloat, across: Bool = false) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = across ? .horizontal : .vertical
        stack.alignment = across ? .centerY : .leading
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    /// The mark of a row, as wide as every other of its column.
    static func mark(_ symbol: String, color: NSColor = MacTheme.Color.accent, side: CGFloat = 24) -> NSImageView {
        let mark = NSImageView()
        mark.image = StudioTheme.symbol(symbol, size: 15 * MacTheme.UIScale.factor, weight: .medium)
        mark.contentTintColor = color
        mark.imageScaling = .scaleNone
        mark.setAccessibilityElement(false)
        mark.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: side),
            mark.heightAnchor.constraint(equalToConstant: ceil(StudioTheme.height(of: .rowTitleStrong))),
        ])
        return mark
    }

    static func link(_ title: String, _ url: URL) -> NSButton {
        let button = RowKit.linkButton(title) { NSWorkspace.shared.open(url) }
        button.contentTintColor = MacTheme.Color.secondaryLabel
        button.setAccessibilityRole(.link)
        return button
    }

    static var links: NSStackView {
        stack(
            [link(CloudWords.privacy, ProPlans.privacyURL), link(CloudWords.rules, CloudPlans.rulesURL)],
            spacing: MacTheme.Spacing.l, across: true)
    }

    static func button(_ title: String, prominent: Bool = false, _ act: @escaping @MainActor () -> Void) -> NSButton {
        let button = RowKit.ActionButton(title: title) { act() }
        button.controlSize = .large
        button.translatesAutoresizingMaskIntoConstraints = false
        if prominent { button.bezelColor = MacTheme.Color.accent }
        return button
    }

    /// The buttons at the foot, the one that goes on at the end of the line where this Mac has it.
    func addButtons(_ buttons: [NSButton], beside: NSView? = nil) {
        let row = Self.stack([beside, RowKit.spacer()].compactMap { $0 } + buttons, spacing: MacTheme.Spacing.s, across: true)
        foot.addArrangedSubview(row)
        row.widthAnchor.constraint(equalToConstant: Self.inside).isActive = true
    }
}

/// The ground a group of lines stands on.
@MainActor
final class CloudCard: StudioRaisedView {
    static let inset: CGFloat = 14
    /// How wide a line on the card is.
    static var inside: CGFloat { CloudSheet.inside - 2 * inset }

    init(_ views: [NSView], spacing: CGFloat = MacTheme.Spacing.s) {
        super.init(radius: MacTheme.Radius.card)
        translatesAutoresizingMaskIntoConstraints = false
        let rows = CloudSheet.stack(views, spacing: spacing)
        addSubview(rows)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: CloudSheet.inside),
            rows.topAnchor.constraint(equalTo: topAnchor, constant: Self.inset),
            rows.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            rows.widthAnchor.constraint(equalToConstant: Self.inside),
            rows.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.inset),
        ])
        self.rows = rows
    }

    private(set) var rows = NSStackView()

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// A push button with a second, quieter line inside it: what a press costs, said before it.
@MainActor
final class DetailButton: NSButton {
    var onPress: (() -> Void)?
    private var wants = NSSize.zero

    init() {
        super.init(frame: .zero)
        setButtonType(.momentaryPushIn)
        bezelStyle = .flexiblePush
        controlSize = .large
        target = self
        action = #selector(fire)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// - Parameter detail: the line under the title, which a button without one is as tall as any other for.
    func say(_ words: String, detail: String?, isLeading: Bool = false) {
        bezelColor = isLeading ? MacTheme.Color.accent : nil
        let ink = isLeading ? MacTheme.Color.onAccent : MacTheme.Color.label
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let text = NSMutableAttributedString(
            string: words, attributes: [.font: MacTheme.Ramp.font(.control), .foregroundColor: ink, .paragraphStyle: centred])
        if let detail {
            text.append(
                NSAttributedString(
                    string: "\n" + detail,
                    attributes: [
                        .font: MacTheme.Ramp.font(.panelFootnote), .paragraphStyle: centred,
                        .foregroundColor: isLeading ? ink.withAlphaComponent(0.8) : MacTheme.Color.secondaryLabel,
                    ]))
        }
        cell?.wraps = true
        cell?.usesSingleLineMode = false
        attributedTitle = text
        setAccessibilityLabel(words)
        setAccessibilityHelp(detail)
        let size = text.size()
        wants = NSSize(width: ceil(size.width) + 36, height: max(32, ceil(size.height) + 14))
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize { wants }

    @objc private func fire() { onPress?() }
}
