import CodingAgentKit
import TailscodeCore
import UIKit

/// One peer run as the lead's transcript draws it (docs/model-swarm.md §7.2): the maker's creature, the
/// name, the machine, the role, the clock and the spend over one line that says where it is. A
/// question to another of the person's chats is the same card with both chats' faces joined by a
/// thread, and the question over its line (docs/chat-links.md §4.3). A run that is over is one flat
/// line, its face, its name and what came of it, and opens to the card.
struct PeerCardRow: Hashable {
    let run: PeerRun
    /// The lead's model word, for "Applied by Opus".
    let lead: String
    /// The lead's model by its id, for the face a question's card opens with.
    var leadModel = ""
    /// The run is on another machine than this chat, which a question's card then names.
    var isAway = true
    let expanded: Bool
    let isLoading: Bool
    let steps: [ActivityStep]
    var todosDone: Int?
    var todosTotal: Int?
    var currentTodo: String?
    var agentID: String { "peer:" + run.run }
    var isLine: Bool { PeerReading.isLine(run, open: expanded) }
}

/// More than three runs one call started, folded behind one row.
struct PeerGroupRow: Hashable {
    let id: String
    let runs: [PeerRun]
    let expanded: Bool
}

/// What a peer card asks of the chat.
struct PeerCardActions {
    var toggle: () -> Void
    var stop: () -> Void
    var answer: (_ ask: PeerAsk, _ allow: Bool) -> Void
    var open: () -> Void
}

/// A small house-hued sphere, the same light as a party ball at the size of a line of text.
final class PeerBallView: UIView {
    private let gradient = CAGradientLayer()
    var hue: UIColor = Theme.Color.accent { didSet { paint() } }
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        gradient.type = .radial
        gradient.startPoint = CGPoint(x: 0.32, y: 0.26)
        gradient.endPoint = CGPoint(x: 1.05, y: 1.0)
        layer.addSublayer(gradient)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: PeerBallView, _) in view.paint() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: 20, height: 20) }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
        gradient.cornerRadius = bounds.width / 2
    }

    private func paint() {
        let base = hue.resolvedColor(with: traitCollection)
        gradient.colors = [
            base.withAlphaComponent(0.55).cgColor, base.cgColor,
            UIColor.black.withAlphaComponent(0.35).cgColor,
        ]
        gradient.locations = [0, 0.55, 1]
    }
}

final class PeerCardCell: UICollectionViewCell, PaneCell {
    static let reuseID = "PeerCardCell"

    let pane = CardPaneView()
    private let container = UIView()
    private let face = ChatFaceView()
    private let pair = ChatPairView()
    private let nameLabel = UILabel()
    private let machineLabel = UILabel()
    /// The name and the machine: side by side for a peer, whose name is a word, and one under the other
    /// for a chat, whose name is a title and wants the width.
    private let titles = UIStackView()
    private let roleTag = PaddedLabel()
    /// What came of a run that is over, beside its name.
    private let outcomeLabel = UILabel()
    private let clockLabel = UILabel()
    private let stopButton = UIButton(type: .system)
    private let body = UIStackView()
    private let stepStack = UIStackView()
    private let toggle = UIButton(type: .system)
    private let renderer = ToolStepRenderer()
    private var actions: PeerCardActions?
    private var asks: [PeerAsk] = []
    private var containerTop: NSLayoutConstraint!
    private var cardLayout: [NSLayoutConstraint] = []
    private var lineLayout: [NSLayoutConstraint] = []
    /// Where the header stops: at the stop button of a run that goes, else at the card's own edge.
    private var headerEnd: NSLayoutConstraint!
    /// A chat's name is a title: on a line it leaves room for what the chat answered.
    private var titleShare: NSLayoutConstraint!

