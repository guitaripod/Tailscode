import MidgarCore
import TailscodeCore
import UIKit

extension Theme {
    /// Car mode's own colours, the same whatever theme the app wears: true black so the screen never lights the cabin, and
    /// one colour per kind of news so a glance tells it before the words.
    enum Car {
        static let ground = UIColor.black
        static let ink = UIColor(white: 0.95, alpha: 1)
        static let dim = UIColor(white: 0.62, alpha: 1)
        static let needsYou = UIColor(red: 1, green: 0.353, blue: 0.306, alpha: 1)
        static let working = UIColor(red: 0.424, green: 0.769, blue: 1, alpha: 1)
        static let done = UIColor(red: 0.788, green: 0.949, blue: 0.416, alpha: 1)
        static let needsYouField = UIColor(red: 0.227, green: 0.075, blue: 0.067, alpha: 1)
        static let workingField = UIColor(red: 0.059, green: 0.122, blue: 0.169, alpha: 1)
        static let doneField = UIColor(red: 0.106, green: 0.137, blue: 0.051, alpha: 1)
        static let askGround = UIColor(red: 0.114, green: 0.035, blue: 0.027, alpha: 1)
        static let quietField = UIColor(white: 0.1, alpha: 1)
        static let denyField = UIColor(red: 0.235, green: 0.141, blue: 0.133, alpha: 1)
        static let denyInk = UIColor(red: 1, green: 0.835, blue: 0.82, alpha: 1)
        static let ring = UIColor(white: 0.2, alpha: 1)
    }

    enum CarType {
        /// The smallest type that carries meaning while the car moves.
        static let least: CGFloat = 34
        static let tile = UIFont.systemFont(ofSize: 44, weight: .bold)
        static let lead = UIFont.systemFont(ofSize: least, weight: .semibold)
        static let ask = UIFont.systemFont(ofSize: 42, weight: .bold)
        static let button = UIFont.systemFont(ofSize: least, weight: .bold)
        static let reading = UIFont.systemFont(ofSize: 30, weight: .regular)
        /// The smallest target anything on the moving screen offers.
        static let target: CGFloat = 88
    }
}

