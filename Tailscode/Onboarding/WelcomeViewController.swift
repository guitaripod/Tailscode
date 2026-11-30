import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// The first screen of the app. It opens on a turn already being worked, because the first seconds
/// should show the product running rather than explain it; the agent question it used to ask is
/// asked by the setup screen it already leads to, and every press here is a way into working.
@MainActor
final class WelcomeViewController: UIViewController {
    var onConnected: (() -> Void)?
    var onTryDemo: (() -> Void)?

    private let scroll = UIScrollView()
    private let column = UIStackView()
    #if DEBUG
        private var startedDemo = false
    #endif

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        keepToPageBeforeFold(FoldReading.read(in: view))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        buildUI()
        MidgarLog.info("welcome shown", category: .lifecycle)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("welcome")
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            if environment["TAILSCODE_WELCOME_DEMO"] == "1" {
                guard !startedDemo else { return }
                startedDemo = true
                demoTapped()
                return
            }
            if let answer = Self.seededAnswer(environment["TAILSCODE_WELCOME_ANSWER"]) {
                pushSetup(.answered(answer))
            } else if environment["TAILSCODE_WELCOME_ANSWER"] == "known" {
                pushSetup(.alreadySetUp)
            } else if environment["TAILSCODE_OPEN_GUIDE"] != nil {
                pushSetup(environment["TAILSCODE_OPEN_CONNECT"] != nil ? .link : .question)
            }
        #endif
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    private func buildUI() {
        let preview = WelcomeTurnView()
        preview.onTap = { [weak self] in self?.demoTapped() }

        let headline = UILabel()
        headline.text = String(localized: "Your agents stay on your machine.")
        headline.font = Theme.Font.display(.title1)
        headline.adjustsFontForContentSizeCategory = true
        headline.textColor = Theme.Color.label
        headline.numberOfLines = 0
        Self.letWrap(headline)

        let subtitle = UILabel()
        subtitle.text = String(
            localized:
                "Send a prompt from anywhere on your tailnet and watch the turn land — thinking, tool runs, approvals."
        )
        subtitle.font = Theme.Ramp.font(.panelLabel)
        subtitle.adjustsFontForContentSizeCategory = true
        subtitle.textColor = Theme.Color.secondaryLabel
        subtitle.numberOfLines = 0
        Self.letWrap(subtitle)

        let demo = makeDemoButton()
        let existing = makePlainLink(String(localized: "I have a code or a link")) { [weak self] in
            self?.pushSetup(.alreadySetUp)
        }
        let setUp = makePlainLink(String(localized: "Set up a machine")) { [weak self] in
            self?.pushSetup(.question)
        }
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

        column.axis = .vertical
        column.spacing = Theme.Spacing.l
        [preview, headline, subtitle, demo, existing, setUp, look, footnote].forEach(
            column.addArrangedSubview)
        column.setCustomSpacing(Theme.Spacing.xl, after: preview)
        column.setCustomSpacing(Theme.Spacing.s, after: headline)
        column.setCustomSpacing(Theme.Spacing.xl, after: subtitle)
        column.setCustomSpacing(Theme.Spacing.s, after: demo)
        column.setCustomSpacing(0, after: existing)
        column.setCustomSpacing(Theme.Spacing.xl, after: setUp)
        column.setCustomSpacing(Theme.Spacing.m, after: look)
        column.translatesAutoresizingMaskIntoConstraints = false

        let box = UIView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(column)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.addSubview(box)
        view.addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),

            box.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            box.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            box.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            box.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            box.heightAnchor.constraint(greaterThanOrEqualTo: scroll.frameLayoutGuide.heightAnchor),

            column.topAnchor.constraint(
                greaterThanOrEqualTo: box.topAnchor, constant: Theme.Spacing.xl),
            column.bottomAnchor.constraint(lessThanOrEqualTo: box.bottomAnchor, constant: -Theme.Spacing.xl),
            column.centerYAnchor.constraint(equalTo: box.centerYAnchor).withPriority(.defaultLow),
            column.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            column.widthAnchor.constraint(
                lessThanOrEqualTo: box.widthAnchor, constant: -2 * Theme.Spacing.l),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            column.widthAnchor.constraint(
                equalTo: box.widthAnchor, constant: -2 * Theme.Spacing.l)
                .withPriority(UILayoutPriority(999)),
        ])
    }

    private func makeDemoButton() -> UIButton {
        var config = Theme.Glass.buttonConfiguration(prominent: true)
        config.title = String(localized: "Try the demo")
        config.subtitle = String(localized: "Nothing real. No sign-in.")
        config.buttonSize = .large
        config.cornerStyle = .large
        config.baseForegroundColor = Theme.Color.onAccent
        config.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer {
            var outgoing = $0
            outgoing.font = Theme.Ramp.font(.panelFootnote)
            outgoing.foregroundColor = Theme.Color.onAccent.withAlphaComponent(0.85)
            return outgoing
        }
        let button = UIButton(configuration: config)
        button.addAction(UIAction { [weak self] _ in self?.demoTapped() }, for: .touchUpInside)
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

    private func pushSetup(_ entry: ServerSetupViewController.Entry) {
        guard navigationController?.topViewController === self else { return }
        let setup = makeSetup()
        setup.entry = entry
        navigationController?.pushViewController(setup, animated: true)
    }

    #if DEBUG
        private static func seededAnswer(_ name: String?) -> AgentType? {
            switch name {
            case "claude": return .claudeCode
            case "opencode": return .openCode
            case "omp": return .omp
            default: return nil
            }
        }
    #endif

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