    var gapAbove: CGFloat = 0 {
        didSet { containerTop.constant = gapAbove }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        container.clipsToBounds = true
        container.translatesAutoresizingMaskIntoConstraints = false
        pane.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(pane)

        nameLabel.font = Theme.Ramp.font(.cardTitle)
        nameLabel.textColor = Theme.Color.label
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        machineLabel.font = Theme.Ramp.font(.rowDetail)
        machineLabel.textColor = Theme.Color.secondaryLabel
        machineLabel.adjustsFontForContentSizeCategory = true
        machineLabel.setContentCompressionResistancePriority(.defaultHigh + 1, for: .horizontal)
        roleTag.font = Theme.Ramp.font(.pill)
        roleTag.textColor = Theme.Color.secondaryLabel
        roleTag.layer.borderWidth = 1
        roleTag.layer.borderColor = Theme.Color.separator.cgColor
        roleTag.layer.cornerRadius = 5
        roleTag.layer.cornerCurve = .continuous
        roleTag.setContentCompressionResistancePriority(.required, for: .horizontal)
        outcomeLabel.font = Theme.Ramp.font(.panelDetail)
        outcomeLabel.adjustsFontForContentSizeCategory = true
        outcomeLabel.lineBreakMode = .byTruncatingTail
        outcomeLabel.setContentHuggingPriority(.defaultLow - 1, for: .horizontal)
        outcomeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        clockLabel.font = UIFont.monospacedDigitSystemFont(
            ofSize: Theme.Ramp.font(.rowDetail).pointSize, weight: .regular)
        clockLabel.textColor = Theme.Color.tertiaryLabel
        clockLabel.textAlignment = .right
        clockLabel.setContentHuggingPriority(.required, for: .horizontal)
        clockLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        stopButton.setImage(
            UIImage(
                systemName: "stop.circle.fill",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular)),
            for: .normal)
        stopButton.tintColor = Theme.Color.tertiaryLabel
        stopButton.accessibilityLabel = String(localized: "Stop")
        stopButton.addTarget(self, action: #selector(stopTapped), for: .touchUpInside)
        stopButton.setContentHuggingPriority(.required, for: .horizontal)
        stopButton.translatesAutoresizingMaskIntoConstraints = false

        face.translatesAutoresizingMaskIntoConstraints = false
        titles.addArrangedSubview(nameLabel)
        titles.addArrangedSubview(machineLabel)
        let gap = UIView()
        gap.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
        let header = UIStackView(arrangedSubviews: [face, pair, titles, roleTag, outcomeLabel, gap, clockLabel])
        header.axis = .horizontal
        header.alignment = .center
        header.spacing = Theme.Spacing.s
        header.isUserInteractionEnabled = false
        header.translatesAutoresizingMaskIntoConstraints = false

        body.axis = .vertical
        body.spacing = Theme.Spacing.s
        stepStack.axis = .vertical
        stepStack.spacing = Theme.Spacing.s
        body.translatesAutoresizingMaskIntoConstraints = false

        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.addTarget(self, action: #selector(toggleTapped(_:event:)), for: .touchUpInside)
        toggle.answersPointer(cornerRadius: Theme.Radius.card)

        contentView.addSubview(container)
        [toggle, header, body, stopButton].forEach(container.addSubview)
        containerTop = container.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            pane.topAnchor.constraint(equalTo: container.topAnchor),
            pane.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            pane.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            pane.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            containerTop,
            container.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            container.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            stopButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Theme.Spacing.s),
            stopButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            stopButton.widthAnchor.constraint(equalToConstant: Self.stopSide),
            stopButton.heightAnchor.constraint(equalToConstant: Self.stopSide),
            toggle.topAnchor.constraint(equalTo: container.topAnchor),
            toggle.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            toggle.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            toggle.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        headerEnd = header.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        cardLayout = [
            container.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l + Theme.Spacing.m),
            header.topAnchor.constraint(equalTo: container.topAnchor, constant: Theme.Spacing.m),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Theme.Spacing.m),
            body.topAnchor.constraint(equalTo: header.bottomAnchor, constant: Theme.Spacing.s),
            body.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: Theme.Spacing.m),
            body.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -Theme.Spacing.m),
            body.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -Theme.Spacing.m),
        ]
        lineLayout = [
            container.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l - ChatFaceView.air),
            header.topAnchor.constraint(equalTo: container.topAnchor, constant: Self.lineAir),
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            body.topAnchor.constraint(equalTo: header.bottomAnchor),
            body.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: ChatFaceView.side + Theme.Spacing.s),
            body.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -Self.lineAir),
        ]
        titleShare = titles.widthAnchor.constraint(lessThanOrEqualTo: header.widthAnchor, multiplier: 0.45)
        NSLayoutConstraint.activate(cardLayout + [headerEnd])
    }

    /// The air over and under a line's face, which makes the row tall enough for a thumb.
    private static let lineAir: CGFloat = 5
    private static let stopSide: CGFloat = 32
    private static var stopRoom: CGFloat { stopSide + Theme.Spacing.s * 2 }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ card: PeerCardRow, now: Date, actions: PeerCardActions, onLinkTap: ((URL) -> Void)?) {
        self.actions = actions
        renderer.onLinkTap = onLinkTap
        renderer.onToolTap = nil
        let run = card.run
        asks = run.asks ?? []
        let isLine = card.isLine
        lay(asLine: isLine)
        showHeader(card, now: now)
        body.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if !card.expanded { renderer.clear(stepStack) }
        if isLine {
            if let meta = Self.doneMeta(run, lead: card.lead) { body.addArrangedSubview(meta) }
        } else {
            if let question = run.question, !question.isEmpty { body.addArrangedSubview(Self.quoted(question)) }
            for view in lineViews(run, lead: card.lead, now: now) { body.addArrangedSubview(view) }
            if run.state == .working, let todos = Self.todos(card) { body.addArrangedSubview(todos) }
            if card.expanded { addExpanded(card) }
        }
        body.isHidden = body.arrangedSubviews.isEmpty
        isAccessibilityElement = false
        toggle.accessibilityLabel = run.chat != nil
            ? [PeerReading.asking(run), run.question].compactMap { $0 }.joined(separator: ". ")
            : String(localized: "Peer: \(run.name) on \(run.machine)")
        toggle.accessibilityValue = [PeerReading.clock(run, now: now), PeerReading.line(run, now: now)]
            .compactMap { $0 }.joined(separator: ". ")
    }

    private func lay(asLine isLine: Bool) {
        pane.isHidden = isLine
        guard isLine != lineLayout[0].isActive else { return }
        NSLayoutConstraint.deactivate(isLine ? cardLayout : lineLayout)
        NSLayoutConstraint.activate(isLine ? lineLayout : cardLayout)
    }

    /// Who runs it, where and for how long. A line has what came of the run in the place of its role,
    /// and names the machine only when it is not this chat's own.
    private func showHeader(_ card: PeerCardRow, now: Date) {
        let run = card.run
        let isLine = card.isLine
        let asks = run.chat != nil
        let paired = asks && !isLine
        face.isHidden = paired
        pair.isHidden = !paired
        if paired {
            pair.show(run, lead: card.lead, leadModel: card.leadModel)
        } else {
            face.show(model: run.model, name: run.faceName, working: false)
        }
        face.breathes = !paired && !run.state.isSettled
        roleTag.isHidden = asks || isLine
        roleTag.text = PeerReading.role(run.role).uppercased()
        machineLabel.isHidden = (asks || isLine) && !card.isAway
        machineLabel.text = run.machine
        titles.axis = paired ? .vertical : .horizontal
        titles.alignment = paired ? .leading : .center
        titles.spacing = paired ? 0 : Theme.Spacing.xs
        titleShare.isActive = asks && isLine
        nameLabel.numberOfLines = paired ? 2 : 1
        nameLabel.setContentCompressionResistancePriority(asks ? .defaultLow + 1 : .required, for: .horizontal)
        nameLabel.text = run.name
        outcomeLabel.isHidden = !isLine
        outcomeLabel.text = isLine ? PeerReading.outcome(run, now: now) : nil
        outcomeLabel.textColor = run.state == .failed ? Theme.Color.danger : Theme.Color.secondaryLabel
        clockLabel.text = isLine ? PeerReading.clock(run, now: now) : Self.clock(run, now: now)
        clockLabel.textColor = run.state == .waitsForPerson ? Theme.Color.warning : Theme.Color.tertiaryLabel
        clockLabel.setContentCompressionResistancePriority(isLine ? .required : .defaultHigh, for: .horizontal)
        stopButton.isHidden = run.state.isSettled
        headerEnd.constant = isLine ? 0 : run.state.isSettled ? -Theme.Spacing.m : -Self.stopRoom
        stopButton.accessibilityLabel = PeerReading.stops(run)
    }

    /// The header's time and spend: "1:12 · ~$0.08", "3:40 · free", "waits for you".
    /// The clock and the spend, or only the words while the run waits on the person: the decision
    /// is the news, and the header has no room to spare beside the machine.
    private static func clock(_ run: PeerRun, now: Date) -> String {
        guard run.state != .waitsForPerson else { return PeerReading.clock(run, now: now) }
        return [PeerReading.clock(run, now: now), PeerReading.spend(run)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The card's one line, drawn for the state it is in.
    private func lineViews(_ run: PeerRun, lead: String, now: Date) -> [UIView] {
        switch run.state {
        case .working:
            var views: [UIView] = []
            if let step = run.step { views.append(Self.quiet(step, symbol: "pencil")) }
            return views
        case .waitsForPerson:
            return askViews(run)
        case .done:
            var views: [UIView] = []
            if let headline = PeerReading.headline(run) { views.append(Self.prose(headline)) }
            if let meta = Self.doneMeta(run, lead: lead) { views.append(meta) }
            return views
        case .failed:
            let label = Self.quiet(PeerReading.line(run, now: now) ?? "", symbol: "exclamationmark.triangle")
            Self.tint(label, Theme.Color.danger)
            return [label]
        default:
            return PeerReading.line(run, now: now).map { [Self.quiet($0, symbol: nil)] } ?? []
        }
    }

    /// A peer that keeps a list: a bar in the house tint and "3 of 7 · current".
    private static func todos(_ card: PeerCardRow) -> UIView? {
        guard let total = card.todosTotal, total > 0,
            let words = PeerReading.todos(done: card.todosDone, total: total, current: card.currentTodo)
        else { return nil }
        let bar = UIProgressView(progressViewStyle: .bar)
        bar.progress = Float(card.todosDone ?? 0) / Float(total)
        bar.progressTintColor = Theme.Color.modelIdentity(PeerReading.chip(card.run))
        bar.trackTintColor = Theme.Color.separator
        bar.layer.cornerRadius = 2
        bar.clipsToBounds = true
        bar.heightAnchor.constraint(equalToConstant: 4).isActive = true
        let column = UIStackView(arrangedSubviews: [bar, quiet(words, symbol: nil)])
        column.axis = .vertical
        column.spacing = Theme.Spacing.xs
        return column
    }

    /// The first thing the peer waits on: a command in a code box with Deny and Allow, answered on
    /// the peer's own server, or a question that opens its chat.
    private func askViews(_ run: PeerRun) -> [UIView] {
        guard let ask = run.asks?.first else { return [Self.quiet(PeerReading.line(run, now: Date()) ?? "", symbol: nil)] }
        if ask.question == true {
            let open = Self.pill(String(localized: "Open chat"), filled: true)
            open.addTarget(self, action: #selector(openTapped), for: .touchUpInside)
            return [Self.quiet(PeerReading.line(run, now: Date()) ?? "", symbol: "questionmark.bubble"), open]
        }
        let command = UILabel()
        command.font = Theme.Ramp.font(.code)
        command.textColor = Theme.Color.label
        command.numberOfLines = 3
        command.text = ask.title
        let box = UIView()
        box.backgroundColor = Theme.Color.codeBackground
        box.layer.cornerRadius = Theme.Radius.control
        box.layer.cornerCurve = .continuous
        command.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(command)
        NSLayoutConstraint.activate([
            command.topAnchor.constraint(equalTo: box.topAnchor, constant: Theme.Spacing.s),
            command.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -Theme.Spacing.s),
            command.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: Theme.Spacing.s),
            command.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -Theme.Spacing.s),
        ])
        let deny = Self.pill(String(localized: "Deny"), filled: false)
        deny.addTarget(self, action: #selector(denyTapped), for: .touchUpInside)
        let allow = Self.pill(String(localized: "Allow"), filled: true)
        allow.addTarget(self, action: #selector(allowTapped), for: .touchUpInside)
        let buttons = UIStackView(arrangedSubviews: [deny, allow])
        buttons.axis = .horizontal
        buttons.spacing = Theme.Spacing.s
        buttons.distribution = .fillEqually
        return [box, buttons]
    }

    /// "+212 −18 · 4 files", each checker's word and what applying did, on one line that breaks only between them.
    private static func doneMeta(_ run: PeerRun, lead: String) -> UIView? {
        let line = NSMutableAttributedString()
        let font = Theme.Ramp.font(.panelDetail)
        func add(_ text: String, _ color: UIColor) {
            if line.length > 0 { line.append(NSAttributedString(string: "   ", attributes: [.font: font])) }
            let whole = text.replacingOccurrences(of: " ", with: "\u{00A0}")
            line.append(NSAttributedString(string: whole, attributes: [.font: font, .foregroundColor: color]))
        }
        if let files = run.files, !files.files.isEmpty {
            let piece = NSMutableAttributedString(
                string: "+\(files.added)", attributes: [.font: font, .foregroundColor: Theme.Color.success])
            piece.append(NSAttributedString(
                string: " −\(files.removed)", attributes: [.font: font, .foregroundColor: Theme.Color.danger]))
            let count = PeerReading.patch(run)?.components(separatedBy: " · ").last ?? ""
            piece.append(NSAttributedString(
                string: "  " + count, attributes: [.font: font, .foregroundColor: Theme.Color.secondaryLabel]))
            if line.length > 0 { line.append(NSAttributedString(string: "   ")) }
            line.append(piece)
        }
        for check in run.checks ?? [] {
            let color: UIColor
            switch check.verdict {
            case .pass: color = Theme.Color.success
            case .concerns: color = Theme.Color.warning
            case .fail: color = Theme.Color.danger
            case nil: color = Theme.Color.secondaryLabel
            }
            add(PeerReading.verdict(check), color)
        }
        if let applied = PeerReading.applied(run, lead: lead) {
            let full = run.applied.map { $0.refused == nil && $0.conflicts.isEmpty } ?? false
            add(applied, full ? Theme.Color.success : Theme.Color.secondaryLabel)
        }
        if let ran = PeerReading.ran(run) { add(ran, Theme.Color.secondaryLabel) }
        guard line.length > 0 else { return nil }
        let label = UILabel()
        label.numberOfLines = 0
        label.attributedText = line
        label.adjustsFontForContentSizeCategory = true
        return label
    }

    /// Opened, the card shows the peer's last steps, its answer whole and a way into its chat.
    private func addExpanded(_ card: PeerCardRow) {
        if card.isLoading, card.steps.isEmpty {
            body.addArrangedSubview(Self.quiet(String(localized: "Loading this peer's steps…"), symbol: nil))
        }
        renderer.draw(card.steps.suffix(8), pages: 1, into: stepStack)
        if !card.steps.isEmpty { body.addArrangedSubview(stepStack) }
        if card.run.sessionID != nil {
            let open = Self.pill(String(localized: "Open chat"), filled: false)
            open.addTarget(self, action: #selector(openTapped), for: .touchUpInside)
            body.addArrangedSubview(open)
        }
    }

    /// What was asked, set off by a rule, at most three lines of it.
    private static func quoted(_ question: String) -> UIView {
        let rule = UIView()
        rule.backgroundColor = Theme.Color.separator
        rule.layer.cornerRadius = 1
        rule.widthAnchor.constraint(equalToConstant: 2).isActive = true
        let label = UILabel()
        label.numberOfLines = 3
        label.font = Theme.Ramp.font(.cardBody)
        label.textColor = Theme.Color.secondaryLabel
        label.adjustsFontForContentSizeCategory = true
        label.text = question
        let row = UIStackView(arrangedSubviews: [rule, label])
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        return row
    }

    private static func quiet(_ text: String, symbol: String?) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 2
        label.adjustsFontForContentSizeCategory = true
        let font = Theme.Ramp.font(.rowDetail)
        let line = NSMutableAttributedString()
        if let symbol, let image = UIImage(
            systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(font: font))?
            .withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)
        {
            line.append(NSAttributedString(attachment: NSTextAttachment(image: image)))
            line.append(NSAttributedString(string: " "))
        }
        line.append(NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: Theme.Color.secondaryLabel]))
        label.attributedText = line
        return label
    }

    private static func tint(_ label: UILabel, _ color: UIColor) {
        guard let text = label.attributedText else { return }
        let tinted = NSMutableAttributedString(attributedString: text)
        tinted.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: tinted.length))
        label.attributedText = tinted
    }

    private static func prose(_ text: String) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.font = Theme.Ramp.font(.cardBody)
        label.textColor = Theme.Color.label
        label.adjustsFontForContentSizeCategory = true
        label.text = text
        return label
    }

    private static func pill(_ title: String, filled: Bool) -> UIButton {
        var config = filled ? UIButton.Configuration.borderedProminent() : UIButton.Configuration.bordered()
        config.title = title
        config.cornerStyle = .medium
        config.buttonSize = .medium
        let button = UIButton(configuration: config)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        return button
    }

    @objc private func stopTapped() {
        Theme.Haptics.tap()
        actions?.stop()
    }

    @objc private func allowTapped() {
        guard let ask = asks.first else { return }
        Theme.Haptics.tap()
        actions?.answer(ask, true)
    }

    @objc private func denyTapped() {
        guard let ask = asks.first else { return }
        Theme.Haptics.tap()
        actions?.answer(ask, false)
    }

    @objc private func openTapped() {
        Theme.Haptics.tap()
        actions?.open()
    }

    @objc private func toggleTapped(_ sender: UIButton, event: UIEvent) {
        if let touch = event.allTouches?.first,
            renderer.handleTap(at: touch.location(in: container), in: container)
        {
            Theme.Haptics.tap()
            return
        }
        Theme.Haptics.selection()
        actions?.toggle()
    }
}

