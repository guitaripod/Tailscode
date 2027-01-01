import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// The first screen of the app. It opens on a turn already being worked, because the first seconds
/// should show the product running rather than explain it. Under it stand one sentence about what the
/// app is, the one press that leads to somebody's own agents, and the demo for whoever wants to look
/// first. It names the agents it drives and asks nothing about them.
@MainActor
final class WelcomeViewController: UIViewController {
    var onConnected: (() -> Void)?
    var onTryDemo: (() -> Void)?
    /// It is in front again after something stood over it, where a server may have been added.
    var onReturn: (() -> Void)?

    private let scroll = UIScrollView()
    private let boards = UIStackView()
    private let pitch = UIStackView()
    private let preview = WelcomeTurnView()
    private lazy var picture = makePlainLink(EmptyWelcome.makePicture.title) { [weak self] in self?.openStudio() }
    private lazy var demo = makeDemoButton()
    private var isWide = false
    private var boardsWidth: NSLayoutConstraint!

    private lazy var sideBar = WelcomeSideBar(
        actions: .init(
            demo: { [weak self] in self?.demoTapped() },
            connect: { [weak self] in self?.pushSetup(.command) }))

    #if DEBUG
        private var startedDemo = false
    #endif

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        keepToPageBeforeFold(FoldReading.read(in: view))
        layWideCanvasOut()
        refreshSideBar()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        buildUI()
        offerPicture()
        NotificationCenter.default.addObserver(
            self, selector: #selector(offerPicture), name: CloudDesk.didChange, object: nil)
        VerticalBar.observe(self) { welcome in welcome.refreshSideBar() }
        MidgarLog.info("welcome shown", category: .lifecycle)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        refreshSideBar()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("welcome")
        onReturn?()
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            if environment["TAILSCODE_WELCOME_DEMO"] == "1" {
                guard !startedDemo else { return }
                startedDemo = true
                demoTapped()
                return
            }
            if environment["TAILSCODE_WELCOME_SCROLL"] == "avatars",
                let table = pitch.arrangedSubviews.first(where: { $0 is WelcomeAvatarTable })
            {
                view.layoutIfNeeded()
                let top = table.convert(table.bounds, to: scroll).minY - Theme.Spacing.l
                scroll.contentOffset.y = min(top, scroll.contentSize.height - scroll.bounds.height)
            }
            if environment["TAILSCODE_WELCOME_ANSWER"] == "known" {
                pushSetup(.alreadySetUp)
            } else if environment["TAILSCODE_OPEN_GUIDE"] != nil {
                pushSetup(environment["TAILSCODE_OPEN_CONNECT"] != nil ? .link : .command)
            }
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
        navigationController?.setToolbarHidden(true, animated: animated)
    }

    private func buildUI() {
        preview.onTap = { [weak self] in self?.demoTapped() }

        let headline = UILabel()
        headline.text = Localized.text("Your agents, from anywhere.")
        headline.font = Theme.Font.display(.title1)
        headline.adjustsFontForContentSizeCategory = true
        headline.textColor = Theme.Color.label
        headline.numberOfLines = 0
        Self.letWrap(headline)

        let subtitle = UILabel()
        subtitle.text = Localized.text(
            "They run on your computer. Ask from here, watch them work, and say yes or no when they need you.")
        subtitle.font = Theme.Ramp.font(.panelLabel)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = Theme.Color.secondaryLabel
        subtitle.numberOfLines = 0
        Self.letWrap(subtitle)

        let connect = makeConnectButton()
        let marks = AgentMarksRow(marks: FirstRunPlan.agentMarks)
        let avatars = WelcomeAvatarTable()
        avatars.onChoose = { [weak self] in self?.wear($0) }
        let look = WelcomeLookRow()

        let footnote = UILabel()
        footnote.text = String(
            localized: "App, engine, and bridge are open source under GPL-3.0.")
        footnote.font = Theme.Ramp.font(.panelFootnote)
        footnote.adjustsFontForContentSizeCategory = true
        footnote.textColor = Theme.Color.secondaryLabel
        footnote.textAlignment = .center
        footnote.numberOfLines = 0
        Self.letWrap(footnote)

        pitch.axis = .vertical
        pitch.spacing = Theme.Spacing.l
        [
            headline, subtitle, marks, connect, demo, picture, avatars, look, footnote,
        ].forEach(pitch.addArrangedSubview)
        pitch.setCustomSpacing(Theme.Spacing.s, after: headline)
        pitch.setCustomSpacing(Theme.Spacing.m, after: subtitle)
        pitch.setCustomSpacing(Theme.Spacing.xl, after: marks)
        pitch.setCustomSpacing(Theme.Spacing.s, after: connect)
        pitch.setCustomSpacing(Theme.Spacing.xl, after: picture)
        pitch.setCustomSpacing(Theme.Spacing.xl, after: avatars)
        pitch.setCustomSpacing(Theme.Spacing.m, after: look)
        pitch.translatesAutoresizingMaskIntoConstraints = false

        boards.axis = .vertical
        boards.alignment = .fill
        boards.distribution = .fill
        boards.spacing = Theme.Spacing.xl
        [preview, pitch].forEach(boards.addArrangedSubview)
        boards.translatesAutoresizingMaskIntoConstraints = false

        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(boards)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.addSubview(box)
        view.addSubview(scroll)

        boardsWidth = boards.widthAnchor.constraint(
            equalTo: box.widthAnchor, constant: -2 * Theme.Spacing.l
        )
        boardsWidth.priority = UILayoutPriority(999)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            box.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            box.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            box.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            box.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            box.heightAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.heightAnchor),

