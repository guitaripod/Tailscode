import AppKit
import TailscodeCore
import TailscodeMetal

/// One chat's part in the day: the sign of what sort of work it was, the sentence it came to, and
/// under it which chat, how much and what still waits. Its changes open under it.
final class JournalRowView: NSView {
    private static let changesShown = 14

    var onOpen: ((JournalBoard.Row) -> Void)?
    var onToggle: ((JournalBoard.Row) -> Void)?

    private(set) var row: JournalBoard.Row?
    private let tile = RowKit.Ground(frame: .zero)
    private let sign = NSImageView()
    private let ink: InkView
    private let chat = RowKit.label("", font: JournalLook.small(), color: MacTheme.Color.secondaryLabel)
    private let unsent = RowKit.label("", font: JournalLook.small(), color: MacTheme.Color.danger)
    private let fold = NSButton(title: "", target: nil, action: nil)
    private let foot = NSStackView()
    private let changes = FillingStack(topDown: true)
    private let glow = RowKit.Ground(frame: .zero)
    private lazy var surface = PressSurface(content: body, outset: NSEdgeInsets(), radius: 0)
    private let body = NSView()
    private var isOpen = false

    init() {
        ink = InkView(style: JournalLook.line(on: NSView()))
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        tile.radius = 8
        sign.translatesAutoresizingMaskIntoConstraints = false
        sign.imageScaling = .scaleNone
        tile.addSubview(sign)
        chat.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        unsent.setContentCompressionResistancePriority(.required, for: .horizontal)
        fold.isBordered = false
        fold.imagePosition = .imageTrailing
        fold.imageHugsTitle = true
        fold.target = self
        fold.action = #selector(folded)
        fold.setContentCompressionResistancePriority(.required, for: .horizontal)
        fold.setContentHuggingPriority(.required, for: .horizontal)
        HoverPlate.attach(to: fold, placement: .over, radius: 6)
        for view in [chat, unsent, RowKit.spacer(), fold] { foot.addArrangedSubview(view) }
        foot.spacing = 8
        foot.alignment = .centerY
        changes.spacing = 6
        changes.isHidden = true
        let words = FillingStack(views: [ink, foot, changes])
        words.spacing = 2
        words.setCustomSpacing(8, after: foot)
        for view in [tile, words] { body.addSubview(view) }
        let beside = words.centerYAnchor.constraint(equalTo: tile.centerYAnchor)
        beside.priority = .defaultLow
        let low = body.heightAnchor.constraint(equalToConstant: 0)
        low.priority = .init(20)
        NSLayoutConstraint.activate([
            beside, low, tile.bottomAnchor.constraint(lessThanOrEqualTo: body.bottomAnchor, constant: -11),
            tile.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 13), tile.topAnchor.constraint(equalTo: body.topAnchor, constant: 11),
            tile.widthAnchor.constraint(equalToConstant: JournalLook.tileSide), tile.heightAnchor.constraint(equalToConstant: JournalLook.tileSide),
            sign.centerXAnchor.constraint(equalTo: tile.centerXAnchor), sign.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            words.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: 12),
            words.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -13),
            words.topAnchor.constraint(greaterThanOrEqualTo: body.topAnchor, constant: 9),
            words.bottomAnchor.constraint(lessThanOrEqualTo: body.bottomAnchor, constant: -8),
        ])
        glow.alphaValue = 0
        glow.radius = JournalLook.cardRadius - 6
        glow.pinned(in: self, inset: 3)
        surface.pinned(in: self)
        surface.onPress = { [weak self] in if let self, let row { onOpen?(row) } }
        surface.setAccessibilityElement(true)
        surface.setAccessibilityRole(.button)
        surface.setAccessibilityHelp(Localized.text("Opens the chat"))
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func dress() {
        ink.style = JournalLook.line(on: self)
        ink.isStill = JournalLook.isStill
        glow.fill = MacTheme.Color.accent.withAlphaComponent(0.18)
        for label in [chat, unsent] { label.font = JournalLook.small() }
        fold.font = JournalLook.small(.medium)
        fold.contentTintColor = MacTheme.Color.secondaryLabel
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    func show(_ next: JournalBoard.Row, isOpen: Bool) {
        ink.show(.init(next.words, lines: 1))
        guard next != row || isOpen != self.isOpen else { return }
        let was = row
        row = next
        setSign(next, was: was)
        chat.stringValue = next.title
        chat.isHidden = next.title == next.words.text
        unsent.stringValue = next.unsent > 0 ? JournalWords.unsent(next.unsent) : ""
        unsent.isHidden = next.unsent == 0
        fold.isHidden = next.changes.isEmpty
        fold.title = JournalWords.changes(next.changes.count)
        fold.image = JournalLook.symbol(isOpen ? "chevron.up" : "chevron.down", size: 9, weight: .bold)
        foot.isHidden = chat.isHidden && fold.isHidden && unsent.isHidden
        surface.setAccessibilityLabel(next.spoken)
        surface.menu = menu(next)
        guard isOpen != self.isOpen || (isOpen && next.changes != was?.changes) else { return }
        self.isOpen = isOpen
        setChanges(isOpen ? next.changes : [])
    }

    /// The sign comes with the first word about the chat, so it says that somebody has looked.
    private func setSign(_ next: JournalBoard.Row, was: JournalBoard.Row?) {
        let symbol = next.isAsking ? "questionmark" : next.kind?.symbol ?? (next.changes.isEmpty ? "bubble.left" : "circle.dotted")
        let tint = next.isAsking ? MacTheme.Color.warning : next.kind.map(JournalLook.tint) ?? MacTheme.Color.secondaryLabel
        if let image = JournalLook.symbol(symbol, size: 13) {
            if let was, was.kind != next.kind, window != nil, !JournalLook.isStill {
                sign.setSymbolImage(image, contentTransition: .replace.downUp)
            } else {
                sign.image = image
            }
        }
        sign.contentTintColor = tint
        tile.fill = tint.withAlphaComponent(next.kind == nil && !next.isAsking ? 0.10 : 0.17)
        tile.needsDisplay = true
        if next.isWorking, !JournalLook.isStill {
            sign.addSymbolEffect(.pulse, options: .repeating)
        } else {
            sign.removeAllSymbolEffects()
        }
    }

    private func setChanges(_ next: [JournalPage.Change]) {
        changes.arrangedSubviews.forEach { $0.removeFromSuperview() }
        changes.isHidden = next.isEmpty
        for change in next.suffix(Self.changesShown).reversed() { changes.addArrangedSubview(Self.line(change)) }
        guard next.count > Self.changesShown else { return }
        changes.addArrangedSubview(
            RowKit.label(JournalWords.showMore(next.count - Self.changesShown), font: JournalLook.small(), color: MacTheme.Color.secondaryLabel))
    }

    private static func line(_ change: JournalPage.Change) -> NSView {
        let time = RowKit.label(change.at.formatted(date: .omitted, time: .shortened), font: JournalLook.small(), color: MacTheme.Color.secondaryLabel)
        time.setContentHuggingPriority(.required, for: .horizontal)
        time.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = RowKit.label(
            JournalText.lead(change.subject), font: JournalLook.small(), color: change.pushed == false ? MacTheme.Color.danger : MacTheme.Color.label)
        words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        words.toolTip = change.subject
        let row = NSStackView(views: [time, words])
        row.alignment = .firstBaseline
        row.spacing = 10
        return row
    }

    private func menu(_ row: JournalBoard.Row) -> NSMenu {
        let menu = NSMenu()
        for (title, action) in [(Localized.text("Open Chat"), #selector(opened)), (Localized.text("Copy"), #selector(copied))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        guard !row.changes.isEmpty else { return menu }
        let item = NSMenuItem(title: JournalWords.changes(row.changes.count), action: #selector(folded), keyEquivalent: "")
        item.target = self
        menu.insertItem(item, at: 1)
        return menu
    }

    @objc private func folded() { if let row { onToggle?(row) } }
    @objc private func opened() { if let row { onOpen?(row) } }
    @objc private func copied() { if let row { RowKit.copyToClipboard(row.words.text) } }

    /// Lights up for a moment, for whoever was sent here by a name over the page.
    func beckon() {
        glow.alphaValue = 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = JournalLook.isStill ? 0 : 1.4
            glow.animator().alphaValue = 0
        }
    }
}
