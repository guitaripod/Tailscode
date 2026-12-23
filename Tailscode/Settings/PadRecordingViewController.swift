import TailscodeCore
import UIKit

/// The sheet that waits for the button something is to have, and asks before it takes one from something else.
@MainActor
final class PadRecordingViewController: UIViewController {
    private let wanted: String
    private let map: PadMap
    private let kind: PadKind
    private let done: ([String: PadMapFile.Change]) -> Void
    private var recording: PadRecording?
    private var link: CADisplayLink?
    private var taking: [String: PadMapFile.Change]?

    private let heading = UILabel()
    private let detail = UILabel()
    private let keys = UIStackView()
    private let left = UIProgressView(progressViewStyle: .bar)
    private let take = PrimaryButton(title: PadWords.takeIt)
    private let cancel = SecondaryButton(title: String(localized: "Cancel"))

    init(_ recording: PadRecording, in map: PadMap, on kind: PadKind, done: @escaping ([String: PadMapFile.Change]) -> Void) {
        wanted = PadRegistry.definition(recording.id)?.title ?? recording.id
        self.recording = recording
        self.map = map
        self.kind = kind
        self.done = done
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.detents = [.custom { _ in 300 }]
        sheetPresentationController?.preferredCornerRadius = 28
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        heading.text = PadWords.recording(wanted)
        heading.font = Theme.Font.headline()
        heading.numberOfLines = 0
        heading.textAlignment = .center
        heading.textColor = Theme.Color.label
        heading.accessibilityTraits = .header
        detail.text = PadWords.recordingDetail
        detail.font = Theme.Font.subheadline()
        detail.numberOfLines = 0
        detail.textAlignment = .center
        detail.textColor = Theme.Color.secondaryLabel
        keys.alignment = .center
        keys.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let middle = UIStackView(arrangedSubviews: [keys])
        middle.axis = .vertical
        middle.alignment = .center
        left.progressTintColor = Theme.Color.accent
        left.progress = 1
        take.isHidden = true
        take.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        cancel.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        let buttons = UIStackView(arrangedSubviews: [cancel, take])
        buttons.spacing = Theme.Spacing.m
        buttons.distribution = .fillEqually
        let column = UIStackView(arrangedSubviews: [heading, detail, middle, left, buttons])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.setCustomSpacing(Theme.Spacing.l, after: left)
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Theme.Spacing.xl),
            column.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -Theme.Spacing.xl),
            column.topAnchor.constraint(equalTo: view.topAnchor, constant: Theme.Spacing.xl),
        ])
        say(nil)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let link = CADisplayLink(target: self, selector: #selector(beat))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stop()
    }

    private func stop() {
        link?.invalidate()
        link = nil
        recording = nil
    }

    @objc private func beat() {
        switch recording?.step(in: map) {
        case .waiting(let press, let share):
            if let press { say(press) }
            left.progress = Float(share)
        case .refused(let why):
            detail.text = why
            detail.textColor = Theme.Color.warning
            say(nil)
            PadHub.shared.rumble(.refuse)
            Theme.Haptics.warning()
        case .offered(.free(let press, let changes)):
            say(press)
            taking = changes
            finish()
        case .offered(.taken(let press, let owners, let changes)):
            say(press)
            taking = changes
            ask(owners.map(\.title))
        case .offered(.refused), nil: break
        case .lapsed: dismiss(animated: true)
        }
    }

    /// Others have it: the pad works again, so either answer can be given with it.
    private func ask(_ owners: [String]) {
        stop()
        detail.text = PadWords.has(owners)
        detail.textColor = Theme.Color.label
        left.isHidden = true
        take.isHidden = false
        view.layoutIfNeeded()
        PadDriver.shared.stand(on: take)
        UIAccessibility.post(notification: .layoutChanged, argument: detail)
    }

    private func finish() {
        guard let taking else { return }
        stop()
        PadHub.shared.rumble(.settled)
        Theme.Haptics.success()
        dismiss(animated: true) { [done] in done(taking) }
    }

    private func say(_ press: PadPress?) {
        for view in keys.arrangedSubviews { view.removeFromSuperview() }
        keys.addArrangedSubview(PadKeysView(press.map { [$0] } ?? [], on: kind, none: "…", size: 32))
    }
}
