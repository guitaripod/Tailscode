import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore
import UIKit

/// An iOS app running on a Mac's simulator, streamed picture by picture by a preview host and drawn
/// full screen over the conversation that asked for it. The phone has no tiling, so there is no
/// pane: this is a modal viewer, a skin over ``PreviewSlot`` and ``PreviewRunner``. Every word on it
/// is Core's and every fact comes from the runner's two latest-wins mailboxes, which one display-link
/// tick drains.
///
/// The link exists only while there is something to drain. The runner wakes it when a picture or a
/// state lands, it decodes the newest picture and no more than one per tick, and it comes off the
/// display again the moment both mailboxes are clean, so a viewer showing a still screen owns no
/// clock at all, and one that is not on screen owns neither a clock nor a stream.
///
/// The picture, the checklist and the failure card are content on the opaque canvas. The only glass
/// is the floating control layer: close, the identity strip, and the bar of Light, Dark, Rebuild and
/// Copy.
@MainActor
final class PreviewViewController: UIViewController {
    private enum Face {
        case ask, setup, status, live
    }

    private(set) var slot: PreviewSlot
    let fixedHost: String?

    var onAskAgent: ((String) -> Void)?

    private let secrets: any SecretStore
    private let lifetime = PaneLifetime()
    private let clock = PreviewClock()
    private let ticker = PreviewTicker()
    private var runner: PreviewRunner?
    private var runsRunner = true
    private var probeTask: Task<Void, Never>?
    private var isParked = false
    private var isShutDown = false
    private var announcedLight: PreviewLight?
    private var shownFace: Face = .ask
    private let decodeQueue = DispatchQueue(
        label: "com.guitaripod.tailscode.preview.decode", qos: .userInteractive)
    private var decoding = false
    private var lastPictureAt: CFTimeInterval = 0
    private var pictureGeneration = 0

    private(set) var lastPictureJPEG: Data?
    private(set) var pictureSize: (width: Int, height: Int)?

    private let stage = UIView()
    private let askFace = UIScrollView()
    private let setupFace = UIScrollView()
    private let statusFace = UIView()
    private let liveFace = PreviewLiveView()

    private let hostField = PreviewField()
    private let folderField = PreviewField()
    private let passwordField = PreviewField()
    private let reasonLabel = UILabel()
    private let hostLabel = UILabel()
    private let openButton = UIButton(type: .system)

    private let setupHeading = UILabel()
    private let checklist = PreviewChecklistView()

    private let statusBadge = ActivityBadgeView(pointSize: 28)
    private let statusLabel = UILabel()
    private let retryPassword = PreviewField()
    private let statusBanner = PreviewBannerView()