/// The row a wide fan-out folds behind: "5 peers · 2 working · 1 waits for you".
final class PeerGroupCell: UICollectionViewCell {
    static let reuseID = "PeerGroupCell"

    private let faces = UIStackView()
    private let label = UILabel()
    private let chevron = UIImageView()
    private let toggle = UIButton(type: .system)
    private var onToggle: (() -> Void)?
    private var containerTop: NSLayoutConstraint!

    var gapAbove: CGFloat = 0 {
        didSet { containerTop.constant = gapAbove + Theme.Spacing.xs }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        faces.axis = .horizontal
        faces.spacing = -8
        label.font = Theme.Ramp.font(.cardTitle)
        label.textColor = Theme.Color.label
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [faces, label, UIView(), chevron])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        toggle.translatesAutoresizingMaskIntoConstraints = false
        toggle.addTarget(self, action: #selector(toggleTapped), for: .touchUpInside)
        toggle.answersPointer(cornerRadius: Theme.Radius.card)
        contentView.addSubview(row)
        contentView.addSubview(toggle)
        containerTop = row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.s)
        NSLayoutConstraint.activate([
            containerTop,
            row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.s),
            row.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l - ChatFaceView.air),
            row.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            toggle.topAnchor.constraint(equalTo: contentView.topAnchor),
            toggle.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            toggle.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            toggle.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func configure(_ group: PeerGroupRow, onToggle: @escaping () -> Void) {
        self.onToggle = onToggle
        faces.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for run in group.runs.prefix(4) {
            let face = ChatFaceView()
            face.show(model: run.model, name: run.faceName, working: false)
            faces.addArrangedSubview(face)
        }
        label.text = PeerReading.group(group.runs)
        chevron.image = UIImage(
            systemName: group.expanded ? "chevron.up" : "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        toggle.accessibilityLabel = label.text
        toggle.accessibilityValue = group.expanded ? String(localized: "Expanded") : String(localized: "Collapsed")
    }

    @objc private func toggleTapped() {
        Theme.Haptics.selection()
        onToggle?()
    }
}
