import TailscodeCore
import UIKit

/// A window into a turn already being worked, because the first seconds of the app should show the
/// product running rather than describe it. The whole window is one control: it is the way into the
/// demo, and its reveal is a single performance of the turn from the question to the answer, never a
/// loop.
@MainActor
final class WelcomeTurnView: UIControl {
    var onTap: (() -> Void)?

    private let mark = UIView()
    private let studioLabel = UILabel()
    private let dotLabel = UILabel()
    private let demoLabel = UILabel()
    private let pill = RunningPillView()
    private let promptBubble = UIView()
    private let promptLabel = UILabel()
    private let promptRow = UIStackView()
    private let completedRow = UIStackView()
    private let sentenceLabel = UILabel()
    private let runningRow = UIStackView()
    private let spinner = ActivityBadgeView(pointSize: 11)
    private let passed = WelcomeTurnView.checkmark()
    private let stateLabel = WelcomeTurnView.label(
        String(localized: "running"), font: Theme.Ramp.font(.panelFootnote), color: Theme.Color.secondaryLabel)
    private let resultLabel = UILabel()
    private var hasRevealed = false

    private var revealTargets: [UIView] { [promptBubble, completedRow, sentenceLabel, runningRow] }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.groupedSurface
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.masksToBounds = true

        configureMark()
        configureHeaderLabels()
        configurePrompt()
        configurePromptRow()
        configureCompletedRow()
        configureSentence()
        configureRunningRow()
        configureResult()

        let header = makeHeader()
        let body = UIStackView(arrangedSubviews: [
            header, promptRow, completedRow, sentenceLabel, runningRow, resultLabel,
        ])
        body.axis = .vertical
        body.spacing = Theme.Spacing.s
        body.setCustomSpacing(Theme.Spacing.m, after: header)
        body.setCustomSpacing(Theme.Spacing.m, after: promptRow)
        body.setCustomSpacing(Theme.Spacing.m, after: completedRow)
        body.setCustomSpacing(Theme.Spacing.m, after: sentenceLabel)
        body.setCustomSpacing(Theme.Spacing.m, after: runningRow)
        body.translatesAutoresizingMaskIntoConstraints = false
        body.isUserInteractionEnabled = false

        addSubview(body)

