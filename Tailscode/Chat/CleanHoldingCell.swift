import MetalKit
import TailscodeCore
import UIKit

/// A reply Clean holds until it is tidied, drawn where its words will land as motes of light, one
/// for each word held, over the lines the tidied version will take (`CleanMotes`), painted by the
/// GPU (`HoldingMoteRenderer`). The view draws only while it is on screen and something moves: a
/// reader who asked for less motion, Low Power Mode or a phone running hot gets one still frame.
/// Where Metal cannot draw, the row keeps its height and stays empty, as the hold always was.
final class CleanHoldingCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "CleanHoldingCell"

    private let canvas = MTKView()
    private var top: NSLayoutConstraint!
    private var height: NSLayoutConstraint!
    private var holding: CleanHolding?
    private var step: CGFloat = 0
    private nonisolated(unsafe) var observers: [NSObjectProtocol] = []
    private var inks: (label: SIMD4<Float>, model: SIMD4<Float>)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
        canvas.isUserInteractionEnabled = false
        canvas.isPaused = true
        canvas.enableSetNeedsDisplay = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        HoldingMoteRenderer.shared?.adopt(canvas)
        canvas.delegate = self
        contentView.addSubview(canvas)
        let inset = Theme.Spacing.s * 2
        top = canvas.topAnchor.constraint(equalTo: contentView.topAnchor)
        height = canvas.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            top, height,
            canvas.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: inset),
            canvas.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -inset),
            canvas.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (cell: CleanHoldingCell, _) in
            cell.inks = nil
            cell.wake()
        }
        isAccessibilityElement = true
        accessibilityTraits = [.staticText, .updatesFrequently]
        for name in [
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            Notification.Name.NSProcessInfoPowerStateDidChange,
            ProcessInfo.thermalStateDidChangeNotification,
        ] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.wake() }
                })
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    var gapAbove: CGFloat = 0 {
        didSet { top.constant = gapAbove }
    }

    /// Takes what the row says now, and says whether it stands at another height for it: one more word
    /// changes the row and only a word that opens a line makes it taller.
    @discardableResult
    func configure(_ holding: CleanHolding) -> Bool {
        self.holding = holding
        accessibilityLabel = holding.spoken
        let font = Theme.Ramp.font(.answer)
        step = (font.lineHeight * CGFloat(Typography.spec(.answer).lineHeight)).rounded()
        let stood = height.constant
        height.constant = step * CGFloat(holding.lineWidths.count)
        wake()
        return height.constant != stood
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        holding = nil
        canvas.isPaused = true
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        wake()
    }

    /// The collection view hides a cell it holds for reuse rather than taking it out of the
    /// window, and a hidden cell drawing at full tempo is frames spent on nothing.
    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            wake()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if canvas.isPaused { redrawStill() }
    }

    /// Reduce Motion, Low Power Mode and a phone running hot all ask for the same thing: the motes
    /// at rest in their final ink, drawn once.
    private var holdsStill: Bool {
        let info = ProcessInfo.processInfo
        return UIAccessibility.isReduceMotionEnabled || info.isLowPowerModeEnabled
            || info.thermalState == .serious || info.thermalState == .critical
    }

    private func wake() {
        let moving = holding != nil && window != nil && !isHidden && !holdsStill && HoldingMoteRenderer.shared != nil
        canvas.isPaused = !moving
        if !moving { redrawStill() }
    }

    /// A still frame drawn before the hold may show is empty, so it is drawn again the moment it
    /// may.
    private func redrawStill() {
        guard let holding, window != nil, canvas.bounds.width > 0 else { return }
        canvas.draw()
        let wait = holding.delay(at: Date())
        guard wait > 0 else { return }
        let key = holding.key
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.02) { [weak self] in
            guard let self, self.holding?.key == key, self.canvas.isPaused else { return }
            self.redrawStill()
        }
    }

    private func render(in view: MTKView) {
        guard let holding, let renderer = HoldingMoteRenderer.shared else { return }
        let start = ContinuousClock.now
        let size = view.bounds.size
        let motes = CleanMotes.frame(
            holding, width: Double(size.width), step: Double(step), at: Date(), still: holdsStill)
        let placed = ContinuousClock.now
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
            let commands = renderer.queue.makeCommandBuffer()
        else { return }
        let drawn = ContinuousClock.now
        let inks = self.inks ?? (
            Self.components(Theme.Color.label, traitCollection), Self.components(Theme.Color.special, traitCollection))
        self.inks = inks
        renderer.encode(motes, size: size, ink: inks.label, model: inks.model, pass: pass, into: commands)
        commands.present(drawable)
        commands.commit()
        #if DEBUG
            if HoldingMotesBench.isOn {
                HoldingMotesBench.note(
                    place: HoldingMotesBench.milliseconds(since: start) - HoldingMotesBench.milliseconds(since: placed),
                    drawable: HoldingMotesBench.milliseconds(since: placed) - HoldingMotesBench.milliseconds(since: drawn),
                    total: HoldingMotesBench.milliseconds(since: start))
            }
        #endif
    }

    private static func components(_ color: UIColor, _ traits: UITraitCollection) -> SIMD4<Float> {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return SIMD4(Float(red), Float(green), Float(blue), 1)
    }
}

extension CleanHoldingCell: MTKViewDelegate {
    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { render(in: view) }
    }
}
