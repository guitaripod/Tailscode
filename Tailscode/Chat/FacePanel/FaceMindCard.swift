import TailscodeCore
import UIKit

/// Who answers and how hard, on the panel's one large card: the maker's mark and the model's name as big as anything on
/// it, and the effort ladder under them with what the level in force means.
@MainActor
final class FaceMindCard: UIView {
    static let corner: CGFloat = 32

    let models = FaceKey(corner: 22)
    let ladder = FaceLadder()

    private let mark = UIImageView()
    private let name = FaceKey.label(.title2, size: 24, weight: .bold, ink: Theme.Color.onGlass)
    private let detail = FaceKey.label(.footnote, size: 13, weight: .regular, ink: FaceGlass.quiet)
    private let chevron = FaceKey.glyph("chevron.up.chevron.down", size: 13, weight: .semibold, ink: FaceGlass.quiet)
    private let caption = FaceKey.label(.footnote, size: 13, weight: .regular, ink: FaceGlass.quiet)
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
        ladder.onTry = { [weak self] rung in self?.caption.text = rung?.caption }

        let below = UIStackView(arrangedSubviews: [ladder, caption])
        below.axis = .vertical
        below.spacing = 9
        below.isLayoutMarginsRelativeArrangement = true
        below.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 6, trailing: 8)
        caption.textAlignment = .center
        column.axis = .vertical
        column.addArrangedSubview(models)
        column.addArrangedSubview(below)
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
        ladder.superview?.isHidden = !mind.hasLadder
        ladder.show(options: mind.model.options, model: mind.model.modelID, effort: mind.model.effort)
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
