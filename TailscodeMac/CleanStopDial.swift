import AppKit
import TailscodeCore

/// Clean's five stops as one capsule a thumb slides along, as on the iPhone: each stop wears its
/// symbol, its name and how much of the preview reply it keeps. A click picks a stop, a drag moves
/// the thumb under the pointer with a notch at each stop and springs onto the nearest on release,
/// and the arrow keys step it. `onMove` hears every stop passed; `onSettle` the one it rests on.
@MainActor
final class CleanStopDial: NSView {
    private(set) var level: CleanLevel = .edited
    var onMove: ((CleanLevel) -> Void)?
    var onSettle: ((CleanLevel) -> Void)?
    private let track = CALayer()
    private let thumb = CALayer()
    private var symbols: [NSImageView] = []
    private var names: [NSTextField] = []
    private var shares: [NSTextField] = []
    private var dragX: CGFloat?
    private static let trackHeight: CGFloat = 46

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(track)
        layer?.addSublayer(thumb)
        thumb.shadowOpacity = 0.3
        thumb.shadowRadius = 8
        thumb.shadowOffset = CGSize(width: 0, height: -3)
        for level in CleanLevel.allCases {
            let symbol = NSImageView()
            symbol.image = NSImage(systemSymbolName: level.symbol, accessibilityDescription: nil)
            symbol.symbolConfiguration = .init(pointSize: 16, weight: .medium)
            symbol.imageAlignment = .alignCenter
            let name = NSTextField(labelWithString: level.title)
            name.alignment = .center
            name.font = .systemFont(ofSize: 11.5)
            name.lineBreakMode = .byTruncatingTail
            let share = NSTextField(labelWithString: "")
            share.alignment = .center
            share.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
            [symbol, name, share].forEach(addSubview)
            symbols.append(symbol)
            names.append(name)
            shares.append(share)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(CleanSetting.title)
        takesKeyboard()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Self.trackHeight + 40) }

    func show(_ level: CleanLevel, names given: [CleanLevel: String], shares kept: [CleanLevel: Double], animated: Bool) {
        self.level = level
        for (index, stop) in CleanLevel.allCases.enumerated() {
            names[index].stringValue = given[stop] ?? stop.title
            shares[index].stringValue = kept[stop].map { "\(Int(($0 * 100).rounded()))%" } ?? ""
        }
        setAccessibilityValue([given[level] ?? level.title, level.caption].joined(separator: ", "))
        restyle()
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.28)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.1))
        placeThumb()
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = CGRect(x: 0, y: 0, width: bounds.width, height: Self.trackHeight)
        track.cornerRadius = Self.trackHeight / 2
        let slot = bounds.width / CGFloat(symbols.count)
        for index in symbols.indices {
            let x = slot * CGFloat(index)
            symbols[index].frame = NSRect(x: x, y: 0, width: slot, height: Self.trackHeight)
            names[index].frame = NSRect(x: x + 2, y: Self.trackHeight + 6, width: slot - 4, height: 16)
            shares[index].frame = NSRect(x: x, y: Self.trackHeight + 22, width: slot, height: 16)
        }
        placeThumb()
        CATransaction.commit()
    }

    override func updateLayer() {
        super.updateLayer()
        restyle()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    private func placeThumb() {
        let slot = bounds.width / CGFloat(max(symbols.count, 1))
        let inset: CGFloat = 4
        let center = dragX ?? slot * (CGFloat(level.rawValue) + 0.5)
        let x = min(max(center - slot / 2, 0), bounds.width - slot)
        thumb.frame = CGRect(x: x + inset, y: inset, width: slot - inset * 2, height: Self.trackHeight - inset * 2)
        thumb.cornerRadius = thumb.frame.height / 2
    }

    private func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.backgroundColor = MacTheme.Color.label.withAlphaComponent(0.07).cgColor
            thumb.backgroundColor = MacTheme.Color.accent.cgColor
            thumb.shadowColor = MacTheme.Color.accent.cgColor
        }
        for (index, stop) in CleanLevel.allCases.enumerated() {
            let chosen = stop == level
            symbols[index].contentTintColor = chosen ? MacTheme.Color.onAccent : MacTheme.Color.secondaryLabel
            names[index].textColor = chosen ? MacTheme.Color.label : MacTheme.Color.secondaryLabel
            names[index].font = .systemFont(ofSize: 11.5, weight: chosen ? .semibold : .regular)
            shares[index].textColor = chosen ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
        }
    }

    private func level(at x: CGFloat) -> CleanLevel {
        let slot = bounds.width / CGFloat(symbols.count)
        return CleanLevel(rawValue: min(max(Int(x / slot), 0), symbols.count - 1)) ?? .edited
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        drag(to: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseDragged(with event: NSEvent) {
        drag(to: convert(event.locationInWindow, from: nil).x)
    }

    override func mouseUp(with event: NSEvent) {
        dragX = nil
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.28)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1.1))
        placeThumb()
        CATransaction.commit()
        onSettle?(level)
    }

    private func drag(to x: CGFloat) {
        dragX = min(max(x, 0), bounds.width)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placeThumb()
        CATransaction.commit()
        let next = level(at: x)
        guard next != level else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        level = next
        restyle()
        onMove?(next)
    }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow?: step(-1)
        case .rightArrow?: step(1)
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityPerformIncrement() -> Bool {
        step(1)
        return true
    }

    override func accessibilityPerformDecrement() -> Bool {
        step(-1)
        return true
    }

    private func step(_ by: Int) {
        guard let next = CleanLevel(rawValue: level.rawValue + by) else { return }
        level = next
        restyle()
        onMove?(next)
        onSettle?(next)
    }
}

