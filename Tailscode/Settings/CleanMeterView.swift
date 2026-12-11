import TailscodeCore
import UIKit

/// How much reading a stop leaves of a reply: the share it cuts large, the words and the reading
/// time before and after beside it, and a bar whose filled part is what is left to read, sliding
/// to its new length when the stop moves.
final class CleanMeterView: UIView {
    private let cut = UILabel()
    private let words = UILabel()
    private let time = UILabel()
    private let track = UIView()
    private let fill = UIView()
    private var kept: CGFloat = 1

    override init(frame: CGRect) {
        super.init(frame: frame)
        cut.font = UIFont.monospacedDigitSystemFont(
            ofSize: Theme.Font.capped(.title1, maximum: 40).pointSize, weight: .bold)
        cut.textColor = Theme.Color.accent
        cut.setContentHuggingPriority(.required, for: .horizontal)
        cut.setContentCompressionResistancePriority(.required, for: .horizontal)
        words.font = UIFont.monospacedDigitSystemFont(
            ofSize: Theme.Font.capped(.subheadline, maximum: 20).pointSize, weight: .semibold)
        words.textColor = Theme.Color.label
        words.adjustsFontSizeToFitWidth = true
        words.minimumScaleFactor = 0.8
        time.font = UIFont.monospacedDigitSystemFont(
            ofSize: Theme.Font.capped(.footnote, maximum: 17).pointSize, weight: .regular)
        time.textColor = Theme.Color.secondaryLabel
        time.adjustsFontSizeToFitWidth = true
        time.minimumScaleFactor = 0.8
        let column = UIStackView(arrangedSubviews: [words, time])
        column.axis = .vertical
        column.spacing = 1
        let row = UIStackView(arrangedSubviews: [cut, column])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 14
        track.backgroundColor = Theme.Color.label.withAlphaComponent(0.08)
        track.layer.cornerRadius = 4
        track.clipsToBounds = true
        fill.backgroundColor = Theme.Color.accent
        fill.layer.cornerRadius = 4
        track.addSubview(fill)
        let all = UIStackView(arrangedSubviews: [row, track])
        all.axis = .vertical
        all.spacing = 10
        all.translatesAutoresizingMaskIntoConstraints = false
        addSubview(all)
        NSLayoutConstraint.activate([
            all.topAnchor.constraint(equalTo: topAnchor),
            all.bottomAnchor.constraint(equalTo: bottomAnchor),
            all.leadingAnchor.constraint(equalTo: leadingAnchor),
            all.trailingAnchor.constraint(equalTo: trailingAnchor),
            track.heightAnchor.constraint(equalToConstant: 8),
        ])
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(before: Int, after: Int, animated: Bool) {
        let share = before == 0 ? 1 : min(1, Double(after) / Double(before))
        let percent = Int(((1 - share) * 100).rounded())
        cut.text = percent == 0 ? "0%" : "\u{2212}\(percent)%"
        cut.textColor = percent == 0 ? Theme.Color.tertiaryLabel : Theme.Color.accent
        let number = NumberFormatter.localizedString(from: NSNumber(value: after), number: .decimal)
        let whole = NumberFormatter.localizedString(from: NSNumber(value: before), number: .decimal)
        words.text = after == before
            ? Localized.text("%@ words", whole) : Localized.text("%@ of %@ words", number, whole)
        time.text = after == before
            ? Localized.text("%@ to read", CleanReceipt.duration(reading: before))
            : Localized.text(
                "%@ to read instead of %@", CleanReceipt.duration(reading: after),
                CleanReceipt.duration(reading: before))
        accessibilityLabel = [cut.text, words.text, time.text].compactMap { $0 }.joined(separator: ", ")
        kept = CGFloat(share)
        guard animated else {
            setNeedsLayout()
            return
        }
        UIView.animate(
            withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.3,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.placeFill()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeFill()
    }

    private func placeFill() {
        track.layoutIfNeeded()
        fill.frame = CGRect(x: 0, y: 0, width: max(8, track.bounds.width * kept), height: track.bounds.height)
        fill.backgroundColor = kept >= 0.999 ? Theme.Color.tertiaryLabel : Theme.Color.accent
    }
}
