import AppKit
import TailscodeCore

/// The line under the prompt box that says where the next prompt goes and how: vim mode,
/// destination, the model-and-effort dial, the command palette, attachments, and stop. The
/// CLI's status line, made clickable — every pill opens the surface that changes what it names.
@MainActor
final class PillsRow: NSView {
    struct MenuRow {
        let title: String
        let subtitle: String?
        let checked: Bool
        let handler: @MainActor () -> Void

        init(
            _ title: String, subtitle: String? = nil, checked: Bool = false,
            handler: @escaping @MainActor () -> Void = {}
        ) {
            self.title = title
            self.subtitle = subtitle
            self.checked = checked
            self.handler = handler
        }
    }

    /// A lane was pressed. Chat is the pane this row already sits in, so only the other two leave.
    var onLane: ((QuickAskLane) -> Void)?

    /// The dial was pressed: the composer opens the model-and-effort popover on it.
    var onDial: (() -> Void)?
    /// The pointer came onto the dial, a moment before a press could: what it opens is made ready.
    var onDialNear: (() -> Void)?
    /// The wheel turned over the closed dial, one notch: +1 hotter, -1 colder.
    var onDialStep: ((Int) -> Void)?
    /// The word the dial wears may be stale: the party's names or the naming setting changed.
    var onDialRestate: (() -> Void)?
    var commandRows: (() -> [MenuRow])?
    var attachRows: (() -> [MenuRow])?
    var onStop: (() -> Void)?
    /// The call's control was pressed: the pane starts the call, asks for the gateway's password, or
    /// says why it cannot.
    var onCall: (() -> Void)?

    /// The composer's lanes, worn as the segmented control a Mac walks modes with. On a desk each
    /// lane is a surface — chat is this pane, ask is the summoned question window, image is the
    /// Studio, video is the forge sheet — so a press is a door, and the selection springs back to
    /// chat because this row never stops being a conversation's. It is the first thing the row lets
    /// go of in a narrow pane, since the doors are also in the menu bar with keys of their own. The
    /// image lane is here exactly when a machine that can paint is known, and the row is redrawn
    /// whenever either store says that answer changed.
    private let laneControl = SegmentedChip()
    private var shownLanes = PillsRow.offeredLanes
    private var laneObservers: [NSObjectProtocol] = []
    private let vimBadge = NSTextField(labelWithString: "")
    private let vimBadgeWrap = CapsuleView()
    private let destinationLabel = DestinationLabel()
    private let dialPill = DialPill()
    private let commandPill: MenuPill
    private let attachButton: MenuPill
    private let stopButton: SymbolChip
    private let callChip = SymbolChip()

