import TailscodeCore
import UIKit

/// Who answers and what it did, on the panel's one large card: the maker's mark and the model's name as big as anything
/// on it, the turn as a row of beats with the words of the one picked out, and the instruments of the chat.
@MainActor
final class FaceMindCard: UIView {
    static let corner: CGFloat = 32

    let models = FaceKey(corner: 22)
    let pulse = FacePulse()
    /// The words of the step picked out, or what the turn came to. Pressed, it goes there.
    let step = FaceStepKey()
    let gauges = FaceGauges()

    private let mark = UIImageView()
    private let name = FaceKey.label(.title2, size: 24, weight: .bold, ink: Theme.Color.onGlass)
    private let detail = FaceKey.label(.footnote, size: 13, weight: .regular, ink: FaceGlass.quiet)
    private let chevron = FaceKey.glyph("chevron.up.chevron.down", size: 13, weight: .semibold, ink: FaceGlass.quiet)
    private let work = UIStackView()
    private let column = UIStackView()
    private var shown: FacePanelReading.Mind?

    private static let markSide: CGFloat = 42

    init() {
        super.init(frame: .zero)
        name.adjustsFontSizeToFitWidth = true
        name.minimumScaleFactor = 0.7
        mark.contentMode = .center
        let words = UIStackView(arrangedSubviews: [name, detail])
        words.axis = .vertical
        words.spacing = 1
        let row = UIStackView(arrangedSubviews: [mark, words, chevron])
        row.spacing = 12
        row.alignment = .center
        models.wear(row, inset: UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 12))
        pulse.onPick = { [weak self] beat in self?.word(beat) }

        work.addArrangedSubview(pulse)
        work.addArrangedSubview(step)
        work.axis = .vertical
        work.spacing = 4
        work.isLayoutMarginsRelativeArrangement = true
        work.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 0, trailing: 8)
        column.spacing = 4
        column.axis = .vertical
        column.addArrangedSubview(models)
        column.addArrangedSubview(work)
        column.addArrangedSubview(gauges)
        column.setCustomSpacing(8, after: work)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        let foot = column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10)
        foot.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: Self.markSide),
            mark.heightAnchor.constraint(equalToConstant: Self.markSide),
            models.heightAnchor.constraint(greaterThanOrEqualToConstant: 62),
            models.heightAnchor.constraint(greaterThanOrEqualTo: words.heightAnchor, constant: 14),
            column.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            foot,
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) { (card: FaceMindCard, _) in
            card.paintMark()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ mind: FacePanelReading.Mind) {
        guard mind != shown else { return }
        shown = mind
        name.text = mind.title
        detail.text = mind.subtitle
        detail.isHidden = mind.subtitle.isEmpty
        paintMark()
        models.isUserInteractionEnabled = mind.model.choosesModel
        models.showsMenuAsPrimaryAction = mind.hasParty
        models.isContextMenuInteractionEnabled = mind.hasParty
        chevron.image = UIImage(systemName: mind.hasParty ? "chevron.up.chevron.down" : "chevron.forward")
        chevron.isHidden = !mind.model.choosesModel
        models.accessibilityLabel = String(localized: "Model: \(mind.model.said ?? mind.title)")
        models.accessibilityValue = mind.subtitle
        work.isHidden = mind.pulse == nil
        pulse.show(mind.pulse, face: mind.face)
        gauges.show(mind.gauges)
        word(pulse.picked)
    }

    private func word(_ beat: TurnPulse.Beat?) {
        guard let pulse = shown?.pulse else { return }
        let told = beat ?? pulse.beats.last { $0.tone == .live || $0.tone == .attention }
        step.show(
            title: told?.title ?? pulse.summary, detail: told?.detail,
            fact: told.map { [$0.tally, "\($0.ordinal)/\(pulse.count)"].compactMap { $0 }.joined(separator: "  ") } ?? pulse.duration)
    }

    /// The beats stand up and the rings fill, once the card is on its way out of the face.
    func rise() {
        pulse.rise()
        gauges.rise()
    }

    private func paintMark() {
        mark.image = shown?.model.markImage(side: Self.markSide, in: traitCollection)
        mark.isHidden = shown?.model.modelWord.isEmpty ?? true
    }

    /// How tall the card is across `width`.
    func height(across width: CGFloat) -> CGFloat {
        systemLayoutSizeFitting(
            CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height.rounded(.up)
    }
}

/// One line about a step: what it was, the command or the file, what it changed and which step of the turn it is; or
/// about the turn, what it came to and how long it took.
@MainActor
final class FaceStepKey: FaceKey {
    private let words = FaceKey.label(.footnote, size: 13, weight: .medium, ink: Theme.Color.onGlass)
    private let fact = FaceKey.label(.footnote, size: 12, weight: .medium, ink: FaceGlass.quiet)

    init() {
        super.init(corner: 12)
        fact.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedDigitSystemFont(ofSize: 12, weight: .medium))
        fact.setContentCompressionResistancePriority(.required, for: .horizontal)
        fact.setContentHuggingPriority(.required, for: .horizontal)
        let door = FaceKey.glyph("arrow.up.forward", size: 10, weight: .bold, ink: FaceGlass.quiet)
        let row = UIStackView(arrangedSubviews: [words, fact, door])
        row.spacing = 6
        row.alignment = .center
        wear(row, inset: .zero)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 30).isActive = true
        heightAnchor.constraint(greaterThanOrEqualTo: words.heightAnchor, constant: 12).isActive = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(title: String, detail: String?, fact told: String?) {
        let text = NSMutableAttributedString(string: title)
        if let detail {
            text.append(
                NSAttributedString(
                    string: "  " + detail,
                    attributes: [
                        .foregroundColor: FaceGlass.quiet,
                        .font: UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 12, weight: .regular)),
                    ]))
        }
        words.attributedText = text
        fact.text = told
        fact.isHidden = told == nil
        accessibilityLabel = [title, detail, told].compactMap { $0 }.joined(separator: ", ")
    }
}
