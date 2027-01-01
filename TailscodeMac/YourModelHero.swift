import AppKit
import MidgarCore
import TailscodeCore

/// The head of the page: who writes, what that costs and where it runs, and the one button where something is
/// missing.
@MainActor
final class YourModelHeroView: FillingStack {
    var onPress: ((YourModelPage.Action) -> Void)?
    private let glyph = NSImageView(image: NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil) ?? NSImage())
    private let title = NSTextField(wrappingLabelWithString: "")
    private let body = MacDialogs.detailLabel("", wraps: true)
    private let facts = FillingStack()
    private let bar = NSProgressIndicator()
    private let button = NSButton(title: "", target: nil, action: nil)
    private var page: YourModelPage?

    convenience init() {
        self.init(topDown: false, stretches: true)
        spacing = MacTheme.Spacing.s
        glyph.symbolConfiguration = .init(pointSize: 30 * MacTheme.UIScale.factor, weight: .medium)
        glyph.imageAlignment = .alignLeft
        glyph.wantsLayer = true
        title.font = .systemFont(ofSize: 22 * MacTheme.UIScale.factor, weight: .bold)
        title.textColor = MacTheme.Color.label
        title.isSelectable = false
        facts.spacing = 6
        bar.isIndeterminate = false
        bar.maxValue = 1
        button.bezelStyle = .rounded
        button.controlSize = .large
        button.keyEquivalent = ""
        button.target = self
        button.action = #selector(pressed)
        let press = NSStackView(views: [button])
        for view in [glyph, title, body, facts, bar, press] { addArrangedSubview(view) }
        setCustomSpacing(MacTheme.Spacing.l, after: body)
        setCustomSpacing(MacTheme.Spacing.l, after: facts)
    }

    func draw(_ next: YourModelPage) {
        let last = page
        page = next
        title.stringValue = next.title
        body.stringValue = next.body
        glyph.contentTintColor = next.tone == .ready ? MacTheme.Color.accent : MacTheme.Color.secondaryLabel
        breathe(next.tone == .working)
        button.superview?.isHidden = next.action == nil
        if let action = next.action { button.title = action.title }
        button.bezelColor = MacTheme.Color.accent
        bar.isHidden = next.progress == nil
        if let progress = next.progress { bar.doubleValue = progress }
        guard last?.facts != next.facts else { return }
        facts.isHidden = next.facts.isEmpty
        facts.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for fact in next.facts { facts.addArrangedSubview(Self.line(fact)) }
    }

    /// The glyph breathes while something is under way, on the render server alone.
    private func breathe(_ on: Bool) {
        glyph.layer?.removeAnimation(forKey: "breathe")
        guard on, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        breath.fromValue = 1
        breath.toValue = 0.35
        breath.duration = 0.9
        breath.autoreverses = true
        breath.repeatCount = .infinity
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.isRemovedOnCompletion = false
        glyph.layer?.add(breath, forKey: "breathe")
    }

    private static func line(_ fact: YourModelPage.Fact) -> NSView {
        let glyph = NSImageView(image: NSImage(systemSymbolName: symbol(fact.kind), accessibilityDescription: nil) ?? NSImage())
        glyph.contentTintColor = MacTheme.Color.accent
        glyph.symbolConfiguration = .init(textStyle: .callout)
        glyph.widthAnchor.constraint(equalToConstant: 22).isActive = true
        let words = NSTextField(wrappingLabelWithString: fact.text)
        words.font = MacTheme.Ramp.font(.panelLabel)
        words.textColor = MacTheme.Color.label
        words.isSelectable = false
        words.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        words.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [glyph, words])
        row.spacing = MacTheme.Spacing.s
        row.alignment = .centerY
        row.distribution = .fill
        return row
    }

    private static func symbol(_ kind: YourModelPage.Fact.Kind) -> String {
        switch kind {
        case .free: "tag.fill"
        case .stays: "lock.fill"
        case .offline: "airplane"
        case .rests: "moon.fill"
        case .size: "arrow.down.circle.fill"
        case .removable: "trash.fill"
        }
    }

    @objc private func pressed() {
        guard let action = page?.action?.kind else { return }
        onPress?(action)
    }
}

/// What the model does, on a real turn: the commands an agent ran fold into what a person reads. A light runs
/// down the commands while the model reads them, and they gather into the telling when it lands. Everything that
/// moves is a transform or an opacity handed to the render server whole, so the main thread draws no frame of it.
@MainActor
final class YourModelShowView: NSView {
    var onAgain: (() -> Void)?
    private let lines: [NSTextField]
    private let log = FillingStack()
    private let told = FillingStack()
    private let title = NSTextField(wrappingLabelWithString: "")
    private let now = NSTextField(wrappingLabelWithString: "")
    private let caption = MacDialogs.detailLabel("", wraps: true)
    private let again = NSButton(title: YourModelPageWords.tellAgain, target: nil, action: nil)
    private var show: YourModelShow?

    private static let rest: Float = 0.7
    private static let padding: CGFloat = 16

