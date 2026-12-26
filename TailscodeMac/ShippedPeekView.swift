import AppKit
import MidgarCore
import TailscodeCore

/// What shipped that says the words in the filter, shown under the box while it is typed in: the
/// commits open out once the typing pauses, the person's model reads them once it settles, with a
/// sparkle that twinkles and a border that breathes while it does, and its pick rises into first
/// place with its sentence. A card of its own between the box and the list, so the table keeps
/// reloading only what moved and the card comes and goes without touching a row of it.
final class ShippedPeekView: NSView {
    static let shownRows = 3

    private let ground = NSView()
    private let title = NSTextField(labelWithString: "")
    private let spark = NSImageView()
    private let note = NSTextField(labelWithString: "")
    private let rows = NSStackView()
    private let foot = NSStackView()
    private let more = NSButton(title: "", target: nil, action: nil)
    private let offer = SidebarShippedOfferCell()
    private var height: NSLayoutConstraint!
    private var drawn: ShippedLive.Face?
    private var drawnRows: [String] = []
    private var shown = false

    var onOpen: ((String, String) -> Void)?
    var onMore: (() -> Void)?
    var onOffer: ((Bool) -> Void)?
    var onInvite: ((Bool) -> Void)?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = true
        alphaValue = 0
        ground.wantsLayer = true
        ground.layer?.cornerRadius = MacTheme.Radius.card
        ground.layer?.borderWidth = 1
        ground.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ground)

        title.textColor = MacTheme.Color.secondaryLabel
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        spark.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        spark.contentTintColor = MacTheme.Color.mark
        spark.setContentHuggingPriority(.required, for: .horizontal)
        note.lineBreakMode = .byTruncatingHead
        note.alignment = .right
        note.textColor = MacTheme.Color.mark
        note.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let gap = NSView()
        gap.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let head = NSStackView(views: [title, gap, spark, note])
        head.orientation = .horizontal
        head.spacing = 5
        head.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)

        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 0

        more.bezelStyle = .inline
        more.isBordered = false
        more.alignment = .left
        more.contentTintColor = MacTheme.Color.secondaryLabel
        more.target = self
        more.action = #selector(moreClicked)
        offer.isHidden = true
        foot.orientation = .vertical
        foot.alignment = .leading
        foot.spacing = 2
        foot.addArrangedSubview(offer)
        foot.addArrangedSubview(more)
        foot.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 2)

        let column = NSStackView(views: [head, rows, foot])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 2
        column.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(column)
        for view in [head, rows, foot] {
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        offer.widthAnchor.constraint(equalTo: foot.widthAnchor, constant: -4).isActive = true

        height = heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            height,
            ground.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MacTheme.Spacing.s),
            ground.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MacTheme.Spacing.s),
            ground.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            column.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: 4),
            column.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -4),
            column.topAnchor.constraint(equalTo: ground.topAnchor, constant: 8),
            column.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -4),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(ShippedWords.section)
        paint()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var isShown: Bool { shown }

    /// What the card says, for a check: the heading, who reads, the rows and the foot.
    var said: [String] {
        guard shown else { return [] }
        var words = [title.stringValue]
        if !note.isHidden { words.append(note.stringValue) }
        for case let row as ShippedPeekRow in rows.arrangedSubviews {
            let said = row.cell.said
            words.append(said.title)
            if let why = said.why { words.append(why) }
        }
        if !offer.isHidden { words.append(contentsOf: offer.said) }
        words.append(more.title)
        return words
    }

    func hide() {
        drawn = nil
        drawnRows = []
        guard shown else { return }
        shown = false
        stopReading()
        animate(to: 0, alpha: 0)
    }

    func show(_ face: ShippedLive.Face, namesServer: Bool) {
        guard face.shows, let board = face.board else { return hide() }
        guard face != drawn else { return }
        let before = drawn
        drawn = face
        let shownRows = Array(face.rows.prefix(Self.shownRows))
        title.stringValue = ShippedWords.header(
            count: shownRows.count, total: shownRows.count, closest: board.closest
        ).uppercased()
        title.font = MacTheme.Ramp.font(.sectionLabel)
        note.font = MacTheme.Ramp.font(.panelFootnote)
        note.stringValue = face.note ?? ""
        note.isHidden = face.note == nil
        spark.isHidden = face.note == nil
        note.toolTip = face.note
        let ids = shownRows.map { $0.id + ($0.why ?? "") }
        if ids != drawnRows {
            let rose = face.isRanked && before?.isRanked != true && before?.query == face.query
            drawRows(shownRows, namesServer: namesServer, rose: rose)
            drawnRows = ids
        }
        drawFoot(face, more: board.total - shownRows.count)
        if face.isReading { startReading() } else { stopReading() }
        layoutSubtreeIfNeeded()
        let wanted = ceil(ground.fittingSize.height) + 8
        if !shown {
            shown = true
            animate(to: wanted, alpha: 1)
        } else if abs(height.constant - wanted) > 0.5 {
            animate(to: wanted, alpha: 1)
        }
    }

    private func drawRows(_ shown: [ShippedSearch.Row], namesServer: Bool, rose: Bool) {
        for view in rows.arrangedSubviews {
            rows.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let width = max(120, bounds.width - MacTheme.Spacing.s * 2 - 8)
        for (place, result) in shown.enumerated() {
            let row = ShippedPeekRow()
            row.cell.configure(with: result, namesServer: namesServer, width: width - 8)
            let profileID = result.profileID
            let sessionID = result.sessionID
            row.onPress = { [weak self] in self?.onOpen?(profileID, sessionID) }
            rows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true
            if rose { row.arrive(rising: place == 0) }
        }
    }

    private func drawFoot(_ face: ShippedLive.Face, more count: Int) {
        if let candidate = face.offer {
            offer.isHidden = false
            offer.configure(text: ShippedWords.offer(candidate)) { [weak self] yes in self?.onOffer?(yes) }
        } else if face.invites {
            offer.isHidden = false
            offer.configure(
                text: ShippedWords.invite, action: ShippedWords.inviteAction, hint: ShippedWords.inviteHint
            ) { [weak self] yes in self?.onInvite?(yes) }
        } else {
            offer.isHidden = true
        }
        more.title = ShippedWords.more(count)
        more.font = MacTheme.Ramp.font(.panelFootnote)
    }

    private func animate(to target: CGFloat, alpha: CGFloat) {
        guard ActivityPulse.motionAllowed else {
            height.constant = target
            alphaValue = alpha
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            context.allowsImplicitAnimation = true
            height.animator().constant = target
            animator().alphaValue = alpha
            superview?.layoutSubtreeIfNeeded()
        }
    }

    /// While a model reads: the sparkle twinkles, the line beside it shimmers and the card's
    /// border breathes, so the wait reads as work under way rather than a stall.
    private func startReading() {
        spark.addSymbolEffect(.variableColor.iterative, options: .repeating)
        guard ActivityPulse.motionAllowed, ground.layer?.animation(forKey: "breathe") == nil else { return }
        let breathe = CABasicAnimation(keyPath: "borderColor")
        breathe.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            breathe.fromValue = MacTheme.Color.mark.withAlphaComponent(0.22).cgColor
            breathe.toValue = MacTheme.Color.mark.withAlphaComponent(0.75).cgColor
        }
        breathe.duration = 1.1
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        ground.layer?.add(breathe, forKey: "breathe")
        note.wantsLayer = true
        let shimmer = CABasicAnimation(keyPath: "opacity")
        shimmer.preferredFrameRateRange = MidgarFrameRate.ambient.range()
        shimmer.fromValue = 0.5
        shimmer.toValue = 1
        shimmer.duration = 1.1
        shimmer.autoreverses = true
        shimmer.repeatCount = .infinity
        note.layer?.add(shimmer, forKey: "shimmer")
    }

    private func stopReading() {
        spark.removeAllSymbolEffects()
        ground.layer?.removeAnimation(forKey: "breathe")
        note.layer?.removeAnimation(forKey: "shimmer")
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ground.layer?.backgroundColor = MacTheme.Color.mark.withAlphaComponent(0.05).cgColor
            ground.layer?.borderColor = MacTheme.Color.mark.withAlphaComponent(0.22).cgColor
        }
    }

    @objc private func moreClicked() { onMore?() }

    /// Presses a row, for a check.
    func press(_ index: Int) {
        guard rows.arrangedSubviews.indices.contains(index) else { return }
        (rows.arrangedSubviews[index] as? ShippedPeekRow)?.onPress?()
    }
}

