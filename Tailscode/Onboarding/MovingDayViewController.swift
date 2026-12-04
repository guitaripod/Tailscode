import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// The screen a person with a server of opencode's or Oh My Pi's own meets on the first launch
/// after the app moved to one server on each machine. It says what changed, shows every machine
/// with where its move has got to, and has one press for everything the app can carry out
/// itself. It stays until it is answered, and draws `MovingDay` and nothing of its own.
@MainActor
final class MovingDayViewController: UIViewController {
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let hero = MovingDayHero()
    private let rows = UIStackView()
    private let footnote = UILabel()
    private let footer = OnboardingFooterBar()
    private var shown: MovingDay?

    init() {
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = true
        modalPresentationStyle = .pageSheet
        if let sheet = sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = false
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Presents the screen over whatever the app stands on, when it is owed and not already up.
    /// Asked at launch and again whenever the app comes forward, so a launch that had something
    /// else to show first still gets to it.
    static func presentIfDue(from root: UIViewController?) {
        guard let root, MovingDayDesk.shared.isDue(servers: ConnectionController.shared.moveServers) else {
            return
        }
        var top = root
        while let next = top.presentedViewController, !next.isBeingDismissed {
            if next is MovingDayViewController { return }
            top = next
        }
        guard !(top is MovingDayViewController), top.viewIfLoaded?.window != nil else { return }
        MidgarLog.info("moving day shown", category: .lifecycle)
        top.present(MovingDayViewController(), animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        NotificationCenter.default.addObserver(
            self, selector: #selector(boardChanged), name: MachineDesk.didChange, object: nil)
        render()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("moving_day")
        render()
    }

    @objc private func boardChanged() {
        render()
    }

    private func build() {
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        view.addSubview(footer)

        content.axis = .vertical
        content.spacing = Theme.Spacing.xl
        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)

        rows.axis = .vertical
        rows.spacing = Theme.Spacing.s

        footnote.font = Theme.Ramp.font(.panelFootnote)
        footnote.adjustsFontForContentSizeCategory = true
        footnote.textColor = Theme.Color.secondaryLabel
        footnote.numberOfLines = 0
        footnote.textAlignment = .center

        content.addArrangedSubview(hero)
        content.addArrangedSubview(rows)
        content.addArrangedSubview(footnote)

        let frame = scroll.frameLayoutGuide
        let page = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            content.topAnchor.constraint(equalTo: page.topAnchor, constant: Theme.Spacing.xxl),
            content.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Theme.Spacing.xl),
            content.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            content.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            content.widthAnchor.constraint(lessThanOrEqualTo: frame.widthAnchor, constant: -2 * Theme.Spacing.l),
            content.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -2 * Theme.Spacing.l)
                .withPriority(UILayoutPriority(999)),
        ])
        footer.primary.addAction(UIAction { [weak self] _ in self?.pressPrimary() }, for: .touchUpInside)
    }

    private func render() {
        let day = MovingDayDesk.shared.day(servers: ConnectionController.shared.moveServers)
        guard day != shown else { return }
        let before = shown
        shown = day
        hero.show(day)
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for row in day.rows {
            let card = MovingDayRowCard(row: row)
            card.onAct = { [weak self] action in self?.act(action, on: row) }
            rows.addArrangedSubview(card)
        }
        footnote.text = day.footnote
        footnote.isHidden = day.footnote == nil
        footer.setPrimaryHidden(day.primary == nil && day.working == nil)
        footer.primary.setTitle(day.primary?.title ?? day.working ?? "")
        footer.primary.setLoading(day.working != nil)
        footer.setSecondary(title: day.secondary?.title) { [weak self] in
            guard let self, let secondary = self.shown?.secondary else { return }
            self.answer(secondary.answer)
        }
        if day.isDone, before?.isDone == false { Theme.Haptics.success() }
    }

    private func pressPrimary() {
        guard let primary = shown?.primary else { return }
        Theme.Haptics.tap()
        answer(primary.answer)
    }

    private func answer(_ answer: MovingDay.Answer) {
        MidgarLog.info("moving day answered: \(answer)", category: .lifecycle)
        if MovingDayDesk.shared.press(answer) { dismiss(animated: true) }
    }

    private func act(_ action: MovingDay.RowAction, on row: MovingDay.Row) {
        guard action.act == .take else { return }
        Theme.Haptics.tap()
        MovingDayDesk.shared.take(row)
    }
}

/// What changed and why it is better: the mark of the move, the title, one sentence, the three
/// agents the one server runs, and the three things it brings.
@MainActor
private final class MovingDayHero: UIView {
    private let mark = UIImageView()
    private let title = UILabel()
    private let lead = UILabel()
    private let points = UIStackView()
    private var shownPoints: [MovingDay.Point] = []