    init() {
        lines = YourModelShow.lines.map { line in
            let label = NSTextField(labelWithString: line.text)
            label.font = MacTheme.Font.mono(11.5)
            label.textColor = MacTheme.Color.secondaryLabel
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.wantsLayer = true
            label.alphaValue = CGFloat(Self.rest)
            label.setAccessibilityElement(false)
            return label
        }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        log.spacing = 4
        log.addArrangedSubview(MacDialogs.detailLabel(YourModelPageWords.showBefore))
        lines.forEach(log.addArrangedSubview)
        title.font = MacTheme.Ramp.font(.panelTitle)
        now.font = MacTheme.Ramp.font(.cardBody)
        for label in [title, now] {
            label.textColor = MacTheme.Color.label
            label.isSelectable = false
        }
        told.spacing = 3
        told.wantsLayer = true
        told.addArrangedSubview(title)
        told.addArrangedSubview(now)
        let rule = NSBox()
        rule.boxType = .separator
        again.bezelStyle = .rounded
        again.target = self
        again.action = #selector(tellAgain)
        again.setContentHuggingPriority(.required, for: .horizontal)
        caption.setContentHuggingPriority(.init(1), for: .horizontal)
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let foot = NSStackView(views: [caption, again])
        foot.alignment = .centerY
        foot.distribution = .fill
        let column = FillingStack()
        column.spacing = MacTheme.Spacing.m
        for view in [log, rule, told, foot] { column.addArrangedSubview(view) }
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: Self.padding),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.padding),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.padding),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.padding),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = MacTheme.Color.canvasRaised.cgColor
        layer?.cornerRadius = MacTheme.Radius.card
        layer?.cornerCurve = .continuous
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, show?.stage == .reading { read() }
    }

    func draw(_ next: YourModelShow) {
        let last = show
        show = next
        caption.stringValue = Self.caption(next)
        again.isHidden = next.stage == .example || next.stage == .reading
        guard next.stage != .reading else { return read() }
        title.stringValue = NeuralGistWords.mark + " " + next.title
        now.stringValue = next.now
        lines.forEach { $0.layer?.removeAllAnimations() }
        told.layer?.removeAllAnimations()
        told.alphaValue = 1
        guard last?.stage == .reading, next.stage == .told, window != nil,
            !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        else { return }
        layoutSubtreeIfNeeded()
        gather()
    }

    /// The light that runs down the lines.
    private func read() {
        told.alphaValue = 0.2
        guard window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let start = CACurrentMediaTime()
        for (index, line) in lines.enumerated() {
            let light = CAKeyframeAnimation(keyPath: "opacity")
            light.preferredFrameRateRange = MidgarFrameRate.drift.range()
            light.values = [0.3, 1, 0.3, 0.3]
            light.keyTimes = [0, 0.22, 0.6, 1]
            light.duration = 1.17
            light.repeatCount = .infinity
            light.beginTime = start + Double(index) * 0.13
            light.fillMode = .backwards
            light.isRemovedOnCompletion = false
            line.layer?.add(light, forKey: "light")
        }
    }

    /// The lines gather into the telling and come back to rest.
    private func gather() {
        let start = CACurrentMediaTime()
        for (index, line) in lines.enumerated() {
            let fall = CAKeyframeAnimation(keyPath: "transform.translation.y")
            fall.values = [0, -(line.frame.midY + 20), 0]
            fall.keyTimes = [0, 0.55, 1]
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [0.9, 0, 0, Self.rest]
            fade.keyTimes = [0, 0.5, 0.7, 1]
            let both = CAAnimationGroup()
            both.preferredFrameRateRange = MidgarFrameRate.motion.range()
            both.animations = [fall, fade]
            both.duration = 0.9
            both.beginTime = start + Double(lines.count - 1 - index) * 0.03
            both.fillMode = .backwards
            both.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            line.layer?.add(both, forKey: "gather")
        }
        let rise = CASpringAnimation(keyPath: "transform.translation.y")
        rise.preferredFrameRateRange = MidgarFrameRate.motion.range()
        rise.fromValue = 14
        rise.toValue = 0
        rise.damping = 16
        rise.stiffness = 220
        rise.duration = rise.settlingDuration
        let light = CABasicAnimation(keyPath: "opacity")
        light.preferredFrameRateRange = MidgarFrameRate.motion.range()
        light.fromValue = 0
        light.toValue = 1
        light.duration = 0.3
        for (key, animation) in [("rise", rise as CAAnimation), ("light", light)] {
            animation.beginTime = start + 0.32
            animation.fillMode = .backwards
            told.layer?.add(animation, forKey: key)
        }
    }

    private static func caption(_ show: YourModelShow) -> String {
        switch show.stage {
        case .example: YourModelPageWords.showExample
        case .reading: YourModelPageWords.showReading
        case .told: show.took ?? ""
        case .failed: YourModelPageWords.showFailed
        }
    }

    @objc private func tellAgain() { onAgain?() }
}
