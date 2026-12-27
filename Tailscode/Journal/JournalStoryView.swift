import TailscodeCore
import TailscodeMetal
import UIKit

/// The head of the page: which day it is with a step to either side, what the day comes to in one
/// headline, and the sentence under it. All of it keeps its room while it is still to be written.
final class JournalStoryView: UIView {
    var onStep: ((Int) -> Void)?
    var onPick: ((UIView) -> Void)?

    let headline: InkView
    private let lede: InkView
    private let date = UIButton(configuration: .plain())
    private let earlier = UIButton(configuration: .plain())
    private let later = UIButton(configuration: .plain())
    private let column = UIStackView()

    override init(frame: CGRect) {
        let traits = UITraitCollection.current
        headline = InkView(style: JournalStyle.headline(traits))
        lede = InkView(style: JournalStyle.lede(traits))
        super.init(frame: frame)
        headline.accessibilityTraits = .header
        date.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)
        date.configuration?.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .systemFont(ofSize: 13, weight: .semibold))
            return outgoing
        }
        date.configuration?.baseForegroundColor = Theme.Color.secondaryLabel
        date.addAction(UIAction { [weak self] _ in if let self { onPick?(date) } }, for: .primaryActionTriggered)
        date.accessibilityHint = String(localized: "Choose a day")
        for (button, symbol, step, name) in [
            (earlier, "chevron.backward", -1, JournalWords.earlier), (later, "chevron.forward", 1, JournalWords.later),
        ] {
            button.configuration?.image = UIImage(systemName: symbol)
            button.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            button.configuration?.baseForegroundColor = Theme.Color.secondaryLabel
            button.accessibilityLabel = name
            button.addAction(UIAction { [weak self] _ in self?.onStep?(step) }, for: .primaryActionTriggered)
            button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        let row = UIStackView(arrangedSubviews: [date, UIView(), earlier, later])
        row.alignment = .center
        column.axis = .vertical
        column.spacing = 10
        [row, headline, lede].forEach(column.addArrangedSubview)
        column.setCustomSpacing(2, after: row)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor), column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor), column.trailingAnchor.constraint(equalTo: trailingAnchor),
            date.leadingAnchor.constraint(equalTo: column.leadingAnchor, constant: -10),
        ])
        registerForTraitChanges(JournalRowView.inkTraits) { (story: Self, _) in story.dress() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func dress() {
        headline.style = JournalStyle.headline(traitCollection)
        lede.style = JournalStyle.lede(traitCollection)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { dress() }
    }

    func show(_ board: JournalBoard) {
        let still = UIAccessibility.isReduceMotionEnabled
        headline.isStill = still
        lede.isStill = still
        let name = JournalWords.name(board.span)
        let day = name == board.date ? name : name + " · " + board.date
        if date.configuration?.title != day.uppercased() {
            date.configuration?.title = day.uppercased()
            date.accessibilityLabel = day
        }
        later.isEnabled = board.span.stepped(by: 1).isWithinReach()
        earlier.isEnabled = board.span.stepped(by: -1).isWithinReach()
        headline.show(.init(board.headline, lines: 2))
        lede.isHidden = board.lede == nil
        if let words = board.lede { lede.show(.init(words, lines: 3)) }
    }
}
