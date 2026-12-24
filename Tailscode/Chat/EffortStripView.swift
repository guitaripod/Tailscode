import TailscodeCore
import UIKit

/// The effort ladder laid flat across the top of the catalog, so the sheet that chooses a model
/// can also say how hard it will work. It is the pill's own ladder, not a second one: the same
/// rungs as the rail in the same cold-to-hot order with the server's choice as the first stop, the
/// same five bars under the same words, and under the row the same sentence for what the held
/// level means.
///
/// It acts on the model the chat already runs and is live — a level is something a person nudges
/// while looking at the list, not something submitted with a row. A level is tapped or slid to, a
/// tick for every rung crossed.
@MainActor
final class EffortStripView: UIView {
    var onSet: ((String?) -> Void)?
    /// Laid flat for a short screen: the sentence beside the name, and each rung's bars beside its
    /// word on a lower row.
    var isFlat = false {
        didSet {
            guard isFlat != oldValue else { return }
            arrange()
            render()
        }
    }

    private let card = UIView()
    private let mark = UIImageView()
    private let heading = UILabel()
    private let context = UILabel()
    private let segments = UIStackView()
    private let caption = UILabel()
    private let top = UIStackView()
    private let column = UIStackView()
    private let spacer = UIView()
    private var padding: [NSLayoutConstraint] = []
    private let sideways = SidewaysOnly()
    private var rungs: [EffortRung] = []
    private var buttons: [UIControl] = []
    private var effort: String?
    private var options: [String] = []
    private var modelID: String?
    private var modelName = ""
    private var chip: ModelChip?
    private var maker: MarkLook?
    private var contextWord = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func build() {
        card.backgroundColor = UIColor.label.withAlphaComponent(0.05)
        card.layer.cornerRadius = 18
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.label.withAlphaComponent(0.07).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)

