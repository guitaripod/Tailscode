import TailscodeCore
import UIKit

/// Ears: the engine on this device, or a transcription server on the person's tailnet. A server is
/// proved with a spoken clip before it is used, so an address that cannot transcribe is never saved
/// and the next take cannot quietly lose its second pass.
@MainActor
final class DictationEarsViewController: UIViewController {
    private enum ProbeIntent: Sendable {
        case test, use
    }

    private enum ProbeOutcome: Sendable {
        case answered(DictationServer, DictationServerAnswer)
        case failed(String)
    }

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var rail: ReadableRail?
    private let addressField = FormField(
        title: DictationEarsWords.address,
        placeholder: String(localized: "http://arch:8080"),
        keyboard: .URL,
        contentType: .URL,
        returnKey: .go)
    private let statusLabel = UILabel()
    private let testButton = SecondaryButton(title: DictationEarsWords.test)
    private let useButton = PrimaryButton(title: DictationEarsWords.use)
    private let deviceButton = UIButton(type: .system)
    private var probeTask: Task<Void, Never>?
    private var testing = false
    private var lookTask: Task<Void, Never>?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = DictationEarsWords.title
        view.backgroundColor = Theme.Color.groupedBackground
        build()
        syncControls()
        look()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        guard isMovingFromParent || isBeingDismissed else { return }
        probeTask?.cancel()
        lookTask?.cancel()
    }

    /// Fills the address in from the person's own machines, so that the one press left is Use.
    /// Whatever they type or press first wins over what the look comes back with.
    private func look() {
        guard DictationPreferences.server == nil else { return }
        let places = YourModelSurvey.places(
            profiles: ConnectionController.shared.profiles, painting: ImageGenDoor.current().endpoint,
            thisDevice: false)
        guard !places.isEmpty else { return }
        show(DictationEarsWords.looking, color: Theme.Color.secondaryLabel)
        lookTask = Task { [weak self] in
            let find = await DictationEarsFinder.find(places)
            guard !Task.isCancelled, let self else { return }
            self.lookTask = nil
            guard let find else {
                return self.show(DictationEarsWords.nothingFound, color: Theme.Color.secondaryLabel)
            }
            self.addressField.setText(find.address)
            self.show(DictationEarsWords.found(find), color: Theme.Color.success)
        }
    }

    private func stopLooking() {
        lookTask?.cancel()
        lookTask = nil
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.keyboardDismissMode = .interactive
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.spacing = Theme.Spacing.l
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardTopAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(
                equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.topAnchor.constraint(
                equalTo: scroll.contentLayoutGuide.topAnchor, constant: Theme.Spacing.l),
            stack.bottomAnchor.constraint(
                equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -Theme.Spacing.xxl),
            stack.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
        ])
        let readable = view.paddedReadableGuide()
        rail = ReadableRail(
            host: view,
            compact: [
                stack.widthAnchor.constraint(
                    equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -2 * Theme.Spacing.l)
            ],
            regular: [
                stack.widthAnchor.constraint(equalTo: readable.widthAnchor)
            ])

        stack.addArrangedSubview(serverCard())
        stack.addArrangedSubview(actionsCard())
    }

    private func serverCard() -> UIView {
        let title = UILabel()
        title.text = DictationEarsWords.serverTitle
        title.font = Theme.Ramp.font(.cardTitle)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.accessibilityTraits = .header

        let detail = UILabel()
        detail.text = DictationEarsWords.addressFooter
        detail.font = Theme.Ramp.font(.panelDetail)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = Theme.Color.secondaryLabel
        detail.numberOfLines = 0

        addressField.setText(DictationPreferences.server?.address ?? "")
        addressField.onSubmit = { [weak self] in self?.runProbe(.test) }
        addressField.textField.addAction(
            UIAction { [weak self] _ in self?.clearStatus() }, for: .editingChanged)

        statusLabel.font = Theme.Ramp.font(.panelFootnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true

        let column = UIStackView(arrangedSubviews: [title, detail, addressField, statusLabel])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.setCustomSpacing(Theme.Spacing.s, after: title)
        return card(column)
    }

    private func actionsCard() -> UIView {
        testButton.addAction(
            UIAction { [weak self] _ in self?.runProbe(.test) }, for: .touchUpInside)
        useButton.addAction(
            UIAction { [weak self] _ in self?.runProbe(.use) }, for: .touchUpInside)
        style(deviceButton, DictationEarsWords.useDevice) { [weak self] in self?.useDevice() }
        deviceButton.isHidden = DictationPreferences.server == nil

        let column = UIStackView(arrangedSubviews: [useButton, testButton, deviceButton])
        column.axis = .vertical
        column.spacing = Theme.Spacing.s
        column.setCustomSpacing(Theme.Spacing.m, after: testButton)
        return card(column)
    }

    private func style(_ button: UIButton, _ title: String, action: @escaping () -> Void) {
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = Theme.Ramp.font(.panelDetail)
        button.titleLabel?.adjustsFontForContentSizeCategory = true
        button.setTitleColor(Theme.Color.accent, for: .normal)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: TouchSlop.hit).isActive = true
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    }

    private func runProbe(_ intent: ProbeIntent) {
        guard !testing else { return }
        stopLooking()
        Theme.Haptics.tap()
        view.endEditing(true)
        testing = true
        syncControls()
        show(DictationEarsWords.testing, color: Theme.Color.secondaryLabel)
        let raw = addressField.text
        probeTask = Task { [weak self] in
            let outcome: ProbeOutcome
            do {
                let (server, answer) = try await DictationServerProbe.run(raw)
                outcome = .answered(server, answer)
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            guard !Task.isCancelled, let self else { return }
            self.probeTask = nil
            self.testing = false
            self.syncControls()
            switch outcome {
            case .answered(let server, let answer):
                switch intent {
                case .test: self.report(server, answer)
                case .use: self.commit(server)
                }
            case .failed(let reason):
                self.report(failure: reason)
            }
        }
    }

    private func useDevice() {
        guard !testing else { return }
        Theme.Haptics.tap()
        DictationPreferences.ears = .device
        pop()
    }

    private func commit(_ server: DictationServer) {
        DictationPreferences.ears = .server(server)
        Theme.Haptics.success()
        pop()
    }

    private func report(_ server: DictationServer, _ answer: DictationServerAnswer) {
        let heard = server.model.isEmpty ? server.label : server.model
        show(
            DictationEarsWords.answered(heard, milliseconds: answer.milliseconds),
            color: Theme.Color.success)
    }

    private func report(failure reason: String) {
        Theme.Haptics.error()
        show(DictationEarsWords.failed(reason), color: Theme.Color.danger)
    }

    private func show(_ text: String, color: UIColor) {
        statusLabel.text = text
        statusLabel.textColor = color
        statusLabel.isHidden = false
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// An answer is about the address it was asked of, so editing that address takes the answer
    /// away rather than leaving it beside a server it never proved.
    private func clearStatus() {
        guard !testing else { return }
        stopLooking()
        statusLabel.text = nil
        statusLabel.isHidden = true
    }

    private func syncControls() {
        addressField.textField.isEnabled = !testing
        testButton.isEnabled = !testing
        useButton.isEnabled = !testing
        deviceButton.isEnabled = !testing
    }

    private func pop() {
        guard let navigationController, navigationController.viewControllers.count > 1 else {
            dismiss(animated: true)
            return
        }
        navigationController.popViewController(animated: true)
    }

    /// The screen's one surface idiom: content floating on glass, as the rest of Settings does.
    private func card(_ content: UIView) -> UIView {
        let glass = Theme.Glass.view()
        glass.layer.cornerRadius = Theme.Radius.card
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        glass.isUserInteractionEnabled = false
        glass.translatesAutoresizingMaskIntoConstraints = false

        content.translatesAutoresizingMaskIntoConstraints = false

        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(glass)
        container.addSubview(content)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: container.topAnchor),
            glass.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            glass.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: Theme.Spacing.l),
            content.bottomAnchor.constraint(
                equalTo: container.bottomAnchor, constant: -Theme.Spacing.l),
            content.leadingAnchor.constraint(
                equalTo: container.leadingAnchor, constant: Theme.Spacing.l),
            content.trailingAnchor.constraint(
                equalTo: container.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        return container
    }
}
