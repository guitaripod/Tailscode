import TailscodeCore
import TailscodeMetal
import UIKit

/// The hero's ring: the tightest window's fullness drawn round the clock from the top as a game's
/// gauge on the GPU (``MeterSurface``), its arc walking ``UsageSpectrum`` as far round the hue
/// wheel as the window has been spent and cut into cells, with light flowing round it, a head that
/// burns and throws embers the tighter the window, a glint that orbits it now and then, and a spent
/// window closed into a loop that breathes and crackles. A new reading springs round to where it
/// lands and flashes the stretch it added.
final class RingGaugeView: UIView {
    private let surface = MeterSurface(shape: .ring)
    private let percentLabel = UILabel()
    private let lineWidth: CGFloat = 10
    /// How far the meter's layer reaches past the ring for its halo and embers.
    private static let reach: CGFloat = 10
    private var fraction: Double = 0
    private var id = "hero"

    var calm = false {
        didSet {
            guard oldValue != calm else { return }
            surface.calm = calm
            refreshLook()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        layer.masksToBounds = false
        surface.ringThickness = Double(lineWidth)
        surface.visibility = { [weak self] in self?.meterVisibility ?? .hidden }
        layer.addSublayer(surface.layer)

        percentLabel.font = Theme.Ramp.font(.metricLarge)
        percentLabel.textColor = Theme.Color.label
        percentLabel.textAlignment = .center
        percentLabel.adjustsFontSizeToFitWidth = true
        percentLabel.minimumScaleFactor = 0.3
        percentLabel.numberOfLines = 1
        percentLabel.text = "—"
        percentLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(percentLabel)
        NSLayoutConstraint.activate([
            percentLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            percentLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            percentLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.72),
        ])

        refreshLook()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: RingGaugeView, _: UITraitCollection) in
            view.refreshLook()
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(meterThemeChanged), name: QuotaBoardStore.didChange, object: nil)
    }

    @objc private func meterThemeChanged() {
        refreshLook()
    }

    override var intrinsicContentSize: CGSize { CGSize(width: 104, height: 104) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        surface.setInWindow(window != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        let reach = Self.reach
        surface.place(
            frame: bounds.insetBy(dx: -reach, dy: -reach),
            body: CGRect(
                x: reach + (bounds.width - side) / 2, y: reach + (bounds.height - side) / 2,
                width: side, height: side),
            scale: meterScale)
    }

    /// Shows `fraction` of the window `id` names, so the ring springs from wherever it last stood
    /// for that window rather than from the window the hero showed before.
    func configure(fraction: Double, percentText: String, id: String) {
        percentLabel.text = percentText
        self.fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        self.id = id
        refreshLook()
    }

    private func refreshLook() {
        let traits = traitCollection
        let ground = Theme.Color.groupedSurface.resolvedColor(with: traits)
        let spectrum = UsageSpectrum(
            canvas: ground.hexString, calm: calm, theme: QuotaBoardStore.current.meterTheme)
        let style = UsageBarStyle(fill: fraction, tone: .quiet)
        var look = MeterLook(
            spectrum: spectrum, style: style, track: spectrum.color(at: fraction),
            trackAlpha: style.trackTint + 0.06, ground: MeterInk(ground, traits).rgb,
            tickInk: MeterInk(Theme.Color.label, traits).rgb)
        look.trackTint = 0
        look.glow *= 0.8
        surface.look = look
        surface.show(MeterReading(fill: fraction, state: style.state), id: id)
    }
}
