import AppKit
import MetalKit
import TailscodeCore

/// A reply Clean holds until it is tidied, drawn where its words will land as motes of light, one
/// for each word held, over the lines the tidied version will take (`CleanMotes`), painted by the
/// GPU (`HoldingMoteRenderer`). It is restated in place as words arrive rather than rebuilt, and it
/// draws only while its window can be seen and something moves: a desk that asks for less motion,
/// or a Mac saving power or running hot, gets one still frame.
@MainActor
final class CleanHoldingView: NSView {
    private var holding: CleanHolding
    private let canvas = MTKView()
    private let height: NSLayoutConstraint
    private let step: CGFloat
    private lazy var gate = DisplayGate(self) { [weak self] in self?.wake() }
    private nonisolated(unsafe) var scrollWatch: NSObjectProtocol?
    private var wasSeen = false

    init(_ holding: CleanHolding) {
        self.holding = holding
        let font = MacTheme.Ramp.font(.answer)
        step = ((font.ascender - font.descender + font.leading) * CGFloat(Typography.spec(.answer).lineHeight))
            .rounded()
        height = canvas.heightAnchor.constraint(equalToConstant: step * CGFloat(holding.lineWidths.count))
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        canvas.isPaused = true
        canvas.enableSetNeedsDisplay = false
        canvas.layer?.isOpaque = false
        canvas.translatesAutoresizingMaskIntoConstraints = false
        HoldingMoteRenderer.shared?.adopt(canvas)
        canvas.delegate = self
        addSubview(canvas)
        NSLayoutConstraint.activate([
            canvas.topAnchor.constraint(equalTo: topAnchor),
            canvas.leadingAnchor.constraint(equalTo: leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: bottomAnchor),
            height,
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        restate(holding)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit {
        if let scrollWatch { NotificationCenter.default.removeObserver(scrollWatch) }
    }

    /// The words held changed: the next frame reads them, and the row grows a line when the
    /// tidied version will.
    func restate(_ holding: CleanHolding) {
        self.holding = holding
        toolTip = holding.spoken
        setAccessibilityLabel(holding.spoken)
        height.constant = step * CGFloat(holding.lineWidths.count)
        wake()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        gate.attach()
        watchScroll()
        wake()
    }

    /// A row scrolled out of the transcript's sight stops drawing, and starts again when it is
    /// scrolled back.
    private func watchScroll() {
        if let scrollWatch { NotificationCenter.default.removeObserver(scrollWatch) }
        scrollWatch = nil
        guard window != nil, let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        scrollWatch = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.wake(asked: false) }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        wake()
    }

    override func layout() {
        super.layout()
        if canvas.isPaused { redrawStill() }
    }

    @objc private func motionPreferenceChanged() { wake() }

    private var holdsStill: Bool {
        let info = ProcessInfo.processInfo
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || info.isLowPowerModeEnabled
            || info.thermalState == .serious || info.thermalState == .critical
    }

    /// Draws while the row can be seen and something moves, and otherwise holds one still frame.
    /// A scroll asks again on every step, so `asked` is false there and the still frame is drawn
    /// only as the row comes back into sight.
    private func wake(asked: Bool = true) {
        let seen = gate.isOpen && !visibleRect.isEmpty
        let moving = seen && !holdsStill && HoldingMoteRenderer.shared != nil
        if canvas.isPaused == moving { canvas.isPaused = !moving }
        let returned = seen && !wasSeen
        wasSeen = seen
        if !moving, seen, asked || returned { redrawStill() }
    }

    /// A still frame drawn before the hold may show is empty, so it is drawn again the moment it
    /// may.
    private func redrawStill() {
        guard window != nil, canvas.bounds.width > 0, HoldingMoteRenderer.shared != nil else { return }
        canvas.draw()
        let wait = holding.delay(at: Date())
        guard wait > 0 else { return }
        let key = holding.key
        DispatchQueue.main.asyncAfter(deadline: .now() + wait + 0.02) { [weak self] in
            guard let self, self.holding.key == key, self.canvas.isPaused else { return }
            self.redrawStill()
        }
    }

    private func render(in view: MTKView) {
        guard let renderer = HoldingMoteRenderer.shared else { return }
        let size = view.bounds.size
        let motes = CleanMotes.frame(
            holding, width: Double(size.width), step: Double(step), at: Date(), still: holdsStill)
        renderer.draw(
            motes, size: size, ink: components(MacTheme.Color.label), model: components(MacTheme.Color.mark), in: view)
    }

    private func components(_ color: NSColor) -> SIMD4<Float> {
        var resolved = color
        effectiveAppearance.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB) ?? color
        }
        return SIMD4(Float(resolved.redComponent), Float(resolved.greenComponent), Float(resolved.blueComponent), 1)
    }
}

extension CleanHoldingView: MTKViewDelegate {
    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { render(in: view) }
    }
}
