import TailscodeCore
import UIKit

/// The line at the head of the Colosseum while the raid is on its way to this device: how much of it is here, or that it
/// did not come and what to press then. It is gone once there is a raid to look into.
@MainActor
final class RaidArrivalView: UIView {
    private let title = UILabel()
    private let amount = UILabel()
    private let bar = UIProgressView(progressViewStyle: .bar)
    private let again = UIButton(configuration: .gray())
    private let words = UIStackView()
    /// Where it stands in the world: how far down, how far in and how wide at the most.
    private lazy var place: [NSLayoutConstraint] = superview.map {
        [
            topAnchor.constraint(equalTo: $0.topAnchor), leftAnchor.constraint(equalTo: $0.leftAnchor),
            widthAnchor.constraint(lessThanOrEqualToConstant: 0),
        ]
    } ?? []

    override init(frame: CGRect) {
        super.init(frame: frame)
        overrideUserInterfaceStyle = .dark
        isHidden = true
        alpha = 0
        backgroundColor = UIColor(red: 0.04, green: 0.06, blue: 0.09, alpha: 0.78)
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous
        clipsToBounds = true
        title.font = Theme.Ramp.font(.panelLabel)
        title.textColor = .white
        title.numberOfLines = 0
        amount.font = Theme.Ramp.font(.panelDetail)
        amount.textColor = .white.withAlphaComponent(0.75)
        words.axis = .vertical
        words.alignment = .leading
        words.spacing = 2
        for view in [title, amount, again] { words.addArrangedSubview(view) }
        again.configuration?.title = String(localized: "Try Again")
        again.configuration?.baseForegroundColor = .white
        again.configuration?.baseBackgroundColor = .white.withAlphaComponent(0.14)
        again.titleLabel?.adjustsFontForContentSizeCategory = true
        again.addAction(
            UIAction { _ in
                Theme.Haptics.tap()
                RaidArrival.shared.fetch()
            }, for: .touchUpInside)
        bar.progressTintColor = .white
        bar.trackTintColor = .white.withAlphaComponent(0.18)
        isAccessibilityElement = false
        lay()
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: RaidArrival.didChange, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Whether the raid is asked for where this stands.
    var isWanted = false { didSet { if isWanted != oldValue { refresh() } } }

    /// Stands with its corner at `corner` of the view it is in, no wider than `most`.
    func stand(at corner: CGPoint, most: CGFloat) {
        guard superview != nil else { return }
        for (line, value) in zip(place, [corner.y, corner.x, max(220, most)]) where line.constant != value { line.constant = value }
        if place.first?.isActive == false { NSLayoutConstraint.activate(place) }
    }

    private func lay() {
        translatesAutoresizingMaskIntoConstraints = false
        for view in [words, bar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            words.topAnchor.constraint(equalTo: topAnchor, constant: Theme.Spacing.m),
            words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.l),
            words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.l),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            words.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Theme.Spacing.m),
            again.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    @objc private func refresh() {
        let arrival = RaidArrival.shared, isShown = isWanted && !arrival.isHere
        if isShown { show(arrival.state) }
        guard isShown != (alpha > 0) else { return }
        if isShown { isHidden = false }
        UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.alpha = isShown ? 1 : 0
        } completion: { _ in
            if self.alpha == 0 { self.isHidden = true }
        }
        if isShown { UIAccessibility.post(notification: .announcement, argument: title.text) }
    }

    private func show(_ state: FilePackStore.State) {
        var hasFailed = false, share: Float = 0
        switch state {
        case .failed: hasFailed = true
        case .installing(let download):
            share = Float(download.fraction)
            amount.text = DictationModelReading.progress(done: download.done, total: download.total)
        case .absent, .installed: amount.text = DictationModelReading.progress(done: 0, total: RaidPack.pack.bytes)
        }
        let said = hasFailed ? String(localized: "The raid could not be downloaded") : String(localized: "Downloading the raid")
        if title.text != said, !isHidden, hasFailed { UIAccessibility.post(notification: .announcement, argument: said) }
        title.text = said
        amount.isHidden = hasFailed
        again.isHidden = !hasFailed
        bar.alpha = hasFailed ? 0 : 1
        words.setCustomSpacing(hasFailed ? Theme.Spacing.m : words.spacing, after: title)
        bar.setProgress(share, animated: share > bar.progress)
    }
}