    init() {
        commandPill = MenuPill(text: "/")
        attachButton = MenuPill(symbol: "paperclip")
        stopButton = SymbolChip()
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        vimBadge.textColor = MacTheme.Color.onGlass
        vimBadge.translatesAutoresizingMaskIntoConstraints = false
        vimBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
        vimBadgeWrap.translatesAutoresizingMaskIntoConstraints = false
        vimBadgeWrap.addSubview(vimBadge)
        NSLayoutConstraint.activate([
            vimBadge.leadingAnchor.constraint(equalTo: vimBadgeWrap.leadingAnchor, constant: 6),
            vimBadge.trailingAnchor.constraint(
                equalTo: vimBadgeWrap.trailingAnchor, constant: -6),
            vimBadge.topAnchor.constraint(equalTo: vimBadgeWrap.topAnchor, constant: 2),
            vimBadge.bottomAnchor.constraint(equalTo: vimBadgeWrap.bottomAnchor, constant: -2),
        ])
        vimBadgeWrap.isHidden = true

        destinationLabel.textColor = MacTheme.Color.onGlassSecondary
        destinationLabel.translatesAutoresizingMaskIntoConstraints = false

        dialPill.onPress = { [weak self] in self?.onDial?() }
        dialPill.onNear = { [weak self] in self?.onDialNear?() }
        dialPill.onStep = { [weak self] delta in self?.onDialStep?(delta) }
        dialPill.onRestate = { [weak self] in self?.onDialRestate?() }
        dialPill.usage = Localized.text(
            "The model the next prompt runs on and how hard it thinks — scroll to step the effort")
        commandPill.rows = { [weak self] in self?.commandRows?() ?? [] }
        commandPill.toolTip = Localized.text("Slash commands")
        commandPill.setAccessibilityLabel(Localized.text("Slash commands"))

        attachButton.rows = { [weak self] in self?.attachRows?() ?? [] }
        attachButton.setAccessibilityLabel(Localized.text("Attach files"))
        attachButton.toolTip = Localized.text("Attach files or a pasted image, up to 8 MB each")

        stopButton.symbol = "stop.fill"
        stopButton.glyphTone = .danger
        stopButton.text = Localized.text("Stop")
        stopButton.setAccessibilityLabel(Localized.text("Stop the running turn"))
        stopButton.toolTip = Localized.text("Stop the running turn")
        stopButton.isHidden = true
        stopButton.target = self
        stopButton.action = #selector(stopTapped)

        callChip.symbol = VoiceCallEntryPoint.symbol
        callChip.isHidden = true
        callChip.target = self
        callChip.action = #selector(callTapped)
        callChip.setContentCompressionResistancePriority(.required, for: .horizontal)

        dialPill.setContentCompressionResistancePriority(.init(450), for: .horizontal)
        commandPill.setContentCompressionResistancePriority(.init(450), for: .horizontal)
        attachButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        stopButton.setContentCompressionResistancePriority(.required, for: .horizontal)

        laneControl.onSelect = { [weak self] index in self?.laneTapped(index) }
        laneControl.setContentCompressionResistancePriority(.required, for: .horizontal)
        refreshLanes()
        for name in [ForgeStore.didChange, ImageGenStore.didChange] {
            laneObservers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] _ in
                    MainThread.call { self?.refreshLanes() }
                })
        }

        let row = NSStackView(views: [
            vimBadgeWrap, destinationLabel, dialPill, commandPill,
            RowKit.spacer(),
            laneControl, callChip, attachButton, stopButton,
        ])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = MacTheme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        row.setClippingResistancePriority(.init(400), for: .horizontal)
        row.heightAnchor.constraint(
            greaterThanOrEqualToConstant: CGFloat(ChatChrome.chip(on: .pointer).height)
        ).isActive = true
        row.setVisibilityPriority(.init(700), for: laneControl)
        row.setVisibilityPriority(.init(760), for: callChip)
        row.setVisibilityPriority(.init(720), for: commandPill)
        row.setVisibilityPriority(.init(750), for: destinationLabel)
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(themeChanged), name: MacTheme.Chrome.didRepaint, object: nil)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        for observer in laneObservers { NotificationCenter.default.removeObserver(observer) }
    }

    /// Every font and every palette colour in this row is asked for again rather than remembered:
    /// a type-scale step changes what a role is worth, and a colour built under one theme answers
    /// that theme forever — a Stop button made before a theme change would keep the old red.
    func restyle() {
        vimBadge.font = MacTheme.Ramp.font(.badge)
        destinationLabel.font = MacTheme.Ramp.font(.panelFootnote)
        laneControl.restyle()
        for chip in [commandPill, attachButton, stopButton, callChip] { chip.restyle() }
        dialPill.restyle()
    }

    @objc private func themeChanged() {
        restyle()
    }

    /// The lanes this client draws. A picture is a lane wherever a machine can paint and a client
    /// has a surface to make one in, and the Mac has the Studio in both distributions: the machine
    /// is reached over the network and nothing else is asked, so the answer is the door's alone.
    static var offeredLanes: [QuickAskLane] {
        QuickAskLane.offered(imaging: ImageGenDoor.current().isOpen)
    }

    /// Redraws the segments for the lanes on offer now, wearing the machine's own line on the image
    /// segment when it has something to say about it, and leaves nothing selected — a lane is a door.
    private func refreshLanes() {
        let lanes = PillsRow.offeredLanes
        shownLanes = lanes
        let door = ImageGenDoor.current()
        laneControl.set(
            words: lanes.map(\.word),
            tips: lanes.map { $0 == .image ? (door.line ?? $0.spoken) : $0.spoken })
    }

    private func laneTapped(_ index: Int) {
        let lanes = shownLanes
        guard lanes.indices.contains(index) else { return }
        onLane?(lanes[index])
    }

    /// Alongside the badge the caret itself says which mode this is, so the badge carries the
    /// mode's color too: quiet in normal, accent in insert, warning in the visual modes.
    func setVim(_ mode: VimMode?) {
        guard let mode else {
            vimBadgeWrap.isHidden = true
            return
        }
        vimBadgeWrap.isHidden = false
        vimBadge.stringValue = mode.label
        let background: NSColor =
            switch mode {
            case .insert: MacTheme.Color.accent.withAlphaComponent(0.25)
            case .normal: MacTheme.Color.tertiaryLabel.withAlphaComponent(0.25)
            case .visual, .visualLine: MacTheme.Color.warning.withAlphaComponent(0.3)
            }
        vimBadgeWrap.layer?.backgroundColor = background.cgColor
    }

    /// The destination's readings from fullest to barest; the label wears the fullest one the row
    /// has room for, so a narrow pane drops the agent's name before it cuts the machine's.
    func setDestination(_ variants: [String]) {
        destinationLabel.variants = variants
        destinationLabel.toolTip = variants.first
    }

    /// The dial wears what the composer already knows — the model's word, the level a send would
    /// carry and its heat — and the family's hue on the dot; nil hands the dot back to the
    /// toolkit's own tint.
    func setFace(_ face: DialFace, modelTint: NSColor?) {
        dialPill.setFace(face, modelTint: modelTint)
    }

    /// The view a popover anchors to.
    var dialAnchor: NSView { dialPill }

    func setAttachShown(_ shown: Bool) {
        attachButton.isHidden = !shown
    }

    func setStopShown(_ shown: Bool) {
        stopButton.isHidden = !shown
    }

    /// The call's control, drawn only when the pane has an entry for it. A gateway that cannot take a
    /// call right now leaves the control dimmed and still pressable, because the press is what says
    /// why in words; a plainly disabled control would keep that reason from anyone not using
    /// VoiceOver.
    func setCall(_ entry: CallEntry?) {
        callChip.isHidden = entry == nil
        guard let entry else { return }
        callChip.alphaValue = entry.dimmed ? 0.45 : 1
        callChip.toolTip = entry.tooltip
        callChip.setAccessibilityLabel(entry.label)
    }

    /// A hidden pane's pill stops its rainbow; shown again, it picks the rhythm back up.
    func setParked(_ parked: Bool) {
        dialPill.setParked(parked)
    }

    func popUpCommandMenu() {
        commandPill.popUpMenu()
    }

    @objc private func stopTapped() {
        onStop?()
    }

    @objc private func callTapped() {
        onCall?()
    }
}