    private let topGlass = Theme.Glass.view(interactive: true)
    private let topBadge = ActivityBadgeView(pointSize: 14)
    private let topTitle = UILabel()
    private let topSubtitle = UILabel()
    private let closeButton = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)
    private lazy var deviceBadge = BetaBadge(feature: .device) { [weak self] in
        guard let self else { return [] }
        return [self.slot.state.line, self.slot.target?.address ?? "No Mac"]
    }
    private let pillGlass = Theme.Glass.view(interactive: true)
    private let homeButton = UIButton(type: .system)
    private let shotButton = UIButton(type: .system)
    private let lockButton = UIButton(type: .system)
    private let keysButton = UIButton(type: .system)
    private let rotateButton = UIButton(type: .system)
    private let keyField = UITextField()
    private var keysOn = false
    private var typing: Task<Void, Never>?
    private var pendingText = ""
    private var rotateStep = 0
    private var pillSafe: NSLayoutConstraint?
    private var pillKeyboard: NSLayoutConstraint?

    init(
        target: PreviewTarget?, fixedHost: String? = nil, runs: Bool = true,
        secrets: (any SecretStore)? = nil
    ) {
        slot = PreviewSlot(target: target)
        self.fixedHost = fixedHost
        self.secrets = secrets ?? KeychainSecretStore()
        runsRunner = runs
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        clock.owner = self
        ticker.onTick = { [weak self] link in self?.step(link) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        lifetime.cancelAll()
        clock.owner = nil
    }

    var target: PreviewTarget? { slot.target }
    var isAsking: Bool { slot.isAsking }
    var hasLink: Bool { ticker.isRunning }
    var isRunning: Bool { runner != nil && !isParked && !isShutDown }

    override var prefersStatusBarHidden: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        view.accessibilityViewIsModal = true
        buildStage()
        buildAsk()
        buildSetup()
        buildStatus()
        buildLive()
        buildControls()
        NotificationCenter.default.addObserver(
            self, selector: #selector(appResigned), name: UIApplication.willResignActiveNotification,
            object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appBecameActive), name: UIApplication.didBecomeActiveNotification,
            object: nil)
        if let target = slot.target, runsRunner { startRunner(for: target) }
        render()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("preview", feature: true)
        MidgarLog.info("preview: appeared target=\(slot.target?.address ?? "none")", category: .ui)
        unpark()
        if let runner, runner.pictures.isDirty || runner.states.isDirty { arm() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if isBeingDismissed || isMovingFromParent {
            MidgarLog.info("preview: closed", category: .ui)
            shutdown()
        } else {
            park()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        liveFace.contentInsets = UIEdgeInsets(
            top: topGlass.frame.maxY + Theme.Spacing.m, left: Theme.Spacing.m,
            bottom: pillGlass.isHidden
                ? view.safeAreaInsets.bottom + Theme.Spacing.l
                : view.bounds.height - pillGlass.frame.minY + Theme.Spacing.m,
            right: Theme.Spacing.m)
        let top = topGlass.frame.maxY + Theme.Spacing.m
        for scroll in [askFace, setupFace] { clear(scroll, below: top) }
    }

    private func buildStage() {
        stage.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stage)
        NSLayoutConstraint.activate([
            stage.topAnchor.constraint(equalTo: view.topAnchor),
            stage.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stage.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        for face in [askFace, setupFace, statusFace, liveFace] as [UIView] {
            face.translatesAutoresizingMaskIntoConstraints = false
            stage.addSubview(face)
            NSLayoutConstraint.activate([
                face.topAnchor.constraint(equalTo: stage.topAnchor),
                face.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
                face.leadingAnchor.constraint(equalTo: stage.leadingAnchor),
                face.trailingAnchor.constraint(equalTo: stage.trailingAnchor),
            ])
        }
    }

    private func style(_ label: UILabel, role: TypeRole, color: UIColor, centered: Bool = false) {
        label.font = Theme.Ramp.font(role)
        label.textColor = color
        label.textAlignment = centered ? .center : .natural
        label.numberOfLines = 0
        label.adjustsFontForContentSizeCategory = true
    }

    /// Lays a column of content inside a scroll view, under the floating strip and inside the
    /// readable width, scrolling when it is taller than the room it has.
    private func hold(_ column: UIView, in scroll: UIScrollView) {
        column.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(column)
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.keyboardDismissMode = .interactive
        let margin = Theme.Spacing.l
        let width = column.widthAnchor.constraint(lessThanOrEqualToConstant: 460)
        let fill = column.widthAnchor.constraint(
            equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -margin * 2)
        fill.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            width, fill,
            column.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: margin),
            column.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -margin),
        ])
    }

    private func clear(_ scroll: UIScrollView, below top: CGFloat) {
        guard abs(scroll.contentInset.top - top) > 0.5 else { return }
        let atStart = scroll.contentOffset.y <= -scroll.contentInset.top + 0.5
        scroll.contentInset.top = top
        scroll.verticalScrollIndicatorInsets.top = top
        if atStart { scroll.contentOffset.y = -top }
    }

    private func buildAsk() {
        let heading = UILabel()
        heading.text = Localized.text("Preview")
        style(heading, role: .cardTitle, color: Theme.Color.label)

        style(hostLabel, role: .panelLabel, color: Theme.Color.secondaryLabel)
        style(reasonLabel, role: .panelFootnote, color: Theme.Color.secondaryLabel)
        reasonLabel.isHidden = true

        hostField.placeholder = Localized.text("Address of the Mac")
        hostField.keyboardType = .URL
        folderField.placeholder = slot.prompt
        passwordField.placeholder = Localized.text("Password")
        passwordField.isSecureTextEntry = true
        passwordField.isHidden = true
        for field in [hostField, folderField, passwordField] {
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.returnKeyType = .go
            field.addAction(UIAction { [weak self] _ in self?.submit() }, for: .editingDidEndOnExit)
        }
        if let fixedHost {
            hostLabel.text = PreviewAccessStore.access(host: fixedHost)?.label ?? fixedHost
            hostField.isHidden = true
        } else {
            hostLabel.isHidden = true
            let known = PreviewAccessStore.all()
            if known.count == 1, let only = known.first { hostField.text = only.host }
        }

        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.baseBackgroundColor = Theme.Color.accent
        config.baseForegroundColor = Theme.Color.onAccent
        config.title = Localized.text("Open")
        config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 24, bottom: 12, trailing: 24)
        openButton.configuration = config
        openButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        openButton.addAction(UIAction { [weak self] _ in self?.submit() }, for: .touchUpInside)

        let column = UIStackView(arrangedSubviews: [
            heading, hostLabel, hostField, folderField, passwordField, reasonLabel, openButton,
        ])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        hold(column, in: askFace)
    }

    private func buildSetup() {
        style(setupHeading, role: .cardTitle, color: Theme.Color.label)
        checklist.onFix = { [weak self] fix in self?.runner?.runFix(fix) }
        let column = UIStackView(arrangedSubviews: [setupHeading, checklist])
        column.axis = .vertical
        column.spacing = Theme.Spacing.l
        hold(column, in: setupFace)
    }

    private func buildStatus() {
        style(statusLabel, role: .rowTitle, color: Theme.Color.secondaryLabel, centered: true)
        retryPassword.placeholder = Localized.text("Password")
        retryPassword.isSecureTextEntry = true
        retryPassword.returnKeyType = .go
        retryPassword.isHidden = true
        retryPassword.addAction(UIAction { [weak self] _ in self?.retryWithPassword() }, for: .editingDidEndOnExit)
        statusBanner.onAsk = { [weak self] in self?.askAgent() }
        let column = UIStackView(arrangedSubviews: [statusBadge, statusLabel, retryPassword, statusBanner])
        column.axis = .vertical
        column.alignment = .fill
        column.spacing = Theme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        statusFace.addSubview(column)
        let margin = Theme.Spacing.l
        let width = column.widthAnchor.constraint(lessThanOrEqualToConstant: 420)
        let fill = column.widthAnchor.constraint(equalTo: statusFace.widthAnchor, constant: -margin * 2)
        fill.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: statusFace.centerXAnchor),
            column.centerYAnchor.constraint(equalTo: statusFace.centerYAnchor),
            width, fill,
        ])
    }

    private func buildLive() {
        liveFace.banner.onAsk = { [weak self] in self?.askAgent() }
    }

    private func buildControls() {
        closeButton.setImage(
            UIImage(
                systemName: "xmark",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)),
            for: .normal)
        closeButton.tintColor = Theme.Color.onGlass
        closeButton.accessibilityLabel = Localized.text("Close")
        closeButton.addAction(UIAction { [weak self] _ in self?.closeTapped() }, for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        closeButton.heightAnchor.constraint(equalToConstant: 44).isActive = true

        moreButton.setImage(
            UIImage(
                systemName: "ellipsis",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)),
            for: .normal)
        moreButton.tintColor = Theme.Color.onGlass
        moreButton.accessibilityLabel = Localized.text("More")
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.translatesAutoresizingMaskIntoConstraints = false
        moreButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        moreButton.heightAnchor.constraint(equalToConstant: 44).isActive = true

        style(topTitle, role: .rowTitleStrong, color: Theme.Color.onGlass)
        topTitle.numberOfLines = 1
        topTitle.lineBreakMode = .byTruncatingMiddle
        style(topSubtitle, role: .rowDetail, color: Theme.Color.onGlassSecondary)
        topSubtitle.numberOfLines = 1
        topSubtitle.lineBreakMode = .byTruncatingTail
        let words = UIStackView(arrangedSubviews: [topTitle, topSubtitle])
        words.axis = .vertical
        words.spacing = 1
        let identity = UIStackView(arrangedSubviews: [topBadge, words])
        identity.alignment = .center
        identity.spacing = Theme.Spacing.s
        identity.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [closeButton, identity, deviceBadge, moreButton])
        row.alignment = .center
        row.spacing = Theme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        topGlass.translatesAutoresizingMaskIntoConstraints = false
        topGlass.layer.cornerRadius = 24
        topGlass.layer.cornerCurve = .continuous
        topGlass.layer.borderWidth = 0.5
        topGlass.layer.borderColor = UIColor.label.withAlphaComponent(0.08).cgColor
        topGlass.clipsToBounds = true
        topGlass.contentView.addSubview(row)
        topGlass.isAccessibilityElement = true
        view.addSubview(topGlass)

        homeButton.setImage(symbol("house"), for: .normal)
        shotButton.setImage(symbol("camera.viewfinder"), for: .normal)
        lockButton.setImage(symbol("lock"), for: .normal)
        keysButton.setImage(symbol("keyboard"), for: .normal)
        rotateButton.setImage(symbol("rotate.left"), for: .normal)
        let buttons = [
            (homeButton, "Home"), (shotButton, "Screenshot"), (lockButton, "Lock"),
            (keysButton, "Keyboard"), (rotateButton, "Rotate"),
        ]
        for (button, spoken) in buttons {
            button.tintColor = Theme.Color.onGlass
            button.accessibilityLabel = Localized.text(spoken)
            button.translatesAutoresizingMaskIntoConstraints = false
            button.widthAnchor.constraint(equalToConstant: 44).isActive = true
            button.heightAnchor.constraint(equalToConstant: 44).isActive = true
            button.layer.cornerRadius = 22
            button.layer.cornerCurve = .continuous
        }
        homeButton.addAction(UIAction { [weak self] _ in self?.pressHome() }, for: .touchUpInside)
        shotButton.addAction(UIAction { [weak self] _ in self?.sharePicture() }, for: .touchUpInside)
        lockButton.addAction(UIAction { [weak self] _ in self?.pressLock() }, for: .touchUpInside)
        keysButton.addAction(UIAction { [weak self] _ in self?.setKeys(!(self?.keysOn ?? false)) }, for: .touchUpInside)
        rotateButton.addAction(UIAction { [weak self] _ in self?.rotate() }, for: .touchUpInside)

        let pill = UIStackView(arrangedSubviews: [homeButton, shotButton, lockButton, keysButton, rotateButton])
        pill.axis = .horizontal
        pill.alignment = .center
        pill.spacing = 2
        pill.translatesAutoresizingMaskIntoConstraints = false
        pillGlass.translatesAutoresizingMaskIntoConstraints = false
        pillGlass.layer.cornerRadius = 28
        pillGlass.layer.cornerCurve = .continuous
        pillGlass.layer.borderWidth = 0.5
        pillGlass.layer.borderColor = UIColor.label.withAlphaComponent(0.08).cgColor
        pillGlass.clipsToBounds = true
        pillGlass.contentView.addSubview(pill)
        pillGlass.isHidden = true
        view.addSubview(pillGlass)

        keyField.delegate = self
        keyField.alpha = 0.01
        keyField.backgroundColor = .clear
        keyField.textColor = .clear
        keyField.tintColor = .clear
        keyField.borderStyle = .none
        keyField.keyboardType = .asciiCapable
        keyField.autocorrectionType = .no
        keyField.autocapitalizationType = .none
        keyField.spellCheckingType = .no
        keyField.smartQuotesType = .no
        keyField.smartDashesType = .no
        keyField.returnKeyType = .default
        keyField.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyField)

        let guide = view.safeAreaLayoutGuide
        pillSafe = pillGlass.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -Theme.Spacing.s)
        pillKeyboard = pillGlass.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -Theme.Spacing.s)
        pillSafe?.isActive = true

        NSLayoutConstraint.activate([
            topGlass.topAnchor.constraint(equalTo: guide.topAnchor, constant: Theme.Spacing.s),
            topGlass.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: Theme.Spacing.l),
            topGlass.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -Theme.Spacing.l),
            topGlass.heightAnchor.constraint(equalToConstant: 48),
            row.topAnchor.constraint(equalTo: topGlass.contentView.topAnchor, constant: 2),
            row.bottomAnchor.constraint(equalTo: topGlass.contentView.bottomAnchor, constant: -2),
            row.leadingAnchor.constraint(equalTo: topGlass.contentView.leadingAnchor, constant: 2),
            row.trailingAnchor.constraint(equalTo: topGlass.contentView.trailingAnchor, constant: -2),

            pillGlass.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            pillGlass.heightAnchor.constraint(equalToConstant: 56),
            pillGlass.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: Theme.Spacing.s),
            pillGlass.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -Theme.Spacing.s),
            pill.topAnchor.constraint(equalTo: pillGlass.contentView.topAnchor, constant: 6),
            pill.bottomAnchor.constraint(equalTo: pillGlass.contentView.bottomAnchor, constant: -6),
            pill.leadingAnchor.constraint(equalTo: pillGlass.contentView.leadingAnchor, constant: 6),
            pill.trailingAnchor.constraint(equalTo: pillGlass.contentView.trailingAnchor, constant: -6),

            keyField.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyField.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            keyField.widthAnchor.constraint(equalToConstant: 1),
            keyField.heightAnchor.constraint(equalToConstant: 1),
        ])
        liveFace.onGesture = { [weak self] gesture in self?.send(gesture) }
    }

    private func symbol(_ name: String) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
    }

    private func closeTapped() {
        Theme.Haptics.tap()
        dismiss(animated: true)
    }

    private var face: Face {
        if slot.isAsking { return .ask }
        let state = slot.state
        switch state.phase {
        case .settingUp: return .setup
        case .connecting: return .status
        case .starting, .live, .reconnecting: return pictureSize == nil ? .status : .live
        case .failed: return pictureSize != nil && state.session != nil ? .live : .status
        }
    }

    /// One line for the headless drivers: the phase, then what the viewer shows.
    var summary: String {
        let size = pictureSize.map { " \($0.width)x\($0.height)" } ?? ""
        guard !slot.isAsking else { return "asking" }
        let state = slot.state
        switch face {
        case .ask: return "asking"
        case .setup: return "settingUp rows=\(slot.checklist.count)"
        case .status:
            if state.light == .broken { return "broken banner=\(statusBanner.problem)" }
            return "\(phaseWord(state.phase)) [\(state.line)]"
        case .live:
            if state.light == .broken { return "broken\(size) banner=\(liveFace.banner.problem)" }
            return "\(phaseWord(state.phase))\(size)"
        }
    }

    private func phaseWord(_ phase: PreviewPhase) -> String {
        switch phase {
        case .connecting: return "connecting"
        case .settingUp: return "settingUp"
        case .starting: return "starting"
        case .live: return "live"
        case .reconnecting: return "reconnecting"
        case .failed: return "failed"
        }
    }

    private func render() {
        guard isViewLoaded else { return }
        let showing = face
        shownFace = showing
        askFace.isHidden = showing != .ask
        setupFace.isHidden = showing != .setup
        statusFace.isHidden = showing != .status
        liveFace.isHidden = showing != .live
        pillGlass.isHidden = showing != .live
        switch showing {
        case .ask: break
        case .setup: renderSetup()
        case .status: renderStatus()
        case .live: renderLive()
        }
        renderStrip()
        announceIfChanged()
        view.setNeedsLayout()
    }

    private func renderStrip() {
        topTitle.text = deviceName
        topSubtitle.text = deviceSubtitle
        topBadge.activity = slot.light.activity
        topBadge.isHidden = slot.light.activity == nil
        topGlass.accessibilityLabel = [topTitle.text ?? "", topSubtitle.text ?? ""].joined(separator: ", ")
        topGlass.accessibilityValue = slot.light.spoken
        moreButton.menu = makeMenu()
    }

    private var deviceName: String {
        guard let raw = slot.state.session?.device.deviceType, !raw.isEmpty else { return slot.title }
        let tail = raw.split(separator: ".").last.map(String.init) ?? raw
        return tail.replacingOccurrences(of: "-", with: " ")
    }

    private var deviceSubtitle: String {
        guard let session = slot.state.session else { return slot.subtitle }
        let runtime = Self.runtimeName(session.device.runtime)
        return runtime.isEmpty ? slot.state.line : "\(runtime) · \(slot.state.line)"
    }

    private static func runtimeName(_ raw: String) -> String {
        guard raw.hasPrefix("com.apple.CoreSimulator.SimRuntime.") else { return raw }
        let tail = raw.split(separator: ".").last.map(String.init) ?? raw
        let parts = tail.split(separator: "-")
        guard let first = parts.first else { return tail }
        return first + " " + parts.dropFirst().joined(separator: ".")
    }

    private func makeMenu() -> UIMenu {
        let dark = slot.appearance == "dark"
        let appearance = UIMenu(
            title: Localized.text("Appearance"), options: .displayInline,
            children: [
                UIAction(title: Localized.text("Light"), state: dark ? .off : .on) { [weak self] _ in
                    self?.choose(appearance: "light")
                },
                UIAction(title: Localized.text("Dark"), state: dark ? .on : .off) { [weak self] _ in
                    self?.choose(appearance: "dark")
                },
            ])
        let rebuild = UIAction(
            title: Localized.text("Rebuild"), image: UIImage(systemName: "arrow.clockwise")
        ) { [weak self] _ in self?.rebuild() }
        let copy = UIAction(
            title: Localized.text("Copy picture"), image: UIImage(systemName: "doc.on.doc")
        ) { [weak self] _ in self?.copyPicture() }
        let watch = UIAction(
            title: Localized.text("Watch only"), state: PreviewTouchPreference.isOn() ? .off : .on
        ) { _ in
            PreviewTouchPreference.set(!PreviewTouchPreference.isOn())
        }
        return UIMenu(children: [appearance, rebuild, copy, watch])
    }

    private func announceIfChanged() {
        guard slot.light != announcedLight else { return }
        announcedLight = slot.light
        guard let spoken = slot.light.spoken, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: spoken)
    }

    private func renderSetup() {
        setupHeading.text = slot.state.line
        checklist.apply(slot.checklist)
    }

    private func renderStatus() {
        let state = slot.state
        statusLabel.text = state.line
        statusBadge.activity = slot.light.activity
        statusBadge.isHidden = slot.light.activity == nil
        retryPassword.isHidden = !state.needsPassword
        let broken = state.light == .broken
        statusBanner.isHidden = !broken
        if broken { statusBanner.show(headline: headline(of: state), problem: state.firstProblem) }
    }

    private func renderLive() {
        let state = slot.state
        let stale = state.phase == .reconnecting
        let changing = state.phase == .starting
        liveFace.setDimmed(stale || changing, words: stale ? PreviewLight.stale.line : state.line)
        let broken = state.light == .broken
        liveFace.banner.isHidden = !broken
        if broken { liveFace.banner.show(headline: headline(of: state), problem: state.firstProblem) }
        liveFace.setAccessibility(slot.light.spoken ?? slot.title)
        rotateButton.isEnabled = state.phase == .live
        rotateButton.alpha = rotateButton.isEnabled ? 1 : 0.4
        updateKeys()
    }

    private func headline(of state: PreviewState) -> String {
        state.lastBuild.map(PreviewReading.headline(of:)) ?? state.line
    }

    func choose(appearance: String) {
        guard appearance != slot.appearance else { return }
        Theme.Haptics.selection()
        slot.appearance = appearance
        runner?.setAppearance(appearance)
        moreButton.menu = makeMenu()
    }

    func rebuild() {
        Theme.Haptics.tap()
        MidgarLog.info("preview: rebuild asked", category: .ui)
        runner?.rebuild()
    }

    func copyPicture() {
        guard let lastPictureJPEG, let image = UIImage(data: lastPictureJPEG) else { return }
        UIPasteboard.general.image = image
        Theme.Haptics.success()
    }

    private func pressHome() {
        guard slot.state.phase == .live else { return }
        Theme.Haptics.tap()
        runner?.touch(.button("home"))
    }

    private func pressLock() {
        guard slot.state.phase == .live else { return }
        Theme.Haptics.tap()
        runner?.touch(.button("lock"))
    }

    private func rotate() {
        guard slot.state.phase == .live else { return }
        Theme.Haptics.tap()
        rotateStep = (rotateStep + 1) % 4
        let values = ["portrait", "landscapeLeft", "portraitUpsideDown", "landscapeRight"]
        runner?.setOrientation(values[rotateStep])
    }

    private func sharePicture() {
        guard let lastPictureJPEG, let image = UIImage(data: lastPictureJPEG) else { return }
        Theme.Haptics.success()
        let share = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = shotButton
        present(share, animated: true)
    }

    private func send(_ gesture: PreviewTouchGesture) {
        guard PreviewTouchPreference.isOn(), slot.state.phase == .live else { return }
        Theme.Haptics.tap()
        runner?.touch(gesture.request)
    }

    private func setKeys(_ on: Bool) {
        guard on != keysOn else { return }
        keysOn = on
        updateKeys()
        if on {
            guard keyField.becomeFirstResponder() else {
                keysOn = false
                updateKeys()
                return
            }
            pillSafe?.isActive = false
            pillKeyboard?.isActive = true
        } else {
            flushTyping()
            keyField.resignFirstResponder()
            pillKeyboard?.isActive = false
            pillSafe?.isActive = true
        }
        view.setNeedsLayout()
        UIView.animate(withDuration: 0.22) { self.view.layoutIfNeeded() }
    }

    private func updateKeys() {
        keysButton.tintColor = keysOn ? Theme.Color.accent : Theme.Color.onGlass
        keysButton.backgroundColor = keysOn ? Theme.Color.accent.withAlphaComponent(0.16) : .clear
        keysButton.accessibilityValue = keysOn ? Localized.text("On") : Localized.text("Off")
    }

    private func type(_ text: String) {
        let kept = String(
            text.unicodeScalars.filter { $0.isASCII && $0.value >= 0x20 && $0.value != 0x7F }
                .map(Character.init))
        guard !kept.isEmpty else { return }
        pendingText += kept
        typing?.cancel()
        typing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            self?.flushTyping()
        }
    }

    private func flushTyping() {
        guard !pendingText.isEmpty else { return }
        let text = pendingText
        pendingText = ""
        runner?.touch(.text(text))
    }

    func askAgent() {
        let problem = slot.state.firstProblem ?? slot.state.line
        let words = Localized.text(
            "The preview of %@ would not build. The first problem is: %@. Please fix it.",
            slot.target?.appName ?? slot.title, problem)
        MidgarLog.info("preview: asked the agent to fix the build", category: .ui)
        Theme.Haptics.tap()
        let handler = onAskAgent
        dismiss(animated: true) { handler?(words) }
    }

    private func submit() {
        let typedHost = fixedHost ?? (hostField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = (folderField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typedHost.isEmpty else {
            hostField.becomeFirstResponder()
            return
        }
        guard !folder.isEmpty else {
            folderField.becomeFirstResponder()
            return
        }
        let (host, typedPort) = Self.split(typedHost)
        let remembered = PreviewAccessStore.access(host: host)
        let access = PreviewAccess(
            host: host, port: typedPort ?? remembered?.port ?? PreviewAccess(host: host).port,
            name: remembered?.name)
        let typedPassword = passwordField.text ?? ""
        let stored = (try? secrets.value(for: access.secretKey)) ?? nil
        let password = typedPassword.isEmpty ? stored : typedPassword
        show(reason: PreviewReach.checking.line)
        view.endEditing(true)
        probeTask?.cancel()
        probeTask = Task { [weak self] in
            let reach = await PreviewProbe.probe(access, password: password)
            guard !Task.isCancelled else { return }
            self?.probed(reach, access: access, folder: folder, typedPassword: typedPassword)
        }
    }

    nonisolated static func split(_ address: String) -> (host: String, port: Int?) {
        let parts = address.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let port = Int(parts[1]) else {
            return (address.trimmingCharacters(in: CharacterSet(charactersIn: ":")), nil)
        }
        return (parts[0], port)
    }

    private func probed(_ reach: PreviewReach, access: PreviewAccess, folder: String, typedPassword: String) {
        guard !isShutDown, slot.isAsking else { return }
        guard reach.isAnswering else {
            show(reason: reach.line)
            if reach.asksForPassword {
                passwordField.isHidden = false
                passwordField.becomeFirstResponder()
            }
            return
        }
        PreviewAccessStore.remember(access)
        if !typedPassword.isEmpty { try? secrets.setValue(typedPassword, for: access.secretKey) }
        show(reason: nil)
        point(at: PreviewTarget(host: access.host, port: access.port, project: folder))
    }

    private func show(reason: String?) {
        reasonLabel.isHidden = reason == nil
        reasonLabel.text = reason
    }

    private func retryWithPassword() {
        guard let target = slot.target else { return }
        let typed = retryPassword.text ?? ""
        guard !typed.isEmpty else { return }
        try? secrets.setValue(typed, for: target.access.secretKey)
        retryPassword.text = ""
        retryPassword.resignFirstResponder()
        point(at: target)
    }

    func point(at target: PreviewTarget) {
        endRun()
        slot.point(at: target)
        resetPicture()
        startRunner(for: target)
        render()
    }

    private func startRunner(for target: PreviewTarget) {
        guard runsRunner else { return }
        let password = (try? secrets.value(for: target.access.secretKey)) ?? nil
        guard let config = target.access.config(password: password) else {
            var failed = PreviewState()
            failed.phase = .failed(PreviewReach.unreachable(target.access.address).line)
            slot.apply(failed)
            return
        }
        MidgarLog.info("preview: starting \(target.address)", category: .connection)
        let runner = PreviewRunner(target: target, config: config, clock: clock)
        self.runner = runner
        guard !isParked, !isShutDown else { return }
        begin(runner)
    }

    private func begin(_ runner: PreviewRunner) {
        runner.start()
        lifetime.add { runner.stop() }
        arm()
    }

    private func endRun() {
        pictureGeneration += 1
        lifetime.cancelAll()
        ticker.stop()
        runner = nil
    }

    func park() {
        guard !isParked else { return }
        isParked = true
        pictureGeneration += 1
        lifetime.cancelAll()
        ticker.stop()
        probeTask?.cancel()
    }

    func unpark() {
        guard isParked else { return }
        isParked = false
        guard !isShutDown, let runner else { return }
        begin(runner)
    }

    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        pictureGeneration += 1
        probeTask?.cancel()
        probeTask = nil
        lifetime.cancelAll()
        ticker.stop()
        runner = nil
        clock.owner = nil
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func appResigned() { park() }

    @objc private func appBecameActive() {
        guard isViewLoaded, view.window != nil else { return }
        unpark()
    }

    fileprivate func wake() {
        guard runner != nil else { return }
        arm()
    }

    private func arm() {
        guard runner != nil, !isParked, !isShutDown, isViewLoaded, view.window != nil else { return }
        ticker.start()
    }

    /// One frame of the viewer's whole work: the newest state, then the newest picture decoded
    /// off the main actor, then the clock off the display once the stream has gone quiet. A decode
    /// in flight takes no second picture, so the newest frame always wins and nothing queues.
    private func step(_ link: CADisplayLink) {
        guard let runner, !isParked, !isShutDown else {
            ticker.stop()
            return
        }
        if let state = runner.states.take() { apply(state) }
        if runner.pictures.isDirty, !decoding, let newest = runner.pictures.take() {
            decoding = true
            lastPictureAt = link.timestamp
            let generation = pictureGeneration
            decodeQueue.async { [weak self] in
                let decoded = PreviewDecodedPicture(PreviewPictureView.decode(newest.jpeg))
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.decoding = false
                    guard self.pictureGeneration == generation, let image = decoded.image else { return }
                    self.adopt(image, jpeg: newest.jpeg)
                }
            }
        }
        if !runner.states.isDirty, !runner.pictures.isDirty, link.timestamp - lastPictureAt > 0.5 {
            ticker.stop()
        }
    }

    private func apply(_ state: PreviewState) {
        slot.apply(state)
        render()
    }

    /// Takes a picture that is already decoded. A bad frame keeps the last good one, which is the
    /// whole point of a preview that outlives a broken build.
    private func adopt(_ image: CGImage, jpeg: Data) {
        let reshaped = pictureSize.map { $0.width != image.width || $0.height != image.height } ?? true
        liveFace.show(image)
        lastPictureJPEG = jpeg
        pictureSize = (image.width, image.height)
        if reshaped { render() }
    }

    @discardableResult
    private func adopt(_ bytes: Data) -> Bool {
        guard let image = PreviewPictureView.decode(bytes) else { return false }
        adopt(image, jpeg: bytes)
        return true
    }

    private func resetPicture() {
        liveFace.clear()
        lastPictureJPEG = nil
        pictureSize = nil
    }

    #if DEBUG
        func applyForTest(_ state: PreviewState, jpeg bytes: Data? = nil) {
            loadViewIfNeeded()
            if let bytes { adopt(bytes) }
            apply(state)
        }

        var shownPictureAlpha: CGFloat { liveFace.pictureAlpha }
        var shownChipWords: String? { liveFace.chipWords }
        var controlsVisible: Bool { !pillGlass.isHidden }
    #endif
}