        heading.font = Theme.Ramp.font(.rowTitleStrong)
        heading.textColor = Theme.Color.label
        heading.adjustsFontForContentSizeCategory = true
        heading.numberOfLines = 0
        context.font = Theme.Ramp.font(.rowMeta)
        context.textColor = Theme.Color.tertiaryLabel
        context.adjustsFontForContentSizeCategory = true
        context.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)

        [mark, heading, spacer, context].forEach(top.addArrangedSubview)
        top.axis = .horizontal
        top.alignment = .center
        top.spacing = 7

        segments.axis = .horizontal
        segments.spacing = 4
        segments.distribution = .fillEqually
        let slide = UIPanGestureRecognizer(target: self, action: #selector(slid(_:)))
        slide.delegate = sideways
        segments.addGestureRecognizer(slide)

        caption.font = Theme.Ramp.font(.rowMeta)
        caption.textColor = Theme.Color.secondaryLabel
        caption.adjustsFontForContentSizeCategory = true
        caption.numberOfLines = 0

        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        heading.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        column.axis = .vertical
        column.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(column)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.xs),
            card.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.xs),
            card.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            card.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 10),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -10),
        ])
        arrange()

        isAccessibilityElement = false
        card.isAccessibilityElement = true
        card.accessibilityTraits = .adjustable
        card.accessibilityLabel = String(localized: "Effort")
        registerForTraitChanges([
            UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self,
            UITraitPreferredContentSizeCategory.self,
        ]) {
            (view: EffortStripView, _) in
            view.card.backgroundColor = UIColor.label.withAlphaComponent(0.05)
            view.card.layer.borderColor = UIColor.label.withAlphaComponent(0.07).cgColor
            view.render()
        }
    }

    /// Puts the sentence under the rungs, or beside the name when the card lies flat.
    private func arrange() {
        NSLayoutConstraint.deactivate(padding)
        padding = [
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: isFlat ? 8 : 12),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: isFlat ? -8 : -10),
        ]
        NSLayoutConstraint.activate(padding)
        column.spacing = isFlat ? 6 : 10
        caption.removeFromSuperview()
        caption.numberOfLines = isFlat ? 1 : 0
        if isFlat {
            top.insertArrangedSubview(caption, at: 2)
            top.setCustomSpacing(Theme.Spacing.s, after: heading)
        } else {
            top.setCustomSpacing(7, after: heading)
        }
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        ([top, segments] + (isFlat ? [] : [caption])).forEach(column.addArrangedSubview)
    }

    func render(
        modelName: String, chip: ModelChip?, mark: MarkLook? = nil, context: String, options: [String],
        effort: String?,
        modelID: String? = nil
    ) {
        let held = ModelEffort.surviving(effort, options: options)
        let isSame =
            !rungs.isEmpty && self.modelID == modelID && self.modelName == modelName
            && self.chip == chip && maker == mark && contextWord == context && self.options == options
            && self.effort == held
        guard !isSame else { return }
        self.modelID = modelID
        self.modelName = modelName
        self.chip = chip
        maker = mark
        self.contextWord = context
        self.options = options
        self.effort = held
        render()
    }

    private func render() {
        isHidden = !ModelEffort.isOffered(options: options)
        guard !isHidden else { return }
        rungs = Array(ModelDial.rungs(options: options, model: modelID).reversed())
        paintMark()
        heading.text = modelName
        context.text = contextWord

        segments.arrangedSubviews.forEach { $0.removeFromSuperview() }
        buttons = []
        for rung in rungs {
            let selected = rung.level == effort
            let button = UIControl()
            button.layer.cornerRadius = 12
            button.layer.cornerCurve = .continuous
            button.backgroundColor = UIColor.label.withAlphaComponent(selected ? 0.12 : 0.04)
            let meter = EffortMeterView(reading: EffortMeterView.Reading(rung: rung))
            meter.translatesAutoresizingMaskIntoConstraints = false
            let label = UILabel()
            label.attributedText = Self.word(rung, selected: selected)
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            label.textAlignment = .center
            let stack = UIStackView(arrangedSubviews: [meter, label])
            stack.axis = isFlat ? .horizontal : .vertical
            stack.alignment = .center
            stack.spacing = isFlat ? 6 : 5
            stack.isUserInteractionEnabled = false
            stack.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(stack)
            let resting = button.heightAnchor.constraint(equalToConstant: isFlat ? 36 : 50)
            resting.priority = .defaultLow
            NSLayoutConstraint.activate([
                stack.centerYAnchor.constraint(equalTo: button.centerYAnchor),
                stack.centerXAnchor.constraint(equalTo: button.centerXAnchor),
                stack.leadingAnchor.constraint(greaterThanOrEqualTo: button.leadingAnchor, constant: 2),
                stack.trailingAnchor.constraint(lessThanOrEqualTo: button.trailingAnchor, constant: -2),
                stack.topAnchor.constraint(greaterThanOrEqualTo: button.topAnchor, constant: isFlat ? 4 : 7),
                button.heightAnchor.constraint(greaterThanOrEqualToConstant: isFlat ? 36 : 50),
                resting,
            ])
            button.isAccessibilityElement = false
            let level = rung.level
            button.addAction(UIAction { [weak self] _ in self?.choose(level) }, for: .touchUpInside)
            segments.addArrangedSubview(button)
            buttons.append(button)
        }
        let held = rungs.first { $0.level == effort }
        caption.text = held?.caption
        card.accessibilityValue = held?.title
        card.accessibilityHint = String(localized: "Swipe up or down to change")
    }

    /// The mark of the company that makes the model; without one the family's dot, and a hollow
    /// circle where nobody has been chosen yet.
    private func paintMark() {
        if let maker {
            mark.image = BrandMarkImage.image(maker, side: 18)
            mark.tintColor = Theme.Color.brandMark(maker.mark)
            return
        }
        mark.image = chip.map { EffortMeterView.dotImage(Theme.Color.modelIdentity($0)) }
            ?? UIImage(
                systemName: "circle",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .semibold))?
            .withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)
    }

    private func choose(_ level: String?) {
        guard level != effort else { return }
        Theme.Haptics.notch()
        let old = effort
        effort = level
        render()
        onSet?(level)
        offerCostTip(from: old, to: level)
    }

    private func offerCostTip(from old: String?, to new: String?) {
        EffortCostTipAlert.offer(model: modelID, from: old, to: new, over: self)
    }

    @objc private func slid(_ gesture: UIPanGestureRecognizer) {
        guard gesture.state == .began || gesture.state == .changed, !buttons.isEmpty else { return }
        let x = gesture.location(in: segments).x
        guard let index = buttons.firstIndex(where: { $0.frame.minX - 2 <= x && x <= $0.frame.maxX + 2 })
        else { return }
        choose(rungs[index].level)
    }

    override func accessibilityIncrement() { step(by: 1) }
    override func accessibilityDecrement() { step(by: -1) }

    /// One level hotter or colder for a screen reader, along the same ladder a finger slides.
    private func step(by delta: Int) {
        let next = ModelDial.step(effort, by: delta, options: options)
        guard next != effort else { return }
        choose(next)
    }

    private static func word(_ rung: EffortRung, selected: Bool) -> NSAttributedString {
        let font = selected ? Theme.Ramp.font(.rowTitleStrong) : Theme.Ramp.font(.rowMeta)
        let ink = selected ? Theme.Color.label : Theme.Color.secondaryLabel
        guard rung.isPower else {
            let text = rung.level == nil ? String(localized: "server") : rung.title
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
        }
        let text = NSMutableAttributedString()
        let word = String(Ultracode.menuTitle.lowercased().prefix(5))
        for (index, letter) in word.enumerated() {
            text.append(
                NSAttributedString(
                    string: String(letter),
                    attributes: [
                        .font: font,
                        .foregroundColor: Theme.Color.modelRainbowLetter(index, of: word.count),
                    ]))
        }
        return text
    }
}

/// Lets a pan begin only when it moves more sideways than up or down, so a drag up or down over a
/// row of rungs belongs to the list the row sits in.
final class SidewaysOnly: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y)
    }
}