        NSLayoutConstraint.activate([
            body.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.l),
            body.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            body.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
            body.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.l),
        ])

        spinner.working(true)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = Localized.text("Demo turn: the agent found why a test kept failing and fixed it.")
        accessibilityHint = String(localized: "Opens the demo.")
        addAction(UIAction { _ in Theme.Haptics.tap() }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: WelcomeTurnView, _) in view.paintChrome()
        }
        paintChrome()
        prepareReveal()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            applyHighlight()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        paintChrome()
        guard window != nil, !hasRevealed else { return }
        hasRevealed = true
        reveal()
    }

    private func configureMark() {
        mark.backgroundColor = Theme.Color.accent
        mark.layer.cornerRadius = 4
        mark.isAccessibilityElement = false
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 8),
            mark.heightAnchor.constraint(equalToConstant: 8),
        ])
    }

    private func configureHeaderLabels() {
        studioLabel.text = "studio"
        studioLabel.font = Theme.Ramp.font(.panelLabel)
        studioLabel.textColor = Theme.Color.label
        dotLabel.text = "·"
        dotLabel.font = Theme.Ramp.font(.panelLabel)
        dotLabel.textColor = Theme.Color.tertiaryLabel
        demoLabel.text = String(localized: "Demo")
        demoLabel.font = Theme.Ramp.font(.panelLabel)
        demoLabel.textColor = Theme.Color.secondaryLabel
        for label in [studioLabel, dotLabel, demoLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 1
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        }
    }

    private func configurePrompt() {
        promptLabel.text = Localized.text("The reconnect test fails one run in five. Find out why and fix it.")
        promptLabel.font = Theme.Ramp.font(.cardBody)
        promptLabel.adjustsFontForContentSizeCategory = true
        promptLabel.textColor = Theme.Color.onAccent
        promptLabel.numberOfLines = 0
        promptLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func configurePromptRow() {
        promptBubble.backgroundColor = Theme.Color.accent
        promptBubble.layer.cornerRadius = Theme.Radius.bubble
        promptBubble.layer.cornerCurve = .continuous
        promptBubble.translatesAutoresizingMaskIntoConstraints = false
        promptLabel.translatesAutoresizingMaskIntoConstraints = false
        promptBubble.addSubview(promptLabel)
        NSLayoutConstraint.activate([
            promptLabel.topAnchor.constraint(equalTo: promptBubble.topAnchor, constant: Theme.Spacing.m),
            promptLabel.bottomAnchor.constraint(
                equalTo: promptBubble.bottomAnchor, constant: -Theme.Spacing.m),
            promptLabel.leadingAnchor.constraint(
                equalTo: promptBubble.leadingAnchor, constant: Theme.Spacing.m),
            promptLabel.trailingAnchor.constraint(
                equalTo: promptBubble.trailingAnchor, constant: -Theme.Spacing.m),
        ])

        let spacer = UIView()
        spacer.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(UILayoutPriority(1), for: .horizontal)
        promptRow.axis = .horizontal
        promptRow.alignment = .top
        promptRow.addArrangedSubview(spacer)
        promptRow.addArrangedSubview(promptBubble)
        promptBubble.widthAnchor.constraint(
            lessThanOrEqualTo: promptRow.widthAnchor, multiplier: 0.86
        ).isActive = true
    }

    private func configureCompletedRow() {
        let check = Self.checkmark()

        let name = Self.label(
            String(localized: "Read"), font: Theme.Ramp.font(.toolName), color: Theme.Color.label)
        name.setContentHuggingPriority(.required, for: .horizontal)
        name.setContentCompressionResistancePriority(.required, for: .horizontal)

        let file = Self.label(
            "ReconnectScheduler.swift", font: Theme.Ramp.font(.toolDetail),
            color: Theme.Color.secondaryLabel)
        file.lineBreakMode = .byTruncatingMiddle
        file.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        [check, name, file].forEach(completedRow.addArrangedSubview)
        completedRow.axis = .horizontal
        completedRow.alignment = .center
        completedRow.spacing = Theme.Spacing.s
    }

    private func configureSentence() {
        sentenceLabel.text =
            Localized.text("Found it: a retry can wait 560 ms, and the test gives up at 500.")
        sentenceLabel.font = Theme.Ramp.font(.cardBody)
        sentenceLabel.adjustsFontForContentSizeCategory = true
        sentenceLabel.textColor = Theme.Color.label
        sentenceLabel.numberOfLines = 0
        sentenceLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func configureRunningRow() {
        spinner.setContentHuggingPriority(.required, for: .horizontal)
        spinner.setContentCompressionResistancePriority(.required, for: .horizontal)

        let command = Self.label(
            "swift test --filter ReconnectTests", font: Theme.Ramp.font(.toolDetail),
            color: Theme.Color.label)
        command.lineBreakMode = .byTruncatingMiddle
        command.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        stateLabel.setContentHuggingPriority(.required, for: .horizontal)
        stateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        passed.alpha = 0
        let slot = UIView()
        slot.setContentHuggingPriority(.required, for: .horizontal)
        for mark in [spinner, passed] {
            mark.translatesAutoresizingMaskIntoConstraints = false
            slot.addSubview(mark)
            NSLayoutConstraint.activate([
                mark.centerXAnchor.constraint(equalTo: slot.centerXAnchor),
                mark.centerYAnchor.constraint(equalTo: slot.centerYAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            slot.widthAnchor.constraint(equalTo: passed.widthAnchor),
            slot.heightAnchor.constraint(equalTo: passed.heightAnchor),
        ])

        [slot, command, stateLabel].forEach(runningRow.addArrangedSubview)
        runningRow.axis = .horizontal
        runningRow.alignment = .center
        runningRow.spacing = Theme.Spacing.xs
    }

    private func configureResult() {
        resultLabel.text = Localized.text("Fixed. It passed 200 times in a row.")
        resultLabel.font = Theme.Ramp.font(.cardBody)
        resultLabel.adjustsFontForContentSizeCategory = true
        resultLabel.textColor = Theme.Color.label
        resultLabel.numberOfLines = 0
        resultLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        resultLabel.alpha = 0
    }

    private static func checkmark() -> UIImageView {
        let check = UIImageView(
            image: UIImage(
                systemName: "checkmark",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
        check.tintColor = Theme.Color.success
        check.contentMode = .center
        check.setContentHuggingPriority(.required, for: .horizontal)
        check.setContentCompressionResistancePriority(.required, for: .horizontal)
        return check
    }

    private func makeHeader() -> UIStackView {
        let spacer = UIView()
        spacer.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
        spacer.setContentCompressionResistancePriority(UILayoutPriority(1), for: .horizontal)
        let header = UIStackView(arrangedSubviews: [
            mark, studioLabel, dotLabel, demoLabel, spacer, pill,
        ])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = Theme.Spacing.xs
        header.setCustomSpacing(Theme.Spacing.s, after: mark)
        return header
    }

    private static func label(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 1
        return label
    }

    private func prepareReveal() {
        revealTargets.forEach { $0.alpha = 0 }
    }

    private func reveal() {
        let targets = revealTargets
        guard !UIAccessibility.isReduceMotionEnabled else {
            targets.forEach { $0.alpha = 1 }
            finish()
            return
        }
        for (index, target) in targets.enumerated() {
            let settle: ((Bool) -> Void)? =
                index == targets.count - 1
                ? { _ in targets.forEach { $0.alpha = 1 } }
                : nil
            UIView.animate(
                withDuration: 0.18,
                delay: Double(index) * 0.34,
                options: [.curveEaseOut, .beginFromCurrentState],
                animations: { target.alpha = 1 },
                completion: settle
            )
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Double(targets.count) * 0.34 + Self.work))
            self?.finish()
        }
    }

    /// How long the test run is watched before it passes: long enough to read the turn above it.
    private static let work: TimeInterval = 2.4

    /// The end of the turn: the tests pass and the agent says so, which is the moment the app is for.
    private func finish() {
        stateLabel.text = Localized.text("passed")
        stateLabel.textColor = Theme.Color.success
        pill.settle()
        spinner.working(false)
        let show = {
            self.passed.alpha = 1
            self.resultLabel.alpha = 1
        }
        guard !UIAccessibility.isReduceMotionEnabled, window != nil else { return show() }
        passed.addSymbolEffect(.bounce)
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .allowUserInteraction], animations: show)
    }

    private func applyHighlight() {
        let target: CGFloat = isHighlighted ? 0.92 : 1
        guard !UIAccessibility.isReduceMotionEnabled else {
            alpha = target
            return
        }
        UIView.animate(
            withDuration: isHighlighted ? 0.12 : 0.2,
            delay: 0,
            options: [.curveEaseOut, .allowUserInteraction]
        ) {
            self.alpha = target
        }
    }

    private func paintChrome() {
        layer.borderColor =
            Theme.Color.separator.withAlphaComponent(0.45)
            .resolvedColor(with: traitCollection).cgColor
    }
}

/// The one word that says the turn is still going, in the capsule a live conversation wears.
private final class RunningPillView: UIView {
    private let label = UILabel()

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.success.withAlphaComponent(0.12)
        label.text = String(localized: "Running")
        label.font = Theme.Ramp.font(.pill)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = Theme.Color.success
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.s),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.s),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        isAccessibilityElement = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The turn is over, and the capsule says so in the same place.
    func settle() {
        label.text = Localized.text("Done")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }
}
