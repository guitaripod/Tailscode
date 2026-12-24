import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

/// The ladder as one rail, cheapest rung at the top, the same view on the board, on a run and in the
/// composer: a mark on a line for every rung, its name with one figure or word at the far edge, and
/// what is worth knowing about it underneath. `DelegateRailRung` decides every word.
@MainActor
final class DelegateRailView: NSView {
    /// What pressing a rung offers, or nil while the ladder is only read.
    var choices: ((String) -> [DelegateRungChoice])?
    var onChoice: ((DelegateRungChoice.Kind, String) -> Void)?
    private let column = NSStackView()
    private var drawn: [DelegateRailRung] = []

    init(_ rungs: [DelegateRailRung] = []) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 0
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        show(rungs)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Draws the rungs again even when they are the ones on screen, for a new theme or type scale.
    func forget() { drawn = [] }

    func show(_ rungs: [DelegateRailRung]) {
        guard rungs != drawn else { return }
        let focused = column.arrangedSubviews.firstIndex { $0 === window?.firstResponder }
        drawn = rungs
        column.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, rung) in rungs.enumerated() {
            let row = DelegateRailRow(
                rung, isLast: index == rungs.count - 1, isPressable: choices != nil)
            row.onPress = { [weak self] row in self?.offer(rung.tier, from: row) }
            column.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        if let focused, let row = column.arrangedSubviews.element(at: focused) { window?.makeFirstResponder(row) }
    }

    private func offer(_ tier: String, from row: NSView) {
        guard let choices else { return }
        let menu = NSMenu()
        for choice in choices(tier) {
            let item = NSMenuItem(title: choice.title, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            item.state = choice.isChosen ? .on : .off
            item.representedObject = Picked(kind: choice.kind, tier: tier)
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: DelegateRailRow.wordsInset, y: row.isFlipped ? row.bounds.maxY : 0), in: row)
    }

    private struct Picked {
        let kind: DelegateRungChoice.Kind
        let tier: String
    }

    @objc private func picked(_ item: NSMenuItem) {
        guard let picked = item.representedObject as? Picked else { return }
        onChoice?(picked.kind, picked.tier)
    }
}

/// One rung of the rail. In the composer the whole of it opens the rung's menu, by a click, by Space
/// or Return with Full Keyboard Access on, and by a press from VoiceOver.
@MainActor
final class DelegateRailRow: NSView {
    fileprivate static let node: CGFloat = 24
    fileprivate static let wordsInset: CGFloat = 24 + MacTheme.Spacing.m

    var onPress: ((NSView) -> Void)?
    private let isPressable: Bool

    fileprivate init(_ rung: DelegateRailRung, isLast: Bool, isPressable: Bool) {
        self.isPressable = isPressable
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let name = RowKit.label(
            rung.title, font: MacTheme.Ramp.font(.rowTitleStrong),
            color: rung.isInRange ? MacTheme.Color.label : MacTheme.Color.secondaryLabel)
        name.setContentHuggingPriority(.defaultLow, for: .horizontal)
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var head: [NSView] = [name]
        if let trailing = rung.trailing {
            let label = RowKit.label(
                trailing.text, font: MacTheme.Ramp.font(trailing.isCode ? .rowStamp : .panelDetail), color: Self.ink(trailing.tone))
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            head.append(label)
        }
        if isPressable {
            let picker = NSImageView(
                image: NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil) ?? NSImage())
            picker.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            picker.contentTintColor = MacTheme.Color.tertiaryLabel
            picker.setContentHuggingPriority(.required, for: .horizontal)
            head.append(picker)
        }
        let headRow = NSStackView(views: head)
        headRow.orientation = .horizontal
        headRow.distribution = .fill
        headRow.alignment = .firstBaseline
        headRow.spacing = MacTheme.Spacing.s
        let lines = rung.lines.map { line in
            RowKit.wrapping(
                line.text, font: MacTheme.Ramp.font(line.isCode ? .code : .panelDetail),
                color: line.tone == .quiet && !rung.isInRange ? MacTheme.Color.tertiaryLabel : Self.ink(line.tone))
        }
        let words = NSStackView(views: [headRow] + lines)
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        words.translatesAutoresizingMaskIntoConstraints = false
        addSubview(words)
        for view in [headRow] + lines { view.widthAnchor.constraint(equalTo: words.widthAnchor).isActive = true }