/// The dashboard face of the app: three counts and a press-to-talk while the car moves, the ask in front when an agent
/// waits, the words about to be sent while they can still be called back, and the last answer to read once parked.
/// Everything it shows is also said; nothing on it scrolls while the car moves.
@MainActor
final class CarModeViewController: UIViewController {
    private let controller = CarModeController()
    private let pane = UIView()
    private let stack = UIStackView()
    private let talkButton = CarTalkButton()
    private let closeButton = UIButton(type: .system)
    private let tiles = (0..<3).map { _ in CarTileView() }
    private let boardStack = UIStackView()
    private let askView = CarAskView()
    private let wordsView = CarWordsView()
    private let readingView = CarReadingView()
    private var talkSize: NSLayoutConstraint?
    private var closeOnLeft: NSLayoutConstraint?
    private var closeOnRight: NSLayoutConstraint?
    private var lastFace: CarModeController.Face?

    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Car.ground
        view.accessibilityViewIsModal = true
        build()
        controller.presenter = self
        controller.onFace = { [weak self] face in self?.render(face) }
        askView.onDeny = { [weak self] in self?.controller.denyPressed() }
        askView.onWait = { [weak self] in self?.controller.waitPressed() }
        askView.onAllow = { [weak self] in self?.controller.allowPressed() }
        askView.onOption = { [weak self] number in self?.controller.choose(number) }
        wordsView.onTap = { [weak self] in self?.controller.talkPressed() }
        talkButton.addAction(UIAction { [weak self] _ in self?.controller.talkPressed() }, for: .primaryActionTriggered)
        render(controller.face)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        controller.open()
        #if DEBUG
            turnForDebug()
        #endif
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil else { return }
        controller.close()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        arrange()
    }

    private func build() {
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.spacing = 20
        stack.alignment = .fill
        view.addSubview(stack)

        boardStack.axis = .vertical
        boardStack.spacing = 14
        boardStack.distribution = .fillEqually
        tiles.forEach(boardStack.addArrangedSubview)

        for face in [boardStack, askView, wordsView, readingView] as [UIView] {
            face.translatesAutoresizingMaskIntoConstraints = false
            pane.addSubview(face)
            NSLayoutConstraint.activate([
                face.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
                face.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
                face.topAnchor.constraint(equalTo: pane.topAnchor),
                face.bottomAnchor.constraint(equalTo: pane.bottomAnchor),
            ])
        }
        stack.addArrangedSubview(pane)

        let talkHolder = UIView()
        talkHolder.addSubview(talkButton)
        talkButton.translatesAutoresizingMaskIntoConstraints = false
        let size = talkButton.widthAnchor.constraint(equalToConstant: 200)
        talkSize = size
        NSLayoutConstraint.activate([
            size,
            talkButton.heightAnchor.constraint(equalTo: talkButton.widthAnchor),
            talkButton.centerXAnchor.constraint(equalTo: talkHolder.centerXAnchor),
            talkButton.centerYAnchor.constraint(equalTo: talkHolder.centerYAnchor),
            talkHolder.widthAnchor.constraint(greaterThanOrEqualTo: talkButton.widthAnchor),
            talkHolder.heightAnchor.constraint(greaterThanOrEqualTo: talkButton.heightAnchor),
            snug(talkHolder.widthAnchor.constraint(equalTo: talkButton.widthAnchor)),
            snug(talkHolder.heightAnchor.constraint(equalTo: talkButton.heightAnchor)),
        ])
        stack.addArrangedSubview(talkHolder)

        var close = UIButton.Configuration.plain()
        close.image = UIImage(
            systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 24, weight: .bold))
        close.baseForegroundColor = Theme.Car.dim
        closeButton.configuration = close
        closeButton.accessibilityLabel = String(localized: "Leave car mode")
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.addAction(UIAction { [weak self] _ in self?.leave() }, for: .primaryActionTriggered)
        view.addSubview(closeButton)

        let guide = view.safeAreaLayoutGuide
        closeOnLeft = closeButton.leftAnchor.constraint(equalTo: guide.leftAnchor, constant: -8)
        closeOnRight = closeButton.rightAnchor.constraint(equalTo: guide.rightAnchor, constant: 8)
        NSLayoutConstraint.activate([
            closeButton.topAnchor.constraint(equalTo: view.topAnchor, constant: 4),
            closeButton.widthAnchor.constraint(equalToConstant: Theme.CarType.target),
            closeButton.heightAnchor.constraint(equalToConstant: Theme.CarType.target),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
        ])
    }

    /// Holds the press-to-talk's holder to the button itself along the stack, so the pane takes the rest whatever it shows.
    private func snug(_ constraint: NSLayoutConstraint) -> NSLayoutConstraint {
        constraint.priority = .defaultHigh
        return constraint
    }

    /// Landscape puts the press-to-talk and the way out on the driver's side of the dash, as CarPlay keeps its dock;
    /// upright stacks the talk under the board.
    private func arrange() {
        let bounds = view.safeAreaLayoutGuide.layoutFrame
        guard bounds.width > 0, bounds.height > 0 else { return }
        let wide = bounds.width > bounds.height
        let driverOnRight = Locale.current.carDrivesOnLeft
        stack.axis = wide ? .horizontal : .vertical
        stack.semanticContentAttribute = wide && !driverOnRight ? .forceRightToLeft : .forceLeftToRight
        let diameter = wide
            ? min(bounds.height * 0.72, bounds.width * 0.3)
            : min(bounds.width * 0.62, bounds.height * 0.3)
        talkSize?.constant = max(Theme.CarType.target * 1.6, diameter)
        let closeRight = wide && driverOnRight
        closeOnLeft?.isActive = !closeRight
        closeOnRight?.isActive = closeRight
        stack.layoutMargins = UIEdgeInsets(top: wide ? 0 : Theme.CarType.target - 8, left: 0, bottom: 0, right: 0)
        stack.isLayoutMarginsRelativeArrangement = true
    }

    private func render(_ face: CarModeController.Face) {
        guard face != lastFace else { return }
        lastFace = face
        for (tile, model) in zip(tiles, face.board.tiles) { tile.show(model) }
        boardStack.accessibilityLabel = face.board.spoken
        let showing: UIView
        switch face.talk {
        case .listening(let words):
            wordsView.showListening(words)
            showing = wordsView
        case .sending(let words, let title, let seconds):
            wordsView.showSending(words, title: title, seconds: seconds)
            showing = wordsView
        case .idle:
            if let ask = face.ask {
                askView.show(ask, allowance: face.allowance, armed: face.armed, moving: face.moving)
                showing = askView
            } else if let reading = face.parkedReading {
                readingView.show(
                    reading, title: face.subjectTitle, board: face.board.tiles.map(\.text).joined(separator: " · "))
                showing = readingView
            } else {
                showing = boardStack
            }
        }
        for candidate in [boardStack, askView, wordsView, readingView] as [UIView] {
            candidate.isHidden = candidate !== showing
        }
        talkButton.show(face.talk)
        view.backgroundColor = showing === askView ? Theme.Car.askGround : Theme.Car.ground
        #if DEBUG
            shootForDebug()
        #endif
    }

    private func leave() {
        Theme.Haptics.tap()
        controller.close()
        dismiss(animated: true)
    }
}

