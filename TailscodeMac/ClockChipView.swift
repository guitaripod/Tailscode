import AppKit
import TailscodeCore

/// The world clock's mark at the foot of the sidebar: the sky at this desk as a sixteen-point glyph
/// and the time beside it. A click, Space or Return opens the glance — the date, the places and the
/// machines — and the glance's own row opens Meridian, the sheet; nothing opens under a resting
/// pointer, so passing over the foot of the list never makes a surface appear. It is drawn once a
/// minute from `MeridianFeed`'s one clock and runs no clock of its own, and it is always there: a
/// clock with nothing to say is still a clock.
@MainActor
final class ClockChipView: ChipButton, NSPopoverDelegate {
    private let sky = SkyGlyphView()
    private let timeLabel = NSTextField(labelWithString: "")
    private var reading: WorldClockReading
    private var popover: NSPopover?
    private var glance: ClockGlanceViewController?
    private var hovering = false {
        didSet {
            guard hovering != oldValue else { return }
            needsDisplay = true
        }
    }

    init() {
        reading = MeridianFeed.shared.reading()
        super.init(kind: .control)
        timeLabel.lineBreakMode = .byClipping
        timeLabel.setAccessibilityElement(false)
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = NSStackView(views: [sky, timeLabel])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = CGFloat(metrics.iconGap)
        install(content: row)
        target = self
        action = #selector(pressed)
        setAccessibilityRole(.button)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                owner: self))
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(refresh), name: MeridianFeed.didTick, object: nil)
        center.addObserver(
            self, selector: #selector(refresh), name: WorldClockStore.didChange, object: nil)
        center.addObserver(
            self, selector: #selector(refresh), name: MacTheme.Chrome.didRepaint, object: nil)
        render()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        NotificationCenter.default.removeObserver(self)
    }

    var currentReading: WorldClockReading { reading }

    override var acceptsFirstResponder: Bool { true }

    override func updateLayer() {
        super.updateLayer()
        guard let layer, hovering || popover != nil else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.borderColor = MacTheme.Color.accent.cgColor
            layer.borderWidth = 1
        }
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
    }

    /// A click on the chip while its glance is up closes the glance. The press has to be taken here
    /// rather than in the action: a semitransient popover closes on an outside press first, and an
    /// action that always opened the glance would put it straight back under the hand that meant to
    /// shut it.
    override func mouseDown(with event: NSEvent) {
        guard popover != nil else { return super.mouseDown(with: event) }
        closeGlance()
    }

    override func keyDown(with event: NSEvent) {
        switch event.charactersIgnoringModifiers {
        case "\r", "\u{3}":
            popover == nil ? showGlance() : closeGlance()
        case "\u{1b}" where popover != nil: closeGlance()
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        pressed()
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { closeGlance() }
    }

    override func viewDidHide() {
        super.viewDidHide()
        closeGlance()
    }

    /// The glance, opened without a pointer — the road `--open clock-glance` takes so the popover
    /// can be drawn and measured the same way twice.
    func reveal() { showGlance() }

    @objc private func refresh() {
        reading = MeridianFeed.shared.reading()
        render()
        glance?.apply(reading)
    }

    private func render() {
        timeLabel.font = MacTheme.Ramp.font(.statusLine)
        timeLabel.textColor = MacTheme.Color.label
        timeLabel.stringValue = reading.chipTime
        sky.apply(reading.sky)
        toolTip = reading.spoken
        setAccessibilityLabel(reading.spoken)
        invalidateIntrinsicContentSize()
    }

    @objc private func pressed() {
        showGlance()
    }

    private func openMeridian() {
        closeGlance()
        guard let window else { return }
        MeridianSheetController.shared.present(in: window)
    }

    private func showGlance() {
        guard popover == nil, window != nil, !MeridianSheetController.shared.isUp else { return }
        reading = MeridianFeed.shared.reading()
        let controller = ClockGlanceViewController(reading: reading)
        controller.onOpen = { [weak self] in self?.openMeridian() }
        let popover = NSPopover()
        popover.behavior = .semitransient
        popover.delegate = self
        popover.ground(controller)
        popover.show(relativeTo: bounds, of: self, preferredEdge: .maxY)
        self.popover = popover
        glance = controller
        needsDisplay = true
    }

    private func closeGlance() {
        popover?.close()
        popover = nil
        glance = nil
        needsDisplay = true
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        glance = nil
        needsDisplay = true
    }
}
