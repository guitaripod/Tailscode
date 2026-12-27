import AppKit
import MidgarCore
import TailscodeCore
import TailscodeMetal

/// The lake at the head of the page on the Mac. The pointer takes the sun along as it goes over the
/// water: the sky turns to that hour, the lights of the hour burn brighter, and what the hour held
/// is said under it. A press lets a drop fall.
final class JournalStageView: NSView {
    private static let settle: Duration = .milliseconds(900)
    private static let pillLine: CGFloat = 0.755
    private static let tickLine: CGFloat = 0.672

    private let lake: LakeView?
    private let still = NSImageView()
    private let time = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let pill: NSGlassEffectView
    private var pillPlace: NSLayoutConstraint?
    private var pillGoal: CGFloat = 0
    private var shown: CGFloat = 0
    private var ticks: [NSTextField] = []
    private var page: JournalPage?
    private var land: JournalLake?
    private var weather = JournalWeather.mist
    private var span: JournalSpan?
    private var hour: Int?
    private var sunAt: CGFloat = 0.5
    private var isGathering = false
    private var letGo: Task<Void, Never>?
    private var tracking: NSTrackingArea?

    /// How much of its top lies under the title bar.
    var barHeight: CGFloat = 0 { didSet { lake?.inset = barHeight } }
    /// Whether nobody can see it.
    var isUnseen = false { didSet { lake?.isUnseen = isUnseen } }

