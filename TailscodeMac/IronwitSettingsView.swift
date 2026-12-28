import AppKit
import TailscodeCore

/// The panels of Ironwit in Settings: a picture of an open one, and under it a size for the whole,
/// a size and a switch for each panel, and the side the head and the steps stand on. The picture is
/// laid out by the code that lays out the real one, and every open Ironwit follows the hand.
@MainActor
final class IronwitSettingsView: NSStackView {
    private struct Line {
        let slider: NSSlider
        let value: NSTextField
        let back: NSButton
        let source: NSTextField
        let toggle: NSButton?
    }

    private let map = IronwitMapView()
    private var whole: Line?
    private var lines: [NeuralPanel: Line] = [:]
    private let side = NSSegmentedControl()
    private let resetAll = NSButton(title: "", target: nil, action: nil)
    private nonisolated(unsafe) var watches: [any NSObjectProtocol] = []

    private static let wholeID = "all"
    private static let sliderWidth: CGFloat = 170
    private static let backWidth: CGFloat = 112

    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = MacTheme.Spacing.s
        build()
        refresh()
        for name in [NeuralPanelStore.didChange, TypeScaleStore.didChange, ChatDensitySetting.didChange] {
            watches.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainThread.call { self?.refresh() }
                })
        }
    }

    deinit {
        for watch in watches { NotificationCenter.default.removeObserver(watch) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        addArrangedSubview(MacDialogs.sectionHeader(NeuralPanelWords.sizesTitle))
        addArrangedSubview(MacDialogs.detailLabel(NeuralPanelWords.sizesFooter, wraps: true))
        addArrangedSubview(map)
        setCustomSpacing(MacTheme.Spacing.l, after: map)
        let all = makeLine(id: Self.wholeID, name: NeuralPanelWords.wholeTitle, toggle: nil)
        whole = all
        addArrangedSubview(row(title: label(NeuralPanelWords.wholeTitle), detail: NeuralPanelWords.wholeDetail, line: all))
        for panel in NeuralPanel.allCases {
            let toggle = panel.canHide ? makeToggle(panel) : nil
            let line = makeLine(id: panel.rawValue, name: panel.title, toggle: toggle)
            lines[panel] = line
            addArrangedSubview(row(title: toggle ?? label(panel.title), detail: panel.detail, line: line))
        }

        side.segmentCount = NeuralPanelSetup.ColumnSide.allCases.count
        side.trackingMode = .selectOne
        for (index, choice) in NeuralPanelSetup.ColumnSide.allCases.enumerated() {
            side.setLabel(choice.title, forSegment: index)
        }
        side.target = self
        side.action = #selector(sideChosen)
        side.setAccessibilityLabel(NeuralPanelWords.sideTitle)
        addArrangedSubview(
            row(title: label(NeuralPanelWords.sideTitle), detail: NeuralPanelWords.sideDetail, trailing: [side]))

        resetAll.title = Localized.text("Reset")
        resetAll.target = self
        resetAll.action = #selector(resetEverything)
        resetAll.bezelStyle = .rounded
        resetAll.setAccessibilityLabel(NeuralPanelWords.resetTitle)
        addArrangedSubview(
            row(title: label(NeuralPanelWords.resetTitle), detail: NeuralPanelWords.resetDetail, trailing: [resetAll]))

        for view in arrangedSubviews.dropFirst() {
            view.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
        }
    }

    private func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = MacTheme.Ramp.font(.panelLabel)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private func makeToggle(_ panel: NeuralPanel) -> NSButton {
        let toggle = NSButton(checkboxWithTitle: panel.title, target: self, action: #selector(panelToggled(_:)))
        toggle.identifier = NSUserInterfaceItemIdentifier(panel.rawValue)
        toggle.font = MacTheme.Ramp.font(.panelLabel)
        toggle.setAccessibilityLabel(NeuralPanelWords.shows(panel))
        toggle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return toggle
    }

    private func makeLine(id: String, name: String, toggle: NSButton?) -> Line {
        let slider = NSSlider(
            value: TypeScale.standard, minValue: TypeScale.lowest, maxValue: TypeScale.highest, target: self,
            action: #selector(sliderMoved(_:)))
        slider.isContinuous = true
        slider.altIncrementValue = TypeScale.step
        slider.identifier = NSUserInterfaceItemIdentifier(id)
        slider.setAccessibilityLabel(name)
        slider.widthAnchor.constraint(equalToConstant: Self.sliderWidth).isActive = true

        let value = NSTextField(labelWithString: "")
        value.font = MacTheme.Ramp.font(.metricValue)
        value.alignment = .right
        value.widthAnchor.constraint(equalToConstant: 48).isActive = true

        let back = NSButton(title: Localized.text("Default"), target: self, action: #selector(givenBack(_:)))
        back.identifier = NSUserInterfaceItemIdentifier(id)
        back.bezelStyle = .rounded
        back.controlSize = .small
        back.lineBreakMode = .byTruncatingTail
        back.toolTip = NeuralPanelWords.giveBack
        back.widthAnchor.constraint(equalToConstant: Self.backWidth).isActive = true

        let source = MacDialogs.detailLabel("")
        source.alignment = .right
        source.lineBreakMode = .byTruncatingTail
        source.widthAnchor.constraint(equalToConstant: Self.backWidth).isActive = true
        return Line(slider: slider, value: value, back: back, source: source, toggle: toggle)
    }

    private func row(title: NSView, detail: String, line: Line) -> NSStackView {
        row(title: title, detail: detail, trailing: [line.slider, line.value, line.back, line.source])
    }

    /// A name and what it is on the left, whatever sets it on the right.
    private func row(title: NSView, detail: String, trailing: [NSView]) -> NSStackView {
        let filler = NSView()
        filler.setContentHuggingPriority(.init(1), for: .horizontal)
        let top = NSStackView(views: [title, filler] + trailing)
        top.orientation = .horizontal
        top.spacing = MacTheme.Spacing.s
        let words = MacDialogs.detailLabel(detail, wraps: true)
        let column = NSStackView(views: [top, words])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        top.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        words.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        return column
    }

    /// Every control and the picture, from the one answer the store holds.
    private func refresh() {
        let setup = NeuralPanelStore.current()
        if let whole {
            show(setup.wholeScale(chat: Self.chat), source: NeuralPanelWords.wholeSource(setup), isShown: true, in: whole)
        }
        for (panel, line) in lines {
            show(
                setup.scale(of: panel, chat: Self.chat), source: NeuralPanelWords.source(of: panel, in: setup),
                isShown: setup.shows(panel), in: line)
        }
        side.selectedSegment = NeuralPanelSetup.ColumnSide.allCases.firstIndex(of: setup.columnSide) ?? 0
        side.isEnabled = setup.shows(.head) || setup.shows(.steps)
        resetAll.isEnabled = !setup.isStandard
        map.show(setup)
    }

    /// `source` is where a size that is not the row's own comes from. It stands where the button
    /// that gives a size back does while there is nothing to give.
    private func show(_ scale: Double, source: String?, isShown: Bool, in line: Line) {
        line.slider.doubleValue = scale
        line.slider.isEnabled = isShown
        line.value.stringValue = TypeScale.reading(Int((scale * 100).rounded()))
        line.value.textColor = isShown ? MacTheme.Color.label : MacTheme.Color.tertiaryLabel
        line.source.stringValue = source ?? ""
        line.source.isHidden = source == nil
        line.back.isHidden = source != nil
        line.back.isEnabled = isShown
        line.toggle?.state = isShown ? .on : .off
    }

    private static func chat(_ area: TypeArea) -> Double { TypeScaleStore.scale(area) }

    private func panel(of sender: NSView) -> NeuralPanel? {
        (sender.identifier?.rawValue).flatMap(NeuralPanel.init(rawValue:))
    }

    @objc private func sliderMoved(_ sender: NSSlider) {
        size(sender, to: sender.doubleValue)
    }

    @objc private func givenBack(_ sender: NSButton) {
        size(sender, to: nil)
    }

    private func size(_ sender: NSView, to scale: Double?) {
        if let panel = panel(of: sender) {
            NeuralPanelStore.update { $0.sizing(panel, to: scale) }
        } else {
            NeuralPanelStore.update { $0.sizingWhole(to: scale) }
        }
    }

    @objc private func panelToggled(_ sender: NSButton) {
        guard let panel = panel(of: sender) else { return }
        NeuralPanelStore.update { $0.showing(panel, sender.state == .on) }
    }

    @objc private func sideChosen(_ sender: NSSegmentedControl) {
        let sides = NeuralPanelSetup.ColumnSide.allCases
        guard sides.indices.contains(sender.selectedSegment) else { return }
        NeuralPanelStore.update { $0.standing(sides[sender.selectedSegment]) }
    }

    @objc private func resetEverything() { NeuralPanelStore.reset() }
}

/// The picture: `NeuralPanelMap`'s tiles in the colours of the theme, as wide as the page.
@MainActor
final class IronwitMapView: NSView {
    private var setup = NeuralPanelSetup.standard
    private var tall: NSLayoutConstraint?
    private static let radius: CGFloat = 6

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let height = heightAnchor.constraint(equalToConstant: 300)
        height.isActive = true
        tall = height
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(NeuralPanelWords.previewLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    func show(_ next: NeuralPanelSetup) {
        setup = next
        setAccessibilityValue(NeuralPanelMap.spoken(setup: next) { TypeScaleStore.scale($0) })
        needsLayout = true
        needsDisplay = true
    }

    private var map: NeuralPanelMap {
        NeuralPanelMap.make(
            setup: setup, drawnWidth: Double(bounds.width), density: ChatDensitySetting.current
        ) { TypeScaleStore.scale($0) }
    }

    override func layout() {
        super.layout()
        let height = CGFloat(map.height.rounded(.up))
        if bounds.width > 1, let tall, abs(tall.constant - height) > 0.5 { tall.constant = height }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let inks = BrainInks.current(for: effectiveAppearance)
        for tile in map.tiles { draw(tile, inks: inks) }
    }

    private func draw(_ tile: NeuralPanelMap.Tile, inks: BrainInks) {
        let box = Self.rect(tile.frame).insetBy(dx: 0.5, dy: 0.5)
        let shape = NSBezierPath(roundedRect: box, xRadius: Self.radius, yRadius: Self.radius)
        inks.raised.setFill()
        shape.fill()
        inks.rule.setStroke()
        shape.stroke()
        inks.textDim.withAlphaComponent(0.22).setFill()
        for bar in tile.bars {
            let rect = Self.rect(bar)
            NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2).fill()
        }
        for (zone, spot) in zip(NeuralZone.allCases, tile.zones) {
            inks.page(zone).setFill()
            NSBezierPath(ovalIn: Self.rect(spot)).fill()
        }
        drawName(tile, inks: inks)
    }

    /// The panel's name, and its size beside it where both fit.
    private func drawName(_ tile: NeuralPanelMap.Tile, inks: BrainInks) {
        let font = NSFont.systemFont(ofSize: tile.titleSize, weight: .semibold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let name = NSAttributedString(
            string: tile.panel.title, attributes: [.font: font, .foregroundColor: inks.text, .paragraphStyle: paragraph])
        let percent = NSAttributedString(
            string: TypeScale.reading(Int((setup.scale(of: tile.panel) { TypeScaleStore.scale($0) } * 100).rounded())),
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: tile.titleSize, weight: .regular),
                .foregroundColor: inks.textDim,
            ])
        let room = tile.panel == .card || tile.panel == .controls ? tile.title.width * 0.6 : tile.title.width
        let height = name.size().height
        let y = CGFloat(tile.title.y + tile.title.height / 2) - height / 2
        let width = min(name.size().width.rounded(.up), CGFloat(room))
        name.draw(in: CGRect(x: CGFloat(tile.title.x), y: y, width: width, height: height))
        let gap = CGFloat(tile.titleSize * 0.6)
        guard width + gap + percent.size().width <= CGFloat(room) else { return }
        percent.draw(at: CGPoint(x: CGFloat(tile.title.x) + width + gap, y: y))
    }

    private static func rect(_ rect: NeuralRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}
