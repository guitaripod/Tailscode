import AppKit
import CodingAgentKit
import TailscodeCore

/// A model open in its chat's pane: as large as there is room for, its name and size at the head with
/// what can be done with the file, and the way into Blender at the foot.
///
/// It stays while the agent works, and the next version takes its place.
@MainActor
final class Model3DPanelView: NSView {
    let model: Model3DFrameView
    var onClose: (() -> Void)?
    var onMenu: (() -> NSMenu?)?
    var onDrag: (() -> (any NSPasteboardWriting)?)?
    /// What the way into Blender is called for the model that stands here, or nil when there is none.
    var blenderTitle: (() -> String?)?
    var onBlender: (() -> Void)?

    private let icon = Model3DFileIcon("")
    private let titleLabel = RowKit.label("", font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
    private let detailLabel = RowKit.label(
        "", font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.label)
    private let play = RowKit.ActionButton(title: "") {}
    private let home = RowKit.ActionButton(title: "") {}
    private let more = RowKit.ActionButton(title: "") {}
    private let close = RowKit.ActionButton(title: "") {}
    private let blender = RowKit.ActionButton(title: "") {}
    private let foot = NSStackView()

    init(_ model: Model3DFrameView) {
        self.model = model
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.card
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        addSubview(model)
        NSLayoutConstraint.activate([
            model.topAnchor.constraint(equalTo: topAnchor), model.bottomAnchor.constraint(equalTo: bottomAnchor),
            model.leadingAnchor.constraint(equalTo: leadingAnchor),
            model.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        layHead()
        layFoot()
        model.onChange = { [weak self] in self?.sync() }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        relabel()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func layHead() {
        Self.round(close, "xmark", Localized.text("Close")) { [weak self] in self?.onClose?() }
        Self.round(more, "ellipsis", Localized.text("More")) { [weak self] in
            guard let self, let menu = self.onMenu?() else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: self.more.bounds.maxY + 6), in: self.more)
        }
        icon.onDrag = { [weak self] in self?.onDrag?() }
        titleLabel.lineBreakMode = .byTruncatingMiddle
        for label in [titleLabel, detailLabel] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let words = NSStackView(views: [titleLabel, detailLabel])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        let edge = MacTheme.Spacing.m
        for view in [icon, words, more, close] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: edge),
            icon.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            words.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: MacTheme.Spacing.s),
            words.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            words.trailingAnchor.constraint(lessThanOrEqualTo: more.leadingAnchor, constant: -MacTheme.Spacing.s),
            more.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -MacTheme.Spacing.s),
            more.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            close.topAnchor.constraint(equalTo: topAnchor, constant: edge),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -edge),
        ])
    }

    private func layFoot() {
        Self.round(play, "play.fill", Model3DReading.playTitle) { [weak model] in
            model.map { $0.surface.play(!$0.surface.isPlaying) }
        }
        Self.round(home, "arrow.counterclockwise", Model3DReading.homeTitle) { [weak model] in
            model?.surface.goHome()
        }
        blender.bezelStyle = .glass
        blender.borderShape = .capsule
        blender.controlSize = .large
        blender.refusesFirstResponder = true
        blender.setAction { [weak self] in self?.onBlender?() }
        foot.setViews([play, blender, home], in: .center)
        foot.spacing = MacTheme.Spacing.s
        foot.translatesAutoresizingMaskIntoConstraints = false
        addSubview(foot)
        NSLayoutConstraint.activate([
            foot.centerXAnchor.constraint(equalTo: centerXAnchor),
            foot.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MacTheme.Spacing.m),
            foot.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -2 * MacTheme.Spacing.m),
        ])
    }

    private static let side: CGFloat = 30

    private static func round(
        _ button: RowKit.ActionButton, _ symbol: String, _ title: String, _ act: @escaping () -> Void
    ) {
        button.bezelStyle = .glass
        button.borderShape = .circle
        button.imagePosition = .imageOnly
        button.refusesFirstResponder = true
        button.setAction(act)
        wear(button, symbol, title)
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: side), button.heightAnchor.constraint(equalToConstant: side),
        ])
    }

    private static func wear(_ button: NSButton, _ symbol: String, _ title: String) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        button.setAccessibilityLabel(title)
        button.toolTip = title
    }

    override func layout() {
        super.layout()
        let hasFoot = foot.arrangedSubviews.contains { !$0.isHidden }
        let wanted = hasFoot ? foot.frame.height + 2 * MacTheme.Spacing.m : MacTheme.Spacing.l
        if abs(model.chipLift - wanted) > 0.5 { model.chipLift = wanted }
    }

    /// Reads the head and the foot anew from the model that stands here.
    func relabel() {
        guard let file = model.surface.file, let facts = model.surface.held?.facts else { return }
        let name = MediaTileReading.name(of: file)
        icon.wear(name)
        titleLabel.stringValue = name
        detailLabel.stringValue = Model3DReading.detail(facts)
        detailLabel.isHidden = detailLabel.stringValue.isEmpty
        let backdrop = facts.isClear ? nil : facts.backdrop
        appearance = Self.appearance(over: backdrop)
        let ink = backdrop == nil ? MacTheme.Color.label : .labelColor
        titleLabel.textColor = ink
        detailLabel.textColor = ink.withAlphaComponent(0.8)
        let title = blenderTitle?()
        blender.title = title ?? ""
        blender.isHidden = title == nil
        setAccessibilityLabel(name)
        model.relabel()
        sync()
    }

    /// Dark words over a light backdrop and light ones over a dark one, whatever the app wears. They are the
    /// system's own black and white there: a theme's ink is made for its own page.
    private static func appearance(over backdrop: SIMD3<Double>?) -> NSAppearance? {
        guard let backdrop else { return nil }
        let light = (0..<3).map { pow(max(0, backdrop[$0]), 2.2) }
        let isLight = light[0] * 0.2126 + light[1] * 0.7152 + light[2] * 0.0722 > 0.18
        return NSAppearance(named: isLight ? .aqua : .darkAqua)
    }

    private func sync() {
        let surface = model.surface
        play.isHidden = !surface.canPlay
        Self.wear(
            play, surface.isPlaying ? "pause.fill" : "play.fill",
            surface.isPlaying ? Model3DReading.pauseTitle : Model3DReading.playTitle)
        home.isHidden = !surface.isMoved
        needsLayout = true
    }
}

/// The edge between a chat and the model beside it, held to give either of them more room.
@MainActor
final class Model3DEdgeView: NSView {
    /// How far the hand went, in points across and down.
    var onDrag: ((CGSize) -> Void)?
    var isUpright = true {
        didSet { if isUpright != oldValue { window?.invalidateCursorRects(for: self) } }
    }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) { onDrag?(CGSize(width: event.deltaX, height: event.deltaY)) }
    override func resetCursorRects() { addCursorRect(bounds, cursor: isUpright ? .resizeLeftRight : .resizeUpDown) }
}

extension Model3DEdgeView: KeyTwin {}