        let mark = DelegateRailMark(rung)
        addSubview(mark)
        NSLayoutConstraint.activate([
            mark.topAnchor.constraint(equalTo: topAnchor),
            mark.leadingAnchor.constraint(equalTo: leadingAnchor),
            mark.widthAnchor.constraint(equalToConstant: Self.node),
            mark.heightAnchor.constraint(equalToConstant: Self.node),
            mark.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            words.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.wordsInset),
            words.trailingAnchor.constraint(equalTo: trailingAnchor),
            words.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: isLast ? 0 : -MacTheme.Spacing.m),
        ])
        words.setHuggingPriority(.defaultHigh, for: .vertical)
        let fits = heightAnchor.constraint(equalToConstant: 0)
        fits.priority = .fittingSizeCompression
        fits.isActive = true
        if !isLast {
            let joint = RowKit.Ground(frame: .zero)
            joint.fill = rung.isClimbed ? rung.tone.color.withAlphaComponent(0.6) : MacTheme.Color.separator
            addSubview(joint)
            NSLayoutConstraint.activate([
                joint.topAnchor.constraint(equalTo: mark.bottomAnchor),
                joint.bottomAnchor.constraint(equalTo: bottomAnchor),
                joint.centerXAnchor.constraint(equalTo: mark.centerXAnchor),
                joint.widthAnchor.constraint(equalToConstant: 2),
            ])
        }
        toolTip = rung.fullModel
        setAccessibilityElement(true)
        setAccessibilityRole(isPressable ? .popUpButton : .staticText)
        setAccessibilityLabel(rung.spoken)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    fileprivate static func ink(_ tone: ActivityTone) -> NSColor {
        tone == .quiet ? MacTheme.Color.secondaryLabel : tone.color
    }

    override func mouseDown(with event: NSEvent) {
        guard isPressable else { return super.mouseDown(with: event) }
        onPress?(self)
    }

    override var acceptsFirstResponder: Bool { isPressable && NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { acceptsFirstResponder }
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: MacTheme.Radius.control, yRadius: MacTheme.Radius.control).fill()
    }

    override func keyDown(with event: NSEvent) {
        guard isPressable, [49, 36, 76].contains(event.keyCode) else { return super.keyDown(with: event) }
        onPress?(self)
    }

    override func accessibilityPerformPress() -> Bool {
        guard isPressable else { return false }
        onPress?(self)
        return true
    }
}

extension DelegateRailRow: KeyAnswering {
    var answersPress: Bool { isPressable }
}

/// A rung's mark on the rail: its code while nothing has happened there, else what did.
@MainActor
private final class DelegateRailMark: NSView {
    private let rung: DelegateRailRung