    init() {
        lake = LakeView.isSupported ? LakeView() : nil
        let words = NSStackView(views: [time, detail])
        words.orientation = .vertical
        words.alignment = .centerX
        words.spacing = 0
        words.translatesAutoresizingMaskIntoConstraints = false
        let room = NSView()
        room.addSubview(words)
        NSLayoutConstraint.activate([
            words.topAnchor.constraint(equalTo: room.topAnchor, constant: 6), words.bottomAnchor.constraint(equalTo: room.bottomAnchor, constant: -7),
            words.leadingAnchor.constraint(equalTo: room.leadingAnchor, constant: 18),
            words.trailingAnchor.constraint(equalTo: room.trailingAnchor, constant: -18),
        ])
        pill = MacTheme.glass(around: room, cornerRadius: 21)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        lake?.pinned(in: self)
        still.imageScaling = .scaleAxesIndependently
        still.isHidden = true
        still.pinned(in: self)
        for priority in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            still.setContentCompressionResistancePriority(.init(1), for: priority)
            still.setContentHuggingPriority(.init(1), for: priority)
        }
        time.textColor = MacTheme.Color.onGlass
        detail.textColor = MacTheme.Color.onGlassSecondary
        pill.alphaValue = 0
        pill.isHidden = true
        addSubview(pill)
        let place = pill.centerXAnchor.constraint(equalTo: leftAnchor)
        place.priority = MacTheme.Layout.belowWindowSize
        pillPlace = place
        NSLayoutConstraint.activate([
            place, pill.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 14),
            pill.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            NSLayoutConstraint(
                item: pill, attribute: .top, relatedBy: .equal, toItem: self, attribute: .bottom, multiplier: Self.pillLine, constant: 0),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(Localized.text("Hours"))
        dress()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// Whether the land under the sky is already this page's.
    func holds(_ reading: JournalReading) -> Bool { span == reading.span && page == reading.page }

    /// - Parameter drawn: the page's land, where it was drawn away from the interface's thread.
    func show(_ reading: JournalReading, drawn: JournalLake? = nil) {
        let isNew = span != reading.span
        if isNew || page != reading.page {
            span = reading.span
            page = reading.page
            land = drawn ?? reading.page.map(JournalLake.init) ?? JournalLake(waiting: reading.span)
        }
        isGathering = reading.phase == .gathering
        weather = JournalWeather(reading.phase, hasPage: reading.page != nil)
        if isNew {
            setTicks(reading.span)
            letGo?.cancel()
            hour = nil
            lake?.hold(nil)
        }
        if let land { lake?.show(land, of: reading.span, weather: weather) }
        rest()
    }

    /// Words landed on the page.
    func stroke() { lake?.stroke() }

    /// Goes out as the page is scrolled over it.
    func follow(offset: CGFloat) {
        guard bounds.height > 0 else { return }
        alphaValue = 1 - min(max(offset / bounds.height - 0.4, 0) / 0.38, 1)
    }

    func dress() {
        let ground = NSColor(cgColor: JournalLook.resolved(MacTheme.Color.windowGround, on: self))?.usingColorSpace(.sRGB) ?? .black
        let tone = PresenceRGB(red: ground.redComponent, green: ground.greenComponent, blue: ground.blueComponent)
        lake?.dress = LakeDress(ground: tone, isDark: effectiveAppearance.isDark)
        lake?.isStill = JournalLook.isStill
        time.font = .monospacedDigitSystemFont(ofSize: 13 * MacTheme.UIScale.factor, weight: .semibold)
        detail.font = .monospacedDigitSystemFont(ofSize: 11.5 * MacTheme.UIScale.factor, weight: .regular)
        ticks.forEach { $0.textColor = NSColor.white.withAlphaComponent(effectiveAppearance.isDark ? 0.62 : 0.86) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        dress()
    }

    /// The hours along the shore, or the days.
    private func setTicks(_ span: JournalSpan) {
        ticks.forEach { $0.removeFromSuperview() }
        let names: [String]
        if span.isWeek {
            names = span.days().map { JournalWords.weekday($0) }
        } else {
            let start = span.interval().start
            names = [3, 6, 9, 12, 15, 18, 21].map { start.addingTimeInterval(Double($0) * 3600).formatted(.dateTime.hour()) }
        }
        ticks = names.map { name in
            let label = NSTextField(labelWithString: name)
            label.font = .systemFont(ofSize: 10.5, weight: .semibold)
            let shade = NSShadow()
            shade.shadowColor = NSColor.black.withAlphaComponent(0.4)
            shade.shadowBlurRadius = 3
            label.shadow = shade
            label.setAccessibilityElement(false)
            addSubview(label, positioned: .below, relativeTo: pill)
            return label
        }
        dress()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        for (index, tick) in ticks.enumerated() {
            let size = tick.fittingSize
            let share = span?.isWeek == true ? (CGFloat(index) + 0.5) / CGFloat(ticks.count) : CGFloat(index + 1) / CGFloat(ticks.count + 1)
            tick.frame = NSRect(
                x: bounds.width * share - size.width / 2, y: bounds.height * Self.tickLine + 4, width: size.width, height: size.height)
        }
        movePill(animated: false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) { follow(event) }
    override func mouseDragged(with event: NSEvent) { follow(event) }
    override func mouseExited(with event: NSEvent) { release() }

    override func mouseDown(with event: NSEvent) {
        lake?.drop(at: convert(event.locationInWindow, from: nil))
        follow(event)
    }

    private func follow(_ event: NSEvent) {
        let at = convert(event.locationInWindow, from: nil)
        guard at.y > barHeight, page?.isQuiet == false else { return }
        letGo?.cancel()
        take(to: at.x / max(bounds.width, 1))
    }

    /// Puts the sun over an hour.
    private func take(to share: CGFloat) {
        guard let page, !page.hours.isEmpty else { return }
        let x = Double(min(max(share, 0), 1))
        lake?.hold(x)
        let next = JournalLake.hour(at: x, of: page.hours.count)
        let was = hour.map(page.stop)
        hour = next
        if page.stop(of: next) != was { say(at: next) }
        sunAt = CGFloat(x)
        movePill(animated: true)
    }

    /// Lets the sun go back to where the page put it, after a moment.
    private func release() {
        letGo?.cancel()
        letGo = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled, let self else { return }
            hour = nil
            lake?.hold(nil)
            rest()
        }
    }

    private func rest() {
        guard hour == nil else { return }
        sunAt = CGFloat(land?.rest ?? 0.5)
        detail.isHidden = page == nil
        if page == nil, let span, isGathering {
            time.stringValue = JournalWords.gathering(span)
            setAccessibilityValue(time.stringValue)
            sunAt = 0.5
            movePill(animated: false)
            return fade(pill, to: 1)
        }
        guard let page, !page.isQuiet else {
            setAccessibilityValue(page.map { JournalWords.land($0) })
            return fade(pill, to: 0)
        }
        say(at: JournalLake.hour(at: Double(sunAt), of: page.hours.count))
        movePill(animated: true)
    }

    private func say(at index: Int) {
        guard let page, page.hours.indices.contains(index) else { return }
        let words = JournalWords.hour(page, at: index)
        time.stringValue = words.time
        detail.stringValue = words.detail
        setAccessibilityValue(words.time + ", " + words.detail)
        fade(pill, to: 1)
    }

    /// Glass that is clear still bends what is behind it, so a pill with nothing to say is not there.
    private func fade(_ view: NSView, to alpha: CGFloat) {
        guard shown != alpha else { return }
        shown = alpha
        if alpha > 0 { view.isHidden = false }
        guard window != nil, !JournalLook.isStill else {
            view.alphaValue = alpha
            view.isHidden = alpha == 0
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.4
            view.animator().alphaValue = alpha
        } completionHandler: { [weak self, weak view] in
            MainThread.call { if let self, self.shown == 0 { view?.isHidden = true } }
        }
    }

    /// Where it is put at once it is put by the animator too: one still on its way would carry it on
    /// to the place it was sent before.
    private func movePill(animated: Bool) {
        guard let pillPlace, bounds.width > 0 else { return }
        pill.appearance = JournalLake.daylight(at: Double(sunAt), days: span?.dayCount ?? 1) < 0.3 ? NSAppearance(named: .darkAqua) : nil
        let next = bounds.width * sunAt
        guard abs(pillGoal - next) > 0.5 else { return }
        pillGoal = next
        guard window != nil else { return pillPlace.constant = next }
        let glides = animated && shown > 0 && !JournalLook.isStill
        NSAnimationContext.runAnimationGroup { context in
            context.duration = !glides ? 0 : hour == nil ? 0.5 : 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            pillPlace.animator().constant = next
        }
    }

    override func accessibilityPerformIncrement() -> Bool { stepHour(by: 1) }
    override func accessibilityPerformDecrement() -> Bool { stepHour(by: -1) }

    private func stepHour(by step: Int) -> Bool {
        guard let page, !page.hours.isEmpty else { return false }
        let count = page.stops
        let from = page.stop(of: hour ?? JournalLake.hour(at: Double(sunAt), of: page.hours.count))
        take(to: (CGFloat(min(max(from + step, 0), count - 1)) + 0.5) / CGFloat(count))
        return true
    }

    /// Puts a picture of the lake where the lake is, for a photograph of a window nobody sees:
    /// what a graphics card draws is not in a picture a view makes of itself.
    func sitForPicture(scale: CGFloat) {
        guard let land, bounds.width > 1 else { return }
        layoutSubtreeIfNeeded()
        let ground = NSColor(cgColor: JournalLook.resolved(MacTheme.Color.windowGround, on: self))?.usingColorSpace(.sRGB) ?? .black
        let tone = PresenceRGB(red: ground.redComponent, green: ground.greenComponent, blue: ground.blueComponent)
        guard
            let room = LakeDarkroom(
                width: bounds.width, height: bounds.height, scale: scale, inset: barHeight,
                dress: LakeDress(ground: tone, isDark: effectiveAppearance.isDark))
        else { return }
        let weather = weather
        var isSet = false
        let picture = room.picture(after: 9) { director, renderer, now in
            guard !isSet else { return }
            isSet = true
            renderer.show(land)
            director.show(land, isSame: false, at: now)
            director.weather(weather, at: now)
        }
        still.image = picture.map { NSImage(cgImage: $0, size: bounds.size) }
        still.isHidden = still.image == nil
    }
}