/// Where the next prompt goes, in the fullest reading that fits. It asks the row for the room of
/// its fullest reading, so the row compresses it rather than hugging whatever it last wore, and it
/// steps down a reading at a time as the room shrinks: a machine's name cut to an ellipsis is the
/// one thing this label exists to say, and an agent's name beside it is the part to lose first.
@MainActor
final class DestinationLabel: NSTextField {
    var variants: [String] = [] {
        didSet {
            resize()
            fit()
        }
    }

    /// The fullest reading is wanted below the priority at which the row lets its optional
    /// controls go, and the barest is held above it: the lane control and the command pill leave
    /// before the machine's name is cut.
    private lazy var wants: NSLayoutConstraint = {
        let constraint = widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
        constraint.priority = .init(300)
        constraint.isActive = true
        return constraint
    }()

    init() {
        super.init(frame: .zero)
        isEditable = false
        isSelectable = false
        isBordered = false
        isBezeled = false
        drawsBackground = false
        lineBreakMode = .byTruncatingMiddle
        setContentCompressionResistancePriority(.init(450), for: .horizontal)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let base = super.intrinsicContentSize
        guard let barest = variants.last else { return base }
        return NSSize(width: width(of: barest), height: base.height)
    }

    override var font: NSFont? {
        didSet { resize() }
    }