    init(_ rung: DelegateRailRung) {
        self.rung = rung
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        guard let inner = inner() else { return }
        inner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(inner)
        NSLayoutConstraint.activate([
            inner.centerXAnchor.constraint(equalTo: centerXAnchor),
            inner.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var ink: NSColor {
        rung.isInRange ? DelegateRailRow.ink(rung.tone) : MacTheme.Color.tertiaryLabel
    }

    private func inner() -> NSView? {
        let symbol: String
        switch rung.mark {
        case .code:
            return RowKit.label(rung.tier, font: MacTheme.Ramp.font(.rowNote), color: ink)
        case .working:
            let badge = ActivityBadgeView(pointSize: 12)
            badge.show(.openWork, spoken: nil)
            return badge
        case .passed: symbol = "checkmark"
        case .failed: symbol = "xmark"
        case .held: symbol = "pause.fill"
        case .skipped: symbol = "forward.end"
        }
        let view = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        view.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 11, weight: .bold)
        view.contentTintColor = rung.mark == .passed ? MacTheme.Color.onAccent : ink
        return view
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(ovalIn: bounds.insetBy(dx: 0.75, dy: 0.75))
        if rung.mark == .passed {
            rung.tone.color.setFill()
            path.fill()
            return
        }
        if rung.mark != .code || rung.tone != .quiet {
            ink.withAlphaComponent(0.12).setFill()
            path.fill()
        }
        (rung.tone == .quiet || !rung.isInRange ? MacTheme.Color.separator : ink.withAlphaComponent(0.55)).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

/// The one thing that matters about a run right now, in a card tinted by what it means: why it
/// stopped with the verifier's own last lines, the rung waiting for you, the patch to review.
@MainActor
final class DelegateLeadCard: NSView {
    init(_ lead: DelegateRunReading.Lead) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let tint = lead.tone == .quiet ? MacTheme.Color.secondaryLabel : lead.tone.color
        let ground = RowKit.Ground(frame: .zero)
        ground.fill = tint.withAlphaComponent(0.08)
        ground.radius = MacTheme.Radius.card
        addSubview(ground)
        let bar = RowKit.Ground(frame: .zero)
        bar.fill = tint
        bar.radius = 1.5
        addSubview(bar)

        let title = RowKit.label(lead.title, font: MacTheme.Ramp.font(.cardTitle), color: MacTheme.Color.label)
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        var top: [NSView] = [title]
        if let caption = lead.caption {
            let label = RowKit.label(caption, font: MacTheme.Ramp.font(.rowMeta), color: MacTheme.Color.secondaryLabel)
            label.alignment = .right
            label.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
            label.setContentHuggingPriority(.defaultLow, for: .horizontal)
            top.append(label)
        }
        let topRow = NSStackView(views: top)
        topRow.orientation = .horizontal
        topRow.distribution = .fill
        topRow.alignment = .firstBaseline
        topRow.spacing = MacTheme.Spacing.m
        var views: [NSView] = [topRow]
        if let body = lead.body, !body.isEmpty {
            if lead.bodyIsOutput {
                let text = RowKit.wrapping(body, font: MacTheme.Ramp.font(.code), color: MacTheme.Color.label)
                let box = NSView()
                box.translatesAutoresizingMaskIntoConstraints = false
                RowKit.ground(behind: box, fill: MacTheme.Color.codeBackground, radius: MacTheme.Radius.control)
                box.addSubview(text)
                NSLayoutConstraint.activate([
                    text.topAnchor.constraint(equalTo: box.topAnchor, constant: MacTheme.Spacing.s),
                    text.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -MacTheme.Spacing.s),
                    text.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: MacTheme.Spacing.s),
                    text.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -MacTheme.Spacing.s),
                ])
                views.append(box)
            } else {
                views.append(RowKit.wrapping(body, font: MacTheme.Ramp.font(.cardBody), color: MacTheme.Color.secondaryLabel))
            }
        }
        let column = NSStackView(views: views)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        for view in views {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            ground.topAnchor.constraint(equalTo: topAnchor),
            ground.bottomAnchor.constraint(equalTo: bottomAnchor),
            ground.leadingAnchor.constraint(equalTo: leadingAnchor),
            ground.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.topAnchor.constraint(equalTo: topAnchor, constant: MacTheme.Spacing.s),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MacTheme.Spacing.s),
            bar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MacTheme.Spacing.xs),
            bar.widthAnchor.constraint(equalToConstant: 3),
            column.topAnchor.constraint(equalTo: topAnchor, constant: MacTheme.Spacing.m),
            column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MacTheme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: MacTheme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MacTheme.Spacing.m),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