/// What a stop leaves of a reply to read: the share it cuts large, the words and reading time
/// before and after beside it, and a bar whose filled part is what is left.
@MainActor
final class CleanMeterView: NSView {
    private let cut = NSTextField(labelWithString: "")
    private let words = NSTextField(labelWithString: "")
    private let time = NSTextField(labelWithString: "")
    private let track = CALayer()
    private let fill = CALayer()
    private var kept: CGFloat = 1

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        cut.font = .monospacedDigitSystemFont(ofSize: 28, weight: .bold)
        words.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        time.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        time.textColor = MacTheme.Color.secondaryLabel
        let column = NSStackView(views: [words, time])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 1
        let row = NSStackView(views: [cut, column])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        layer?.addSublayer(track)
        track.addSublayer(fill)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    func show(before: Int, after: Int, animated: Bool) {
        let share = before == 0 ? 1 : min(1, Double(after) / Double(before))
        let percent = Int(((1 - share) * 100).rounded())
        cut.stringValue = percent == 0 ? "0%" : "\u{2212}\(percent)%"
        cut.textColor = percent == 0 ? MacTheme.Color.tertiaryLabel : MacTheme.Color.accent
        let number = NumberFormatter.localizedString(from: NSNumber(value: after), number: .decimal)
        let whole = NumberFormatter.localizedString(from: NSNumber(value: before), number: .decimal)
        words.stringValue = after == before
            ? Localized.text("%@ words", whole) : Localized.text("%@ of %@ words", number, whole)
        time.stringValue = after == before
            ? Localized.text("%@ to read", CleanReceipt.duration(reading: before))
            : Localized.text(
                "%@ to read instead of %@", CleanReceipt.duration(reading: after),
                CleanReceipt.duration(reading: before))
        setAccessibilityLabel([cut.stringValue, words.stringValue, time.stringValue].joined(separator: ", "))
        kept = CGFloat(share)
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.35)
        placeFill()
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        placeFill()
        CATransaction.commit()
    }

    private func placeFill() {
        track.frame = CGRect(x: 0, y: bounds.height - 6, width: bounds.width, height: 6)
        track.cornerRadius = 3
        fill.frame = CGRect(x: 0, y: 0, width: max(6, bounds.width * kept), height: 6)
        fill.cornerRadius = 3
        effectiveAppearance.performAsCurrentDrawingAppearance {
            track.backgroundColor = MacTheme.Color.label.withAlphaComponent(0.08).cgColor
            fill.backgroundColor = (kept >= 0.999 ? MacTheme.Color.tertiaryLabel : MacTheme.Color.accent).cgColor
        }
    }
}