    init() {
        super.init(frame: .zero)
        mark.contentMode = .center
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        mark.tintColor = Theme.Color.accent

        title.font = Theme.Font.display(.title1)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = Theme.Color.label
        title.numberOfLines = 0
        title.textAlignment = .center
        title.accessibilityTraits = .header

        lead.font = Theme.Ramp.font(.answer)
        lead.adjustsFontForContentSizeCategory = true
        lead.textColor = Theme.Color.secondaryLabel
        lead.numberOfLines = 0
        lead.textAlignment = .center

        points.axis = .vertical
        points.spacing = Theme.Spacing.m

        let marks = AgentMarksRow(marks: FirstRunPlan.agentMarks, centered: true)
        let stack = UIStackView(arrangedSubviews: [mark, title, lead, marks, points])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        stack.setCustomSpacing(Theme.Spacing.l, after: lead)
        stack.setCustomSpacing(Theme.Spacing.l, after: marks)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show(_ day: MovingDay) {
        mark.image = UIImage(systemName: day.isDone ? "checkmark.circle.fill" : "arrow.triangle.merge")
        title.text = day.title
        lead.text = day.lead
        guard day.points != shownPoints else { return }
        shownPoints = day.points
        points.arrangedSubviews.forEach { $0.removeFromSuperview() }
        day.points.map(Self.line).forEach(points.addArrangedSubview)
    }

    private static func line(_ point: MovingDay.Point) -> UIView {
        let glyph = UIImageView(
            image: UIImage(
                systemName: point.symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)))
        glyph.tintColor = Theme.Color.accent
        glyph.contentMode = .center
        glyph.translatesAutoresizingMaskIntoConstraints = false
        glyph.widthAnchor.constraint(equalToConstant: 32).isActive = true

        let title = UILabel()
        title.font = Theme.Ramp.font(.cardTitle)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = Theme.Color.label
        title.numberOfLines = 0
        title.text = point.title

        let detail = UILabel()
        detail.font = Theme.Ramp.font(.cardBody)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = Theme.Color.secondaryLabel
        detail.numberOfLines = 0
        detail.text = point.detail

        let words = UIStackView(arrangedSubviews: [title, detail])
        words.axis = .vertical
        words.spacing = 2
        let line = UIStackView(arrangedSubviews: [glyph, words])
        line.spacing = Theme.Spacing.m
        line.alignment = .top
        line.isAccessibilityElement = true
        line.accessibilityLabel = "\(point.title). \(point.detail)"
        return line
    }
}

/// One machine's server on its way to the one server: where it stands, what it says, the line
/// to run where the person runs one, and the row's own answers.
@MainActor
private final class MovingDayRowCard: UIView {
    var onAct: ((MovingDay.RowAction) -> Void)?

    init(row: MovingDay.Row) {
        super.init(frame: .zero)
        backgroundColor = Theme.Color.groupedSurface
        layer.cornerRadius = Theme.Radius.card
        layer.cornerCurve = .continuous

        let title = UILabel()
        title.font = Theme.Ramp.font(.cardTitle)
        title.adjustsFontForContentSizeCategory = true
        title.textColor = Theme.Color.label
        title.numberOfLines = 0
        title.text = row.title

        let line = UILabel()
        line.font = Theme.Ramp.font(.cardBody)
        line.adjustsFontForContentSizeCategory = true
        line.textColor = Theme.Color.secondaryLabel
        line.numberOfLines = 0
        line.text = row.line

        let words = UIStackView(arrangedSubviews: [title, line])
        words.axis = .vertical
        words.spacing = 2
        let head = UIStackView(arrangedSubviews: [Self.mark(for: row), words])
        head.spacing = Theme.Spacing.m
        head.alignment = .top
        head.isAccessibilityElement = true
        head.accessibilityLabel = "\(row.title). \(row.line)"

        let stack = UIStackView(arrangedSubviews: [head])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.m
        if let command = row.command {
            stack.addArrangedSubview(CommandBlockView(command: command, offersShare: false))
        }
        let presses = row.actions.filter { $0.act == .take }
        if !presses.isEmpty {
            let buttons = UIStackView(arrangedSubviews: presses.map(button))
            buttons.spacing = Theme.Spacing.s
            buttons.distribution = .fillEqually
            stack.addArrangedSubview(buttons)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.l),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func button(_ action: MovingDay.RowAction) -> UIButton {
        let button = SecondaryButton(title: action.title)
        button.addAction(UIAction { [weak self] _ in self?.onAct?(action) }, for: .touchUpInside)
        return button
    }

    private static func mark(for row: MovingDay.Row) -> UIView {
        let side: CGFloat = 28
        let mark: UIView
        if row.isBusy {
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.color = Theme.Color.secondaryLabel
            spinner.startAnimating()
            mark = spinner
        } else {
            let glyph = UIImageView(
                image: UIImage(
                    systemName: row.symbol,
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)))
            glyph.tintColor = tint(for: row.state)
            glyph.contentMode = .center
            mark = glyph
        }
        mark.translatesAutoresizingMaskIntoConstraints = false
        mark.widthAnchor.constraint(equalToConstant: side).isActive = true
        mark.heightAnchor.constraint(greaterThanOrEqualToConstant: side).isActive = true
        mark.setContentHuggingPriority(.required, for: .horizontal)
        return mark
    }

    private static func tint(for state: MovingDay.State) -> UIColor {
        switch state {
        case .moved: return Theme.Color.success
        case .ready, .manual: return Theme.Color.accent
        case .failed: return Theme.Color.warning
        case .looking, .running, .waiting: return Theme.Color.secondaryLabel
        }
    }
}