#if DEBUG
    extension CarModeViewController {
        private static var shotsCleared = false

        /// `TAILSCODE_CAR_ORIENT=landscape|portrait` (DEBUG) turns the screen whichever way the phone lies on the desk.
        fileprivate func turnForDebug() {
            let mask: UIInterfaceOrientationMask
            switch ProcessInfo.processInfo.environment["TAILSCODE_CAR_ORIENT"] {
            case "landscape": mask = .landscapeRight
            case "portrait": mask = .portrait
            default: return
            }
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
        }

        /// `TAILSCODE_CAR_SHOTS=1` (DEBUG) writes the screen to `Library/Caches/car-shots/NN.png` a moment after each
        /// face it draws, for checking the layout on a phone no screenshot tool can reach.
        fileprivate func shootForDebug() {
            guard ProcessInfo.processInfo.environment["TAILSCODE_CAR_SHOTS"] == "1" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, let window = self.view.window else { return }
                let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("car-shots", isDirectory: true)
                if !Self.shotsCleared {
                    Self.shotsCleared = true
                    try? FileManager.default.removeItem(at: folder)
                }
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let count = (try? FileManager.default.contentsOfDirectory(atPath: folder.path).count) ?? 0
                let name = String(format: "%02d.png", count)
                try? image.pngData()?.write(to: folder.appendingPathComponent(name))
                MidgarLog.info("car shot \(name)", category: .ui)
            }
        }
    }
#endif

extension Locale {
    /// Whether this region drives on the left, which seats the driver on the right of the dash.
    fileprivate var carDrivesOnLeft: Bool {
        let left: Set<String> = [
            "GB", "IE", "JP", "AU", "NZ", "IN", "ZA", "SG", "MY", "TH", "ID", "HK", "MO", "PK", "BD", "LK", "KE", "UG",
            "TZ", "ZM", "ZW", "BW", "NA", "MT", "CY", "JM", "TT", "BS", "BB", "MU", "NP", "BT", "BN", "FJ", "PG",
        ]
        return region.map { left.contains($0.identifier) } ?? false
    }
}

/// One count on the moving screen: a lamp, and words a glance reads.
final class CarTileView: UIView {
    private let lamp = UIView()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        lamp.layer.cornerRadius = 13
        label.font = Theme.CarType.tile
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = Theme.CarType.least / Theme.CarType.tile.pointSize
        label.textColor = Theme.Car.ink
        isAccessibilityElement = true
        for view in [lamp, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            lamp.widthAnchor.constraint(equalToConstant: 26),
            lamp.heightAnchor.constraint(equalToConstant: 26),
            lamp.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            lamp.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: lamp.trailingAnchor, constant: 18),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 64),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ tile: CarFace.Tile) {
        label.text = tile.text
        accessibilityLabel = tile.text
        let lit = tile.count > 0
        switch tile.tone {
        case .needsYou:
            lamp.backgroundColor = lit ? Theme.Car.needsYou : Theme.Car.ring
            backgroundColor = lit ? Theme.Car.needsYouField : Theme.Car.quietField
        case .working:
            lamp.backgroundColor = lit ? Theme.Car.working : Theme.Car.ring
            backgroundColor = lit ? Theme.Car.workingField : Theme.Car.quietField
        case .done:
            lamp.backgroundColor = lit ? Theme.Car.done : Theme.Car.ring
            backgroundColor = lit ? Theme.Car.doneField : Theme.Car.quietField
        }
        label.textColor = lit ? Theme.Car.ink : Theme.Car.dim
    }
}