            boards.topAnchor.constraint(
                greaterThanOrEqualTo: box.topAnchor, constant: Theme.Spacing.xl),
            boards.bottomAnchor.constraint(
                lessThanOrEqualTo: box.bottomAnchor, constant: -Theme.Spacing.xl),
            boards.centerYAnchor.constraint(equalTo: box.centerYAnchor).withPriority(.defaultLow),
            boards.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            boards.leadingAnchor.constraint(
                greaterThanOrEqualTo: box.leadingAnchor, constant: Theme.Spacing.l),
            boards.trailingAnchor.constraint(
                lessThanOrEqualTo: box.trailingAnchor, constant: -Theme.Spacing.l),
            boards.widthAnchor.constraint(lessThanOrEqualToConstant: 960),
            boardsWidth,
            preview.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
            pitch.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
        ])
    }

    /// A wide canvas puts the turn being worked beside the words rather than stacking them down a
    /// phone's column: two columns, so the fold in book pose falls between them and the page keeps
    /// both whole. Narrow stays one column. The room is read from the safe area, because a book
    /// pose hands the screen a single page to fill.
    private func layWideCanvasOut() {
        let room = view.bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right
        let wide = room >= 700
        guard wide != isWide else { return }
        isWide = wide
        boards.axis = wide ? .horizontal : .vertical
        boards.alignment = wide ? .center : .fill
        boards.distribution = wide ? .fillEqually : .fill
        boards.spacing = wide ? Theme.Spacing.xxl : Theme.Spacing.xl
    }

    /// Hands the two ways in to the bar the system draws now: at the foot of a side bar, under
    /// the thumb, while the page above keeps its own copy for every other arrangement.
    private func refreshSideBar() {
        guard isViewLoaded, let navigationController,
            navigationController.topViewController === self
        else { return }
        sideBar.read(traitCollection)
        let vertical = sideBar.isVertical
        let items = sideBar.toolbarItems()
        let wanted = items.isEmpty ? nil : items
        if toolbarItems != wanted { toolbarItems = wanted }
        let hidden = !vertical
        if navigationController.isToolbarHidden != hidden {
            navigationController.setToolbarHidden(hidden, animated: false)
        }
    }

    private func makeConnectButton() -> UIButton {
        makeWideButton(
            title: Localized.text("Connect my computer"), subtitle: Localized.text("A few minutes, once."),
            prominent: true
        ) { [weak self] in
            Theme.Haptics.tap()
            self?.pushSetup(.command)
        }
    }

    private func makeDemoButton() -> UIButton {
        makeWideButton(
            title: String(localized: "Try the demo"), subtitle: Localized.text("See it work first. No sign-in."),
            prominent: false
        ) { [weak self] in self?.demoTapped() }
    }

    private func makeWideButton(
        title: String, subtitle: String, prominent: Bool, action: @escaping () -> Void
    ) -> UIButton {
        let ink = prominent ? Theme.Color.onAccent : Theme.Color.label
        var config = Theme.Glass.buttonConfiguration(prominent: prominent)
        config.title = title
        config.subtitle = subtitle
        config.titleAlignment = .center
        config.buttonSize = .large
        config.cornerStyle = .large
        config.baseForegroundColor = ink
        config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var outgoing = $0
            outgoing.font = Theme.Ramp.font(.panelFootnote)
            outgoing.foregroundColor = prominent ? ink.withAlphaComponent(0.85) : Theme.Color.secondaryLabel
            return outgoing
        }
        let button = UIButton(configuration: config)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func makePlainLink(_ title: String, action: @escaping () -> Void) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.baseForegroundColor = Theme.Color.accent
        config.contentInsets = NSDirectionalEdgeInsets(top: 14, leading: 12, bottom: 14, trailing: 12)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var outgoing = $0
            outgoing.font = Theme.Ramp.font(.control)
            return outgoing
        }
        let button = UIButton(configuration: config)
        button.addAction(
            UIAction { _ in
                Theme.Haptics.tap()
                action()
            }, for: .touchUpInside)
        return button
    }

    /// A multi-line label defends its longest line at the same priority a column
    /// uses to fit the screen, and that tie is how a headline decides the width
    /// of everything under it. Text that is meant to wrap must say so.
    private static func letWrap(_ label: UILabel) {
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    /// A picture is the one thing to do here without a machine, and only while the cloud paints for this copy.
    @objc private func offerPicture() {
        picture.isHidden = !CloudDesk.shared.isOffered
        pitch.setCustomSpacing(picture.isHidden ? Theme.Spacing.xl : Theme.Spacing.xs, after: demo)
    }

    /// The Studio over this page. It closes back to it, with what was made kept in the Studio.
    func openStudio() {
        StudioNavigationController.open(.image, over: self)
    }

    /// Every model wears `pack`, or the app's own cast. A pack is Pro's, which is asked about here and not before.
    private func wear(_ pack: AvatarPack?) {
        guard MarkLooks.current.pack != pack else { return }
        AvatarDoor.wear(pack?.avatars.first, from: self) {
            Theme.Haptics.selection()
            MarkLookStore.update { $0.pack = pack }
        }
    }

    private func pushSetup(_ entry: ServerSetupViewController.Entry) {
        guard navigationController?.topViewController === self else { return }
        let setup = makeSetup()
        setup.entry = entry
        navigationController?.pushViewController(setup, animated: true)
    }

    /// `tailscode://connect?...`, a link the machine prints, texted or AirDropped to the phone, or
    /// scanned from its code. The setup screen reads it; nothing is saved until the person
    /// presses Connect.
    func openSetup(link text: String) {
        guard let navigationController else { return }
        if let setup {
            if navigationController.topViewController !== setup {
                navigationController.popToViewController(setup, animated: true)
            }
            setup.receive(link: text)
            return
        }
        let setup = makeSetup()
        navigationController.pushViewController(setup, animated: true)
        setup.receive(link: text)
    }

    /// The reminder to connect a computer, pressed: setup as it would open from the button here.
    func openSetup() {
        guard setup == nil else { return }
        navigationController?.pushViewController(makeSetup(), animated: true)
    }

    private var setup: ServerSetupViewController? {
        navigationController?.viewControllers.compactMap { $0 as? ServerSetupViewController }.last
    }

    private func makeSetup() -> ServerSetupViewController {
        let setup = ServerSetupViewController(mode: .firstRun)
        setup.onConnected = onConnected
        setup.onTryDemo = { [weak self] in self?.demoTapped() }
        return setup
    }

    private func demoTapped() {
        Theme.Haptics.success()
        TailscodeFunnel.demoOpened()
        guard let onTryDemo else {
            ConnectionController.shared.enterDemoMode()
            MidgarLog.info("demo mode entered from welcome", category: .lifecycle)
            onConnected?()
            return
        }
        onTryDemo()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    override init(nibName: String?, bundle: Bundle?) { super.init(nibName: nibName, bundle: bundle) }
}

extension NSLayoutConstraint {
    /// Lets a constraint carry its priority inline, so a stack of anchors that
    /// only differ in priority still reads as one list.
    func withPriority(_ priority: UILayoutPriority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
