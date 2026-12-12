import TailscodeCore
import UIKit

/// Clean's five stops as one capsule a thumb slides along: each stop wears its symbol, its name
/// and how much of the preview reply it keeps, and a drag moves the thumb under the finger,
/// notching at each stop, before it springs onto the nearest one. `.valueChanged` fires as the
/// stop under the finger changes; `.primaryActionTriggered` when it settles.
final class CleanStopDial: UIControl, UIPointerInteractionDelegate {
    private(set) var level: CleanLevel = .edited
    private(set) var isSettled = true
    private let track = UIView()
    private let thumb = UIView()
    private var stops: [Stop] = []
    private var dragX: CGFloat?
    private static let trackHeight: CGFloat = 58

    @MainActor private final class Stop {
        let level: CleanLevel
        let symbol = UIImageView()
        let name = UILabel()
        let share = UILabel()

        init(_ level: CleanLevel) { self.level = level }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .adjustable
        track.backgroundColor = Theme.Color.groupedSurface
        track.layer.cornerCurve = .continuous
        track.isUserInteractionEnabled = false
        addSubview(track)
        thumb.backgroundColor = Theme.Color.accent
        thumb.layer.cornerCurve = .continuous
        thumb.layer.shadowColor = Theme.Color.accent.cgColor
        thumb.layer.shadowOpacity = 0.35
        thumb.layer.shadowRadius = 10
        thumb.layer.shadowOffset = CGSize(width: 0, height: 4)
        thumb.isUserInteractionEnabled = false
        addSubview(thumb)
        for level in CleanLevel.allCases {
            let stop = Stop(level)
            stop.symbol.image = UIImage(
                systemName: level.symbol,
                withConfiguration: UIImage.SymbolConfiguration(textStyle: .title3, scale: .medium))
            stop.symbol.contentMode = .center
            stop.name.font = Theme.Font.capped(.caption1, maximum: 15)
            stop.name.textAlignment = .center
            stop.name.adjustsFontSizeToFitWidth = true
            stop.name.minimumScaleFactor = 0.7
            stop.share.font = UIFont.monospacedDigitSystemFont(
                ofSize: Theme.Font.capped(.caption2, maximum: 13).pointSize, weight: .semibold)
            stop.share.textAlignment = .center
            stop.share.textColor = Theme.Color.tertiaryLabel
            [stop.symbol, stop.name, stop.share].forEach {
                $0.isUserInteractionEnabled = false
                addSubview($0)
            }
            stops.append(stop)
        }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        addGestureRecognizer(pan)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
        addInteraction(UIPointerInteraction(delegate: self))
    }

    /// The pointer answers the track alone, as a capsule the size of the rail it slides the thumb
    /// along: the names under the stops are read, never pressed, so they get no plate of their own.
    func pointerInteraction(
        _ interaction: UIPointerInteraction, regionFor request: UIPointerRegionRequest,
        defaultRegion region: UIPointerRegion
    ) -> UIPointerRegion? {
        UIPointerRegion(rect: track.frame, identifier: nil)
    }

    func pointerInteraction(
        _ interaction: UIPointerInteraction, styleFor region: UIPointerRegion
    ) -> UIPointerStyle? {
        UIPointerStyle(
            effect: .highlight(UITargetedPreview(view: track)),
            shape: .roundedRect(track.bounds, radius: Self.trackHeight / 2))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.trackHeight + 8 + labelHeight * 2 + 2)
    }

    private var labelHeight: CGFloat { ceil(stops.first?.name.font.lineHeight ?? 16) }

    /// Puts the thumb on a stop and names every stop; `shares` is what each keeps of the preview.
    func show(_ level: CleanLevel, names: [CleanLevel: String], shares: [CleanLevel: Double], animated: Bool) {
        self.level = level
        for stop in stops {
            stop.name.text = names[stop.level] ?? stop.level.title
            stop.share.text = shares[stop.level].map { "\(Int(($0 * 100).rounded()))%" } ?? " "
        }
        accessibilityLabel = CleanSetting.title
        accessibilityValue = [names[level] ?? level.title, level.caption].joined(separator: ", ")
        restyle()
        guard animated else {
            setNeedsLayout()
            return
        }
        UIView.animate(
            withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.78, initialSpringVelocity: 0.4,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.placeThumb()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        track.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.trackHeight)
        track.layer.cornerRadius = Self.trackHeight / 2
        let slot = bounds.width / CGFloat(stops.count)
        for (index, stop) in stops.enumerated() {
            let x = slot * CGFloat(index)
            stop.symbol.frame = CGRect(x: x, y: 0, width: slot, height: Self.trackHeight)
            stop.name.frame = CGRect(x: x + 2, y: Self.trackHeight + 8, width: slot - 4, height: labelHeight)
            stop.share.frame = CGRect(x: x, y: Self.trackHeight + 8 + labelHeight, width: slot, height: labelHeight)
        }
        placeThumb()
    }

    private func placeThumb() {
        let slot = bounds.width / CGFloat(max(stops.count, 1))
        let inset: CGFloat = 4
        let height = Self.trackHeight - inset * 2
        let center = dragX ?? slot * (CGFloat(level.rawValue) + 0.5)
        let x = min(max(center - slot / 2, 0), bounds.width - slot)
        thumb.frame = CGRect(x: x + inset, y: inset, width: slot - inset * 2, height: height)
        thumb.layer.cornerRadius = height / 2
        thumb.layer.shadowPath = UIBezierPath(roundedRect: thumb.bounds, cornerRadius: height / 2).cgPath
    }

    private func restyle() {
        for stop in stops {
            let chosen = stop.level == level
            stop.symbol.tintColor = chosen ? Theme.Color.onAccent : Theme.Color.secondaryLabel
            stop.name.textColor = chosen ? Theme.Color.label : Theme.Color.secondaryLabel
            stop.name.font = chosen
                ? UIFont.systemFont(ofSize: Theme.Font.capped(.caption1, maximum: 15).pointSize, weight: .semibold)
                : Theme.Font.capped(.caption1, maximum: 15)
            stop.share.textColor = chosen ? Theme.Color.accent : Theme.Color.tertiaryLabel
        }
    }

    private func level(at x: CGFloat) -> CleanLevel {
        let slot = bounds.width / CGFloat(stops.count)
        let index = min(max(Int(x / slot), 0), stops.count - 1)
        return CleanLevel(rawValue: index) ?? .edited
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        let x = pan.location(in: self).x
        switch pan.state {
        case .began, .changed:
            dragX = min(max(x, 0), bounds.width)
            isSettled = false
            placeThumb()
            move(to: level(at: x))
        default:
            dragX = nil
            isSettled = true
            UIView.animate(
                withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.72, initialSpringVelocity: 0.6,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.placeThumb()
            }
            sendActions(for: .primaryActionTriggered)
        }
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        isSettled = true
        let chosen = level(at: tap.location(in: self).x)
        guard chosen != level else { return }
        Theme.Haptics.selection()
        level = chosen
        restyle()
        sendActions(for: .valueChanged)
        sendActions(for: .primaryActionTriggered)
    }

    private func move(to next: CleanLevel) {
        guard next != level else { return }
        Theme.Haptics.notch()
        level = next
        restyle()
        sendActions(for: .valueChanged)
    }

    override func accessibilityIncrement() { step(1) }

    override func accessibilityDecrement() { step(-1) }

    private func step(_ by: Int) {
        guard let next = CleanLevel(rawValue: level.rawValue + by) else { return }
        isSettled = true
        level = next
        restyle()
        sendActions(for: .valueChanged)
        sendActions(for: .primaryActionTriggered)
    }
}
