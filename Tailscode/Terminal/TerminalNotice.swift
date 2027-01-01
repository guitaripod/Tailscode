import TailscodeCore
import UIKit

/// What keeps the shell from being a live one, on a pane of glass over the foot of the terminal: a
/// spinner and a line while that is waited out, and a button where a press would start it again. It
/// lies over the grid and never beside it, so a shell that opens is not told a second size.
@MainActor
final class TerminalNotice: UIView {
    /// The person asks for a shell again.
    var onStart: (() -> Void)?

    private let glass = Theme.Glass.view(interactive: true)
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let words = UILabel()
    private let start = UIButton(configuration: Theme.Glass.buttonConfiguration(prominent: true))
    private var shown: TerminalReading.Phase?
    private var arrival: Task<Void, Never>?

    /// How long a wait goes on before it is worth a word: most shells are open before it.
    private static let patience = Duration.milliseconds(450)

    init() {
        super.init(frame: .zero)
        alpha = 0
        isHidden = true
        words.font = Theme.Ramp.font(.panelFootnote)
        words.adjustsFontForContentSizeCategory = true
        words.textColor = Theme.Color.label
        words.numberOfLines = 0
        spinner.hidesWhenStopped = true
        start.configuration?.buttonSize = .small
        start.configuration?.cornerStyle = .capsule
        start.addAction(UIAction { [weak self] _ in self?.press() }, for: .touchUpInside)
        start.setContentCompressionResistancePriority(.required, for: .horizontal)
        start.setContentHuggingPriority(.required, for: .horizontal)
        glass.layer.cornerRadius = 22
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        let row = UIStackView(arrangedSubviews: [spinner, words, start])
        row.alignment = .center
        row.spacing = Theme.Spacing.m
        for view in [glass, row] { view.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(glass)
        glass.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: Theme.Spacing.l),
            row.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -Theme.Spacing.m),
            row.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: Theme.Spacing.s),
            row.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -Theme.Spacing.s),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ reading: TerminalReading) {
        guard reading.phase != shown else { return }
        shown = reading.phase
        arrival?.cancel()
        guard reading.phase != .live else { return appear(false) }
        let waits = reading.phase == .opening || reading.phase == .reconnecting
        arrival = Task { [weak self] in
            if waits { try? await Task.sleep(for: Self.patience) }
            guard !Task.isCancelled else { return }
            self?.say(reading, waits: waits)
        }
    }

    private func say(_ reading: TerminalReading, waits: Bool) {
        words.text = reading.caption
        if waits { spinner.startAnimating() } else { spinner.stopAnimating() }
        let title = Self.startTitle(for: reading.phase)
        start.isHidden = title == nil
        start.configuration?.title = title
        appear(true)
        UIAccessibility.post(notification: .announcement, argument: reading.caption)
    }

    private static func startTitle(for phase: TerminalReading.Phase) -> String? {
        switch phase {
        case .ended: return String(localized: "Start over")
        case .failed: return String(localized: "Try Again")
        case .opening, .reconnecting, .live, .unavailable: return nil
        }
    }

    private func press() {
        Theme.Haptics.tap()
        onStart?()
    }

    private func appear(_ isThere: Bool) {
        if isThere { isHidden = false }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.alpha = isThere ? 1 : 0
        } completion: { _ in
            self.isHidden = self.alpha == 0
        }
    }
}