    private func resize() {
        wants.constant = variants.first.map(width(of:)) ?? 0
        invalidateIntrinsicContentSize()
    }

    override func layout() {
        super.layout()
        fit()
    }

    private func fit() {
        let room = bounds.width
        let chosen = variants.first { width(of: $0) <= room + 0.5 } ?? variants.last ?? ""
        if stringValue != chosen { stringValue = chosen }
    }

    private func width(of text: String) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: 0)]
        return ceil((text as NSString).size(withAttributes: attributes).width) + 4
    }
}

/// The one pill for model and effort: a tinted dot, the model's word, the effort word in its
/// tier's colour and the five-bar meter. A wheel over it steps the effort one notch per click,
/// because which machine and how hard are one decision and the second half of it should not
/// need a menu.
@MainActor
final class DialPill: ChipButton {
    /// Told as the button goes down, the way a menu opens: the tenth of a second a hand takes to
    /// let go of it is time the picker is already on screen.
    var onPress: (() -> Void)?
    var onNear: (() -> Void)?
    /// The party's names or the naming setting changed, so the face the host set may be stale.
    var onRestate: (() -> Void)?
    var onStep: ((Int) -> Void)?
    /// What the pill is for, said under what it is wearing. The face leads the tooltip because a
    /// long model name is the first thing a narrow pane cuts, and the tooltip is where it is read
    /// whole.
    var usage = "" {
        didSet { syncToolTip() }
    }

    private let dot = NSTextField(labelWithString: "●")
    private let modelLabel = NSTextField(labelWithString: "")
    private let separator = NSTextField(labelWithString: "·")
    private let effortWord = EffortWordView()
    private let meter = EffortMeterView()
    private let content = NSStackView()
    /// A spark on the pill while a server has news about a model no surface has shown yet
    /// (`ModelNews.hasUnseen`); opening the party shows it and puts the spark out.
    private let spark = NSView()
    private var face: DialFace?
    private var modelTint: NSColor?
    /// Wheel travel since the last notch. A precise trackpad reports in points and a notched
    /// mouse in lines, so the threshold is one line or eight points, whichever the device sends.
    private var travel: CGFloat = 0
    private static let notch: CGFloat = 8
    /// The power's rainbow travels along its word one stop every ninety milliseconds, on a timer
    /// over the main run loop rather than a chained dispatch, and it runs only while the pill wears
    /// the power, is in a window, and the desk has not asked for less motion.
    private var shimmer: Timer?
    private var shimmerPhase = 0
    private var isParked = false
    private static let shimmerStep: TimeInterval = 0.09

