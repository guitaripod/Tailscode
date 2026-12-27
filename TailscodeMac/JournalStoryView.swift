import AppKit
import TailscodeCore
import TailscodeMetal

/// The head of the page: which day it is with a step to either side, what the day comes to in one
/// headline, and the sentence under it. All of it keeps its room while it is still to be written.
final class JournalStoryView: NSView {
    var onStep: ((Int) -> Void)?
    var onPick: ((NSView) -> Void)?

    private let headline: InkView
    private let lede: InkView
    private let date = NSButton(title: "", target: nil, action: nil)
    private let earlier = NSButton(title: "", target: nil, action: nil)
    private let later = NSButton(title: "", target: nil, action: nil)

    init() {
        let blank = NSView()
        headline = InkView(style: JournalLook.headline(on: blank))
        lede = InkView(style: JournalLook.lede(on: blank))
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        headline.setAccessibilityRole(.init(rawValue: "AXHeading"))
        date.isBordered = false
        date.target = self
        date.action = #selector(picked)
        date.toolTip = Localized.text("Choose a day")
        HoverPlate.attach(to: date, placement: .over, radius: 6)
        for (button, symbol, name, key) in [
            (earlier, "chevron.backward", JournalWords.earlier, "["), (later, "chevron.forward", JournalWords.later, "]"),
        ] {
            button.image = JournalLook.symbol(symbol, size: 12)
            button.imagePosition = .imageOnly
            button.isBordered = false
            button.contentTintColor = MacTheme.Color.secondaryLabel
            button.toolTip = name
            button.setAccessibilityLabel(name)
            button.keyEquivalent = key
            button.keyEquivalentModifierMask = .command
            button.target = self
            button.action = #selector(stepped)
            HoverPlate.attach(to: button, placement: .over, radius: 6)
            button.widthAnchor.constraint(equalToConstant: 28).isActive = true
            button.heightAnchor.constraint(equalToConstant: 26).isActive = true
        }
        let row = NSStackView(views: [date, RowKit.spacer(), earlier, later])
        row.spacing = 4
        row.alignment = .centerY
        row.edgeInsets.left = -2
        let column = FillingStack(views: [row, headline, lede])
        column.spacing = 10
        column.setCustomSpacing(4, after: row)
        column.pinned(in: self)
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func dress() {
        headline.style = JournalLook.headline(on: self)
        lede.style = JournalLook.lede(on: self)
        headline.isStill = JournalLook.isStill
        lede.isStill = JournalLook.isStill
        date.font = .systemFont(ofSize: 11.5 * MacTheme.UIScale.factor, weight: .semibold)
        date.contentTintColor = MacTheme.Color.secondaryLabel
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    func show(_ board: JournalBoard) {
        let name = JournalWords.name(board.span)
        let day = name == board.date ? name : name + " · " + board.date
        date.title = day.uppercased()
        date.setAccessibilityLabel(day)
        later.isEnabled = board.span.stepped(by: 1).isWithinReach()
        earlier.isEnabled = board.span.stepped(by: -1).isWithinReach()
        headline.show(.init(board.headline, lines: 1))
        lede.isHidden = board.lede == nil
        if let words = board.lede { lede.show(.init(words, lines: 2)) }
    }

    @objc private func stepped(_ sender: NSButton) { onStep?(sender === earlier ? -1 : 1) }
    @objc private func picked() { onPick?(date) }
}