/// The round press-to-talk, which says what pressing it does now.
final class CarTalkButton: UIControl {
    private let ring = CAShapeLayer()
    private let glyph = UIImageView()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        ring.fillColor = UIColor.clear.cgColor
        ring.lineWidth = 6
        layer.addSublayer(ring)
        glyph.tintColor = Theme.Car.ink
        glyph.contentMode = .scaleAspectFit
        label.font = Theme.CarType.button
        label.textColor = Theme.Car.dim
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        let column = UIStackView(arrangedSubviews: [glyph, label])
        column.axis = .vertical
        column.alignment = .center
        column.spacing = 8
        column.isUserInteractionEnabled = false
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: centerXAnchor),
            column.centerYAnchor.constraint(equalTo: centerYAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.8),
            glyph.heightAnchor.constraint(equalTo: heightAnchor, multiplier: 0.26),
            glyph.widthAnchor.constraint(equalTo: glyph.heightAnchor),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        show(.idle)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        ring.frame = bounds
        ring.path = UIBezierPath(ovalIn: bounds.insetBy(dx: 3, dy: 3)).cgPath
    }

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? Theme.Car.quietField : .clear }
    }

    func show(_ talk: CarModeController.Talk) {
        let symbol: String
        let words: String
        let color: UIColor
        switch talk {
        case .idle:
            symbol = "mic.fill"
            words = String(localized: "Tap to talk")
            color = Theme.Car.ring
        case .listening:
            symbol = "waveform"
            words = String(localized: "Listening")
            color = Theme.Car.working
        case .sending:
            symbol = "xmark"
            words = String(localized: "Cancel")
            color = Theme.Car.needsYou
        }
        glyph.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .semibold))
        label.text = words
        ring.strokeColor = color.cgColor
        accessibilityLabel = words
    }
}

/// What an agent waits on, with only the answers the road allows.
final class CarAskView: UIView {
    private let who = UILabel()
    private let question = UILabel()
    private let buttons = UIStackView()
    private weak var waitButton: UIButton?
    private var waitTitles: (wide: String, narrow: String)?
    var onDeny: (() -> Void)?
    var onWait: (() -> Void)?
    var onAllow: (() -> Void)?
    var onOption: ((Int) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        who.font = Theme.CarType.lead
        who.textColor = Theme.Car.denyInk.withAlphaComponent(0.8)
        who.adjustsFontSizeToFitWidth = true
        who.minimumScaleFactor = 0.8
        question.font = Theme.CarType.ask
        question.textColor = Theme.Car.ink
        question.numberOfLines = 4
        question.adjustsFontSizeToFitWidth = true
        question.minimumScaleFactor = Theme.CarType.least / Theme.CarType.ask.pointSize
        question.lineBreakMode = .byTruncatingTail
        buttons.spacing = 12
        buttons.distribution = .fillEqually
        let column = UIStackView(arrangedSubviews: [who, question, UIView(), buttons])
        column.axis = .vertical
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            buttons.heightAnchor.constraint(greaterThanOrEqualToConstant: Theme.CarType.target),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        titleWait()
    }

    /// A pane too narrow for "Wait till parked" at the least type says "Wait"; the line spoken with the ask says why.
    private func titleWait() {
        guard let waitButton, let waitTitles else { return }
        let title = bounds.width < 460 ? waitTitles.narrow : waitTitles.wide
        guard waitButton.configuration?.title != title else { return }
        waitButton.configuration?.title = title
    }

    func show(_ card: AgentAskCard, allowance: CommandRisk.Allowance?, armed: Bool, moving: Bool) {
        who.text = card.title
        buttons.arrangedSubviews.forEach { $0.removeFromSuperview() }
        waitTitles = nil
        let ask = card.ask
        if ask.isApproval {
            question.text = Self.wanted(ask)
            buttons.addArrangedSubview(button(String(localized: "Deny"), style: .deny) { [weak self] in self?.onDeny?() })
            if allowance == .parked {
                let wait = button(String(localized: "Wait till parked"), style: .primary) { [weak self] in self?.onWait?() }
                waitButton = wait
                waitTitles = (String(localized: "Wait till parked"), String(localized: "Wait"))
                buttons.addArrangedSubview(wait)
                titleWait()
            } else {
                buttons.addArrangedSubview(button(String(localized: "Wait"), style: .quiet) { [weak self] in self?.onWait?() })
                buttons.addArrangedSubview(
                    button(String(localized: "Allow"), style: armed ? .armed : .primary) { [weak self] in self?.onAllow?() })
            }
        } else {
            question.text = ask.lead
            let shown = ask.options.prefix(moving ? 2 : 3)
            for (index, option) in shown.enumerated() {
                buttons.addArrangedSubview(
                    button("\(index + 1)  \(option)", style: .primary) { [weak self] in self?.onOption?(index + 1) })
            }
            buttons.addArrangedSubview(button(String(localized: "Wait"), style: .quiet) { [weak self] in self?.onWait?() })
        }
        accessibilityElements = [who, question] + buttons.arrangedSubviews
    }