    init() {
        super.init(kind: .control)
        target = self
        action = #selector(pressed)
        sendAction(on: .leftMouseDown)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                owner: self, userInfo: nil))

        for label in [dot, modelLabel, separator] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            label.setContentHuggingPriority(.required, for: .horizontal)
        }
        modelLabel.setContentCompressionResistancePriority(.init(260), for: .horizontal)
        content.orientation = .horizontal
        content.alignment = .centerY
        content.spacing = 4
        content.setViews([dot, modelLabel, separator, effortWord, meter], in: .center)
        content.setCustomSpacing(0, after: effortWord)
        install(content: content, trailing: padding - EffortMeterView.glowInset)
        installSpark()
        NotificationCenter.default.addObserver(
            self, selector: #selector(motionPreferenceChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        restyle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func installSpark() {
        spark.wantsLayer = true
        spark.translatesAutoresizingMaskIntoConstraints = false
        spark.isHidden = true
        addSubview(spark)
        NSLayoutConstraint.activate([
            spark.widthAnchor.constraint(equalToConstant: 7),
            spark.heightAnchor.constraint(equalToConstant: 7),
            spark.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            spark.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(newsChanged), name: ModelNews.didChange, object: nil)
        for name in ModelPill.changes {
            NotificationCenter.default.addObserver(
                self, selector: #selector(wordsChanged), name: name, object: nil)
        }
        newsChanged()
    }

    @objc private func wordsChanged() {
        onRestate?()
    }

    @objc private func newsChanged() {
        spark.isHidden = !ModelNews.hasUnseen()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            spark.layer?.cornerRadius = 3.5
            spark.layer?.backgroundColor = MacTheme.Color.accent.cgColor
            spark.layer?.shadowColor = MacTheme.Color.accent.cgColor
            spark.layer?.shadowOpacity = 0.8
            spark.layer?.shadowRadius = 3
            spark.layer?.shadowOffset = .zero
        }
        spark.setAccessibilityElement(!spark.isHidden)
        spark.setAccessibilityLabel(Localized.text("A server has news about your models"))
    }

    /// A clock that ticks for a pill nobody can see is a clock for nothing: the shimmer follows
    /// the window in and out, and in and out of sight — a window in the Dock, closed away or
    /// covered by another one is still a window, and the rainbow went on turning in it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(
            self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(
                self, selector: #selector(sightChanged),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        syncShimmer()
    }

    @objc private func sightChanged() {
        syncShimmer()
    }

    func restyle() {
        newsChanged()
        let font = MacTheme.Ramp.font(ChatChrome.chipRole)
        for label in [dot, modelLabel, separator] { label.font = font }
        effortWord.font = font
        separator.textColor = MacTheme.Color.tertiaryLabel
        if let face { setFace(face, modelTint: modelTint) }
    }

    func setFace(_ face: DialFace, modelTint: NSColor?) {
        self.face = face
        self.modelTint = modelTint
        dot.textColor = modelTint ?? MacTheme.Color.secondaryLabel
        modelLabel.stringValue = face.modelWord
        modelLabel.textColor = MacTheme.Color.label
        separator.isHidden = !face.showsMeter
        effortWord.isHidden = !face.showsMeter
        meter.isHidden = !face.showsMeter
        setAccessibilityLabel(face.spoken)
        syncToolTip()
        guard let word = face.effortWord else {
            stopShimmer()
            invalidateIntrinsicContentSize()
            return
        }
        effortWord.slot(face.slotWords.isEmpty ? [word] : face.slotWords)
        if face.isPower {
            shimmerPhase = 0
            effortWord.text = DialPill.rainbow(word, font: effortWord.font)
            meter.set(lit: face.heat, tint: nil, rainbow: true, cold: false, glow: 6)
        } else if face.isServer {
            effortWord.text = NSAttributedString(
                string: word,
                attributes: [
                    .font: effortWord.font, .foregroundColor: MacTheme.Color.tertiaryLabel,
                ])
            meter.set(lit: 0, tint: nil, rainbow: false, cold: true, glow: 0)
        } else {
            let tint = MacTheme.Color.modelEffort(word) ?? MacTheme.Color.secondaryLabel
            effortWord.text = NSAttributedString(
                string: word,
                attributes: [.font: effortWord.font, .foregroundColor: MacTheme.Color.label])
            meter.set(
                lit: face.heat, tint: tint, rainbow: false, cold: false,
                glow: EffortHeat.style(word).glow, ember: face.isEmber)
        }
        syncShimmer()
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    private func syncToolTip() {
        toolTip = [face?.spoken, usage].compactMap { $0 }.filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// Ultracode is a power, not a level, so its word takes no heat: it is set letter by letter
    /// from the shared rainbow, the same stops the aura travels, shifted by `phase` stops so the
    /// rainbow can move along the word without one glyph moving.
    static func rainbow(_ word: String, font: NSFont, phase: Int = 0) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let count = word.count
        for (index, letter) in word.enumerated() {
            text.append(
                NSAttributedString(
                    string: String(letter),
                    attributes: [
                        .font: font,
                        .foregroundColor: MacTheme.Color.modelRainbowLetter(
                            ((index + phase) % count + count) % count, of: count),
                    ]))
        }
        return text
    }

    static func rainbow(_ word: String, pointSize: CGFloat, phase: Int = 0) -> NSAttributedString {
        let text = NSMutableAttributedString()
        let count = word.count
        let attributes = EffortHeat.attributes(
            Ultracode.effortLevel, pointSize: pointSize, colour: MacTheme.Color.label)
        for (index, letter) in word.enumerated() {
            var lettered = attributes
            lettered[.foregroundColor] = MacTheme.Color.modelRainbowLetter(
                ((index + phase) % count + count) % count, of: count)
            text.append(NSAttributedString(string: String(letter), attributes: lettered))
        }
        return text
    }

    func setParked(_ parked: Bool) {
        guard parked != isParked else { return }
        isParked = parked
        syncShimmer()
    }

    /// Whether the rainbow's timer is running, for a selftest that proves a parked pane owns none.
    var isShimmering: Bool { shimmer != nil }

    private func syncShimmer() {
        guard !isParked, let face, face.isPower, let window,
            window.occlusionState.contains(.visible), EffortHeat.motionAllowed
        else {
            stopShimmer()
            return
        }
        guard shimmer == nil else { return }
        let timer = Timer(timeInterval: DialPill.shimmerStep, repeats: true) { [weak self] _ in
            MainThread.call { self?.shimmerTick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        shimmer = timer
    }

    private func stopShimmer() {
        shimmer?.invalidate()
        shimmer = nil
        if let face, face.isPower, let word = face.effortWord, shimmerPhase != 0 {
            shimmerPhase = 0
            effortWord.text = DialPill.rainbow(word, font: effortWord.font)
        }
    }

    /// The phase is read off the clock rather than counted, so a tick the run loop swallowed
    /// costs a step and not the rhythm; the string is rewritten only when the step changes.
    private func shimmerTick() {
        guard let face, face.isPower, let word = face.effortWord, !word.isEmpty else {
            stopShimmer()
            return
        }
        let phase = Int(Date.timeIntervalSinceReferenceDate / DialPill.shimmerStep) % word.count
        guard phase != shimmerPhase else { return }
        shimmerPhase = phase
        effortWord.text = DialPill.rainbow(word, font: effortWord.font, phase: phase)
    }

    @objc private func motionPreferenceChanged() {
        syncShimmer()
    }

    /// Up is hotter. The travel is accumulated rather than acted on per event, so a trackpad's
    /// stream of tiny deltas steps once per finger-width and a mouse's notches step once each,
    /// and a pill with no meter leaves the wheel to whatever is behind it.
    override func scrollWheel(with event: NSEvent) {
        guard face?.showsMeter == true else {
            super.scrollWheel(with: event)
            return
        }
        guard event.hasPreciseScrollingDeltas else {
            let delta = event.scrollingDeltaY
            if delta != 0 { onStep?(delta > 0 ? 1 : -1) }
            return
        }
        if event.phase == .began { travel = 0 }
        guard event.momentumPhase == [] else { return }
        travel += event.scrollingDeltaY
        while travel >= DialPill.notch {
            travel -= DialPill.notch
            onStep?(1)
        }
        while travel <= -DialPill.notch {
            travel += DialPill.notch
            onStep?(-1)
        }
    }

    @objc private func pressed() {
        onPress?()
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onNear?()
    }
}

/// How hot a level is set: the word's weight climbs with the tier, and from high up its bars
/// glow in the tier's own colour — so a tier is told by weight and light and not only by hue.
/// The word itself never glows, because a blur under type smears it. Anything the catalog does
/// not rank reads as low.
enum EffortHeat {
    struct Style {
        let weight: NSFont.Weight
        let glow: CGFloat
    }

    static func style(_ word: String) -> Style {
        if ModelDial.isPower(word) { return Style(weight: .heavy, glow: 6) }
        switch word.lowercased() {
        case "medium", "thinking": return Style(weight: .semibold, glow: 0)
        case "high": return Style(weight: .bold, glow: 2)
        case "xhigh": return Style(weight: .heavy, glow: 4)
        case "max": return Style(weight: .heavy, glow: 6)
        default: return Style(weight: .regular, glow: 0)
        }
    }

    /// The heaviest ink any word in a slot can wear, which is what the slot is measured with.
    static let widest = Style(weight: .heavy, glow: 0)

    static func attributes(
        _ word: String, pointSize: CGFloat, colour: NSColor
    ) -> [NSAttributedString.Key: Any] {
        attributes(style(word), pointSize: pointSize, colour: colour)
    }

    static func attributes(
        _ style: Style, pointSize: CGFloat, colour: NSColor
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: NSFont.monospacedSystemFont(ofSize: pointSize, weight: style.weight),
            .foregroundColor: colour,
        ]
    }

    static var motionAllowed: Bool {
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

/// The effort word's slot: as wide as the widest word the model's levels can put in it, measured
/// once per set of words in the heaviest ink any of them wears, and left-aligned in that width, so
/// the pill and everything right of it hold still while the wheel turns. It draws the string
/// itself rather than through a text field so the width is the string's own measure and not a
/// cell's guess at padding.
@MainActor
final class EffortWordView: NSView {
    var text = NSAttributedString() {
        didSet { needsDisplay = true }
    }

    var font: NSFont = MacTheme.Ramp.font(ChatChrome.chipRole) {
        didSet {
            guard font != oldValue else { return }
            measured = nil
            invalidateIntrinsicContentSize()
        }
    }

    private var words: [String] = []
    private var measured: NSSize?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func slot(_ words: [String]) {
        guard words != self.words else { return }
        self.words = words
        measured = nil
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: NSSize {
        let size = measured ?? measure()
        return NSSize(width: ceil(size.width), height: ceil(size.height))
    }

    private func measure() -> NSSize {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let sizes = words.map { NSAttributedString(string: $0, attributes: attributes).size() }
        let lineHeight = font.ascender - font.descender + font.leading
        let size = NSSize(
            width: sizes.map(\.width).max() ?? 0,
            height: max(lineHeight, sizes.map(\.height).max() ?? 0))
        measured = size
        return size
    }

    override func draw(_ dirtyRect: NSRect) {
        let size = text.size()
        let origin = NSPoint(x: 0, y: (bounds.height - size.height) / 2)
        text.draw(at: origin)
    }
}

/// The five bars every effort surface draws, as bars rather than glyphs so they take a tint
/// and keep their proportions at every type scale: rising left to right, lit bars in the tier's
/// colour under the tier's own glow, the rest a shadow of the label's ink, the power's each a
/// stop of the rainbow, the server's choice all cold, and a level under low one ember: its one
/// bar hollow, a stroke of the tier's colour around no fill, so minimal reads as less than one
/// bar against low's solid first.
@MainActor
final class EffortMeterView: NSView {
    static let glowInset: CGFloat = 4
    private static let verticalInset: CGFloat = 6
    private var lit = 0
    private var tint: NSColor?
    private var rainbow = false
    private var cold = false
    private var ember = false
    private var glow: CGFloat = 0
    private static let emberAlpha: CGFloat = 0.9
    private static let emberStroke: CGFloat = 1
    private let barWidth: CGFloat = 4
    private let gap: CGFloat = 2
    private static let heights: [CGFloat] = [6, 8, 10, 12, 14]

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        let scale = ChipScale.factor
        let bars = CGFloat(EffortMeter.bars)
        return NSSize(
            width: (bars * barWidth + (bars - 1) * gap) * scale + Self.glowInset * 2,
            height: (Self.heights.last ?? 14) * scale + Self.verticalInset * 2)
    }

    /// `glow` is the tier's own blur (`EffortHeat.style`), handed in with the tint rather than
    /// read back from the count, because a level the catalog does not rank lights bars by its
    /// position and not by a name. `ember` hollows every lit bar and drops its glow, which is
    /// how a level below low keeps its one bar without being mistaken for low's.
    func set(
        lit: Int, tint: NSColor?, rainbow: Bool, cold: Bool, glow: CGFloat, ember: Bool = false
    ) {
        self.lit = lit
        self.tint = tint
        self.rainbow = rainbow
        self.cold = cold
        self.ember = ember
        self.glow = ember ? 0 : (rainbow ? 6 : glow)
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = ChipScale.factor
        let width = barWidth * scale
        let step = (barWidth + gap) * scale
        let floor = Self.verticalInset
        let base = tint ?? MacTheme.Color.secondaryLabel
        let unlit = MacTheme.Color.label.withAlphaComponent(cold ? 0.14 : 0.18)
        for index in 0..<EffortMeter.bars {
            let height = Self.heights[min(index, Self.heights.count - 1)] * scale
            let rect = NSRect(
                x: Self.glowInset + CGFloat(index) * step, y: floor, width: width, height: height)
            let path = NSBezierPath(roundedRect: rect, xRadius: 1 * scale, yRadius: 1 * scale)
            guard index < lit else {
                unlit.setFill()
                path.fill()
                continue
            }
            let colour =
                rainbow ? MacTheme.Color.modelRainbowLetter(index, of: EffortMeter.bars) : base
            if ember {
                let inset = Self.emberStroke / 2
                let outline = NSBezierPath(
                    roundedRect: rect.insetBy(dx: inset, dy: inset),
                    xRadius: 1 * scale, yRadius: 1 * scale)
                outline.lineWidth = Self.emberStroke
                colour.withAlphaComponent(Self.emberAlpha).setStroke()
                outline.stroke()
                continue
            }
            NSGraphicsContext.saveGraphicsState()
            if glow > 0 {
                let shadow = NSShadow()
                shadow.shadowBlurRadius = glow
                shadow.shadowOffset = .zero
                shadow.shadowColor = colour.withAlphaComponent(0.55)
                shadow.set()
            }
            colour.setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }
}

/// A chip that pops a menu built fresh on every click, so the rows always describe the session
/// as it is now rather than as it was when the chip was made.
@MainActor
final class MenuPill: SymbolChip {
    var rows: (() -> [PillsRow.MenuRow])?

    init(text: String = "", symbol: String? = nil) {
        super.init(kind: .control)
        self.symbol = symbol
        self.text = text
        setAccessibilityLabel(text.isEmpty ? nil : text)
        target = self
        action = #selector(popUp)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func popUpMenu() {
        popUp()
    }

    @objc private func popUp() {
        let rows = rows?() ?? []
        guard !rows.isEmpty else { return }
        let menu = NSMenu()
        for row in rows {
            let item = ClosureMenuItem(title: row.title, handler: row.handler)
            if let subtitle = row.subtitle { item.subtitle = subtitle }
            item.state = row.checked ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }
}

/// A target-action shim so a menu built from data can hand a closure to AppKit.
@MainActor
final class ClosureMenuItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(title: String, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() {
        handler()
    }
}