/// One commit in the card: the sidebar's own Shipped row with a ground under the pointer, opened
/// by a click.
final class ShippedPeekRow: NSView {
    let cell = SidebarShippedCell()
    var onPress: (() -> Void)?
    private var tracking: NSTrackingArea?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = MacTheme.Radius.control
        translatesAutoresizingMaskIntoConstraints = false
        cell.translatesAutoresizingMaskIntoConstraints = false
        addSubview(cell)
        NSLayoutConstraint.activate([
            cell.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            cell.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            cell.topAnchor.constraint(equalTo: topAnchor),
            cell.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { light(true) }
    override func mouseExited(with event: NSEvent) { light(false) }
    override func mouseUp(with event: NSEvent) {
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onPress?()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }

    private func light(_ on: Bool) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = on ? MacTheme.Color.mark.withAlphaComponent(0.08).cgColor : nil
        }
    }

    /// The model's pick rising into first place, and the rows it passed settling below it.
    func arrive(rising: Bool) {
        guard ActivityPulse.motionAllowed, let layer else { return }
        let move = CABasicAnimation(keyPath: "transform.translation.y")
        move.fromValue = rising ? 18 : -10
        move.toValue = 0
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = rising ? 0 : 0.4
        fade.toValue = 1
        let group = CAAnimationGroup()
        group.preferredFrameRateRange = MidgarFrameRate.motion.range()
        group.animations = [move, fade]
        group.duration = 0.36
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
        layer.add(group, forKey: "arrive")
    }
}