    /// The ask in the fewest words: the verb and its object, a command in full.
    private static func wanted(_ ask: AgentAsk) -> String {
        let object = ask.object ?? ""
        switch ask.action {
        case .run: return String(localized: "Run \(object)?")
        case .edit: return String(localized: "Edit \(CarSpeech.file(object))?")
        case .read: return String(localized: "Read \(CarSpeech.file(object))?")
        case .use, .question: return String(localized: "Use \(object)?")
        }
    }

    private enum Style {
        case deny
        case quiet
        case primary
        case armed
    }

    private func button(_ title: String, style: Style, _ action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = Theme.CarType.button
            return attributes
        }
        configuration.titleLineBreakMode = .byTruncatingTail
        configuration.cornerStyle = .large
        switch style {
        case .deny:
            configuration.baseBackgroundColor = Theme.Car.denyField
            configuration.baseForegroundColor = Theme.Car.denyInk
        case .quiet:
            configuration.baseBackgroundColor = Theme.Car.ring
            configuration.baseForegroundColor = Theme.Car.ink
        case .primary:
            configuration.baseBackgroundColor = Theme.Car.ink
            configuration.baseForegroundColor = .black
        case .armed:
            configuration.baseBackgroundColor = Theme.Car.done
            configuration.baseForegroundColor = .black
        }
        let button = UIButton(configuration: configuration)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.8
        button.addAction(
            UIAction { _ in
                Theme.Haptics.tap()
                action()
            }, for: .primaryActionTriggered)
        return button
    }
}

/// The words being heard, or about to be sent, large enough to check at a glance; a tap anywhere calls them back.
final class CarWordsView: UIView {
    private let lead = UILabel()
    private let words = UILabel()
    private let foot = UILabel()
    var onTap: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        lead.font = Theme.CarType.lead
        lead.textColor = Theme.Car.dim
        words.font = Theme.CarType.ask
        words.textColor = Theme.Car.ink
        words.numberOfLines = 3
        words.adjustsFontSizeToFitWidth = true
        words.minimumScaleFactor = Theme.CarType.least / Theme.CarType.ask.pointSize
        foot.font = Theme.CarType.lead
        foot.textColor = Theme.Car.working
        foot.adjustsFontSizeToFitWidth = true
        foot.minimumScaleFactor = 0.7
        let column = UIStackView(arrangedSubviews: [lead, words, foot])
        column.axis = .vertical
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.centerYAnchor.constraint(equalTo: centerYAnchor),
            column.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func tapped() { onTap?() }

    func showListening(_ heard: String) {
        lead.text = String(localized: "Listening")
        words.text = heard.isEmpty ? String(localized: "Say status, read it, or a reply") : "“\(heard)”"
        words.textColor = heard.isEmpty ? Theme.Car.dim : Theme.Car.ink
        foot.text = String(localized: "Tap when you're done")
    }

    func showSending(_ said: String, title: String, seconds: Int) {
        lead.text = String(localized: "To \(CarSpeech.title(title))")
        words.text = "“\(said)”"
        words.textColor = Theme.Car.ink
        foot.text = String(localized: "Sending in \(seconds) · tap to cancel")
    }
}

/// The last answer, set large, for when the car is parked.
final class CarReadingView: UIView {
    private let head = UILabel()
    private let text = UITextView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        head.font = UIFont.systemFont(ofSize: 24, weight: .semibold)
        head.textColor = Theme.Car.done
        head.numberOfLines = 2
        text.font = Theme.CarType.reading
        text.textColor = Theme.Car.ink
        text.backgroundColor = .clear
        text.isEditable = false
        text.textContainerInset = .zero
        text.textContainer.lineFragmentPadding = 0
        text.indicatorStyle = .white
        let column = UIStackView(arrangedSubviews: [head, text])
        column.axis = .vertical
        column.spacing = 12
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ reading: String, title: String?, board: String) {
        head.text = String(localized: "Parked · \(board)")
        let body = NSMutableAttributedString()
        if let title {
            body.append(
                NSAttributedString(
                    string: title + "\n",
                    attributes: [.font: UIFont.systemFont(ofSize: 30, weight: .bold), .foregroundColor: Theme.Car.ink]))
        }
        body.append(
            NSAttributedString(
                string: reading, attributes: [.font: Theme.CarType.reading, .foregroundColor: Theme.Car.ink]))
        text.attributedText = body
    }
}