/// The wake-up the runner is given: a drain request from any thread becomes one tick of the
/// display link on the main loop, and nothing else. It holds the viewer weakly, so a runner
/// outliving its viewer for a moment wakes nothing.
private final class PreviewClock: TailscodeCore.HostClock, @unchecked Sendable {
    nonisolated(unsafe) weak var owner: PreviewViewController?

    func now() -> TimeInterval { CACurrentMediaTime() }

    func requestDrain() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.owner?.wake() }
        }
    }
}

/// The viewer's one display link, owned here so that the link never holds the viewer: it calls a
/// closure the viewer gave it weakly, and a viewer that has gone leaves a link that stops itself on
/// its first tick. It runs only between `start` and `stop`.
@MainActor
private final class PreviewTicker: NSObject {
    var onTick: ((CADisplayLink) -> Void)?
    private var link: CADisplayLink?

    var isRunning: Bool { link != nil }

    func start() {
        guard link == nil else { return }
        let fresh = CADisplayLink(target: self, selector: #selector(fire(_:)))
        fresh.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        fresh.add(to: .main, forMode: .common)
        link = fresh
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func fire(_ link: CADisplayLink) {
        guard let onTick else {
            stop()
            return
        }
        onTick(link)
    }
}

/// A text field in the viewer's own voice: an opaque raised field on the canvas, with the room a
/// finger needs.
@MainActor
private final class PreviewField: UITextField {
    override init(frame: CGRect) {
        super.init(frame: frame)
        font = Theme.Ramp.font(.composer)
        textColor = Theme.Color.label
        backgroundColor = Theme.Color.codeBackground
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous
        adjustsFontForContentSizeCategory = true
        heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private let inset = UIEdgeInsets(top: 0, left: Theme.Spacing.m, bottom: 0, right: Theme.Spacing.m)

    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
}

extension PreviewViewController: UITextFieldDelegate {
    func textField(
        _ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String
    ) -> Bool {
        if string.isEmpty {
            flushTyping()
            if range.length > 0 { runner?.touch(.key("delete")) }
            return false
        }
        let parts = string.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, part) in parts.enumerated() {
            if index > 0 {
                flushTyping()
                runner?.touch(.key("return"))
            }
            type(String(part))
        }
        return false
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        flushTyping()
        runner?.touch(.key("return"))
        return false
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        if keysOn { setKeys(false) }
    }
}

private final class PreviewDecodedPicture: @unchecked Sendable {
    let image: CGImage?

    init(_ image: CGImage?) {
        self.image = image
    }
}
