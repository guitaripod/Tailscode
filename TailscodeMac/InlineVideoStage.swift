import AVFoundation
import AVKit
import AppKit
import CodingAgentKit
import TailscodeCore

/// A named video playing where it stands in the transcript. The first frame a reply showed is a
/// player the moment it is pressed: the press toggles playback in the same turn rather than opening
/// the viewer, the transport answers a hand on it without waiting for the row to be rebuilt, and a
/// double press or the expand control hands the clip to the viewer at the place the tile reached.
///
/// The stage owns one `AVPlayer` and one `AVPlayerLayer`, never a player view: a row is a picture's
/// size, the controls are drawn here, and nothing in it is measured again while it plays — the
/// scrubber and the clock are layer and label updates on the player's own clock, so a moving clip
/// costs the transcript nothing it can feel.
@MainActor
final class InlineVideoStage: NSView {
    private static let frameWidth: CGFloat = 360
    private static let barHeight: CGFloat = 30
    private static let inset: CGFloat = 8
    private static let buttonSide: CGFloat = 22

    /// The tile that was pressed last: one clip plays at a time, as one song does.
    private static weak var live: InlineVideoStage?

    var onOpenFullSize: ((Double) -> Void)?
    var onShare: ((NSView) -> Void)?
    /// Takes the clip to the Studio. The place it stands at goes along, for a frame to be chosen near it.
    var onStudio: ((StudioErrand, Double?) -> Void)?

    private let ready: NamedMediaStore.Ready
    private let name: String
    private let key: String
    private let looping: Bool
    private let playerLayer = AVPlayerLayer()
    private let poster = NSImageView()
    private let mark = PlayMarkView()
    private let clockChip = NSTextField(labelWithString: "")
    private let clockPlate = GroundView(cornerRadius: 4, fill: NSColor.black.withAlphaComponent(0.6))
    private let bar = TransportBar()
    private let transport = GlyphButton()
    private let muteButton = GlyphButton()
    private let expandButton = GlyphButton()
    private let timeLabel = NSTextField(labelWithString: "")
    private let scrubber = ClipScrubber()
    private let spinner = NSProgressIndicator()
    private var player: AVPlayer?
    private var item: AVPlayerItem?
    private var looper: AVPlayerLooper?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var readyObservation: NSKeyValueObservation?
    private var scrollObserver: NSObjectProtocol?
    private var tracking: NSTrackingArea?
    private var hideWork: DispatchWorkItem?
    private var playing = false
    private var ended = false
    private var muted = false
    private var scrubbing = false
    private var hovering = false
    private var shownSecond = -1
    private var built = false

    init(ready: NamedMediaStore.Ready, reference: FileReference, name: String) {
        self.ready = ready
        self.name = name
        key = NamedMediaStore.key(reference)
        looping = MediaLoop.loops(duration: ready.duration)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = CGFloat(ChatChrome.Radius.control)
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.videoGravity = .resizeAspect
        playerLayer.opacity = 0
        layer?.addSublayer(playerLayer)
        build()
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(Localized.text("Video %@", name))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        teardown()
    }

    override var isFlipped: Bool { true }

    override var isOpaque: Bool { true }

    override var intrinsicContentSize: NSSize {
        NSSize(width: Self.frameWidth, height: (Self.frameWidth * 9 / 16).rounded())
    }

    private func build() {
        poster.imageScaling = .scaleProportionallyUpOrDown
        poster.translatesAutoresizingMaskIntoConstraints = false
        if let frame = ready.poster {
            poster.image = NSImage(cgImage: frame, size: NSSize(width: frame.width, height: frame.height))
        }
        addSubview(poster)
        NSLayoutConstraint.activate([
            poster.leadingAnchor.constraint(equalTo: leadingAnchor),
            poster.trailingAnchor.constraint(equalTo: trailingAnchor),
            poster.topAnchor.constraint(equalTo: topAnchor),
            poster.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        mark.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mark)

        clockChip.font = MacTheme.Ramp.font(.rowStamp)
        clockChip.textColor = .white
        clockChip.stringValue = MediaTileReading.progress(at: nil, of: ready.duration) ?? ""
        clockChip.isHidden = clockChip.stringValue.isEmpty
        clockChip.translatesAutoresizingMaskIntoConstraints = false
        clockPlate.translatesAutoresizingMaskIntoConstraints = false
        clockPlate.addSubview(clockChip)
        addSubview(clockPlate)
        NSLayoutConstraint.activate([
            clockChip.leadingAnchor.constraint(equalTo: clockPlate.leadingAnchor, constant: 5),
            clockChip.trailingAnchor.constraint(equalTo: clockPlate.trailingAnchor, constant: -5),
            clockChip.topAnchor.constraint(equalTo: clockPlate.topAnchor, constant: 1),
            clockChip.bottomAnchor.constraint(equalTo: clockPlate.bottomAnchor, constant: -1),
            clockPlate.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            clockPlate.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.inset),
            mark.centerXAnchor.constraint(equalTo: centerXAnchor),
            mark.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.isHidden = true
        addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        timeLabel.font = NSFont.monospacedDigitSystemFont(
            ofSize: MacTheme.Ramp.font(.rowStamp).pointSize, weight: .regular)
        timeLabel.textColor = .white
        timeLabel.alignment = .left
        timeLabel.stringValue = MediaTileReading.progress(at: 0, of: ready.duration) ?? ""

        transport.symbol = "play.fill"
        transport.label = Localized.text("Play %@", name)
        transport.onPress = { [weak self] in self?.toggle() }
        muteButton.symbol = "speaker.wave.2.fill"
        muteButton.label = Localized.text("Mute %@", name)
        muteButton.onPress = { [weak self] in self?.toggleMute() }
        expandButton.symbol = "arrow.up.left.and.arrow.down.right"
        expandButton.label = Localized.text("Open %@ full size", name)
        expandButton.onPress = { [weak self] in self?.openFullSize() }
        expandButton.toolTip = Localized.text("Open full size")
        muteButton.isHidden = true

        scrubber.onScrub = { [weak self] fraction, began in
            self?.scrub(to: fraction, began: began)
        }

        bar.onBackgroundPress = { [weak self] in self?.toggle() }
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
        for view in [transport, muteButton, timeLabel, scrubber, expandButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(view)
        }
        addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor),
            bar.heightAnchor.constraint(equalToConstant: Self.barHeight + 14),
            transport.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: Self.inset),
            transport.centerYAnchor.constraint(equalTo: bar.bottomAnchor, constant: -Self.barHeight / 2),
            transport.widthAnchor.constraint(equalToConstant: Self.buttonSide),
            transport.heightAnchor.constraint(equalToConstant: Self.buttonSide),
            muteButton.leadingAnchor.constraint(equalTo: transport.trailingAnchor, constant: 4),
            muteButton.centerYAnchor.constraint(equalTo: transport.centerYAnchor),
            muteButton.widthAnchor.constraint(equalToConstant: Self.buttonSide),
            muteButton.heightAnchor.constraint(equalToConstant: Self.buttonSide),
            timeLabel.leadingAnchor.constraint(equalTo: muteButton.trailingAnchor, constant: 6),
            timeLabel.centerYAnchor.constraint(equalTo: transport.centerYAnchor),
            timeLabel.widthAnchor.constraint(equalToConstant: 86),
            scrubber.leadingAnchor.constraint(equalTo: timeLabel.trailingAnchor, constant: 6),
            scrubber.centerYAnchor.constraint(equalTo: transport.centerYAnchor),
            scrubber.heightAnchor.constraint(equalToConstant: 16),
            expandButton.leadingAnchor.constraint(equalTo: scrubber.trailingAnchor, constant: 6),
            expandButton.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -Self.inset),
            expandButton.centerYAnchor.constraint(equalTo: transport.centerYAnchor),
            expandButton.widthAnchor.constraint(equalToConstant: Self.buttonSide),
            expandButton.heightAnchor.constraint(equalToConstant: Self.buttonSide),
        ])
        bar.alphaValue = 1
        bar.layer?.opacity = 0
        bar.isHidden = true
        built = true
        animateMark()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        hideWork?.cancel()
        hideWork = nil
        showControls()
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        scheduleControlsHide()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount >= 2 {
            openFullSize()
            return
        }
        toggle()
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49:
            toggle()
        case 36:
            openFullSize()
        case 123:
            step(by: -5)
        case 124:
            step(by: 5)
        default:
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        toggle()
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(
            ClosureMenuItem(title: playing ? Localized.text("Pause") : Localized.text("Play")) {
                [weak self] in self?.toggle()
            })
        menu.addItem(
            ClosureMenuItem(title: Localized.text("Open full size")) { [weak self] in
                self?.openFullSize()
            })
        menu.addItem(NSMenuItem.separator())
        menu.addItem(
            ClosureMenuItem(title: Localized.text("Share…")) { [weak self] in
                guard let self else { return }
                self.onShare?(self)
            })
        let errands = StudioCourier.items(StudioErrand.clip) { [weak self] errand in
            guard let self else { return }
            self.pause()
            self.onStudio?(errand, errand == .frame ? self.position : nil)
        }
        errands.forEach(menu.addItem)
        return menu
    }

    /// Whether a named video is playing, for the drive verbs and the checks.
    var isPlaying: Bool { playing }

    var isReady: Bool { playerLayer.isReadyForDisplay }

    /// The place the clip stands at, in seconds, which the viewer opens on.
    var position: Double {
        guard let player else { return startAt }
        let seconds = CMTimeGetSeconds(player.currentTime())
        return seconds.isFinite ? seconds : 0
    }

    private var startAt: Double {
        guard !looping else { return 0 }
        return MediaPlayhead.start(for: key) ?? 0
    }

    private var duration: Double? { ready.duration }

    /// The press: a paused tile starts, a playing one pauses, and the one before it stands down.
    func toggle() {
        ended = false
        if playing {
            pause()
            return
        }
        if Self.live !== self { Self.live?.pause() }
        Self.live = self
        if NamedMediaStore.shared.playingKey != nil { NamedMediaStore.shared.stop() }
        preparePlayer()
        guard let player else { return }
        if let duration,
            player.currentTime() >= CMTime(seconds: max(0, duration - 0.15), preferredTimescale: 600)
        {
            player.seek(to: .zero)
        }
        player.play()
        playing = true
        spinner.startAnimation(nil)
        spinner.isHidden = playerLayer.isReadyForDisplay
        applyControls(force: true)
        watchScroll()
    }

    func pause() {
        guard playing else { return }
        playing = false
        player?.pause()
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        applyControls(force: true)
    }

    func stop() {
        pause()
        if Self.live === self { Self.live = nil }
    }

    /// The time the viewer was left at, so a clip watched full size comes back to its tile at the
    /// place the person stopped rather than at the one they last saw here.
    func returnTo(_ seconds: Double) {
        guard !looping, !playing, let player, seconds.isFinite, seconds > 0 else { return }
        player.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero,
            toleranceAfter: .zero)
        applyControls(force: true)
    }

    /// The viewer closed on this clip: the tile waits at the place it was left.
    static func returned(_ seconds: Double, for key: String) {
        guard let live, live.key == key else { return }
        live.returnTo(seconds)
    }

    private func openFullSize() {
        let seconds = position
        pause()
        onOpenFullSize?(seconds)
    }

    private func step(by seconds: Double) {
        preparePlayer()
        guard let player else { return }
        let target = max(0, min(duration ?? .greatestFiniteMagnitude, position + seconds))
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        paint(target)
    }

    private func preparePlayer() {
        guard player == nil else { return }
        let item = AVPlayerItem(url: ready.source)
        self.item = item
        let player: AVPlayer
        if looping {
            let queue = AVQueuePlayer()
            looper = AVPlayerLooper(player: queue, templateItem: item)
            player = queue
        } else {
            player = AVPlayer(playerItem: item)
            if startAt > 0 {
                player.seek(to: CMTime(seconds: startAt, preferredTimescale: 600))
            }
        }
        player.actionAtItemEnd = .none
        player.isMuted = muted
        self.player = player
        playerLayer.player = player
        readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.new]) {
            [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            MainThread.call { self?.firstFrameShown() }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.finished() }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1.0 / 30, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainThread.call { self?.ticked(time) }
        }
        Task { [weak self, item] in
            guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio) else { return }
            MainThread.call {
                guard let self, self.item === item else { return }
                self.muteButton.isHidden = tracks.isEmpty
            }
        }
        muteButton.isHidden = true
    }

    private func firstFrameShown() {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.opacity = 1
        CATransaction.commit()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            poster.animator().alphaValue = 0
        })
        applyControls(force: true)
    }

    private func finished() {
        guard !looping else { return }
        playing = false
        ended = true
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        applyControls(force: true)
        MediaPlayhead.keep(0, of: duration, for: key)
    }

    private func ticked(_ time: CMTime) {
        guard !scrubbing, !bar.isHidden else { return }
        let seconds = CMTimeGetSeconds(time)
        guard seconds.isFinite else { return }
        paint(seconds)
    }

    /// The scrubber and the clock, from one reading of the player or of the hand on the bar.
    private func paint(_ seconds: Double) {
        guard built else { return }
        let fraction = MediaTileReading.fraction(at: seconds, of: duration)
        scrubber.fraction = fraction
        if !scrubbing {
            let whole = Int(seconds.rounded(.down))
            guard whole != shownSecond || ended else { return }
            shownSecond = whole
        }
        timeLabel.stringValue = MediaTileReading.progress(at: seconds, of: duration) ?? ""
    }

    private func scrub(to fraction: Double, began: Bool) {
        preparePlayer()
        guard let player else { return }
        scrubbing = began
        if began {
            player.pause()
        } else if playing {
            player.play()
        }
        let target = fraction * (duration ?? 0)
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: CMTime(seconds: 0.05, preferredTimescale: 600),
            toleranceAfter: CMTime(seconds: 0.05, preferredTimescale: 600))
        paint(target)
    }

    private func toggleMute() {
        muted.toggle()
        player?.isMuted = muted
        muteButton.symbol = muted ? "speaker.slash.fill" : "speaker.wave.2.fill"
        muteButton.label = muted ? Localized.text("Unmute %@", name) : Localized.text("Mute %@", name)
    }

    private func animateMark() {
        mark.isHidden = playing
    }

    private func showControls() {
        hideWork?.cancel()
        hideWork = nil
        bar.isHidden = false
        clockPlate.isHidden = true
        bar.layer?.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.12)
        bar.layer?.opacity = 1
        CATransaction.commit()
        updateTransport()
    }

    private func scheduleControlsHide() {
        guard playing, !scrubbing, !hovering else { return }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainThread.call { self?.hideControls() }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    private func hideControls() {
        guard playing, !scrubbing else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        bar.layer?.opacity = 0
        CATransaction.setCompletionBlock { [weak self] in
            MainThread.call {
                guard let self, self.playing, !self.scrubbing, !self.hovering else { return }
                self.bar.isHidden = true
                self.clockPlate.isHidden = false
            }
        }
        CATransaction.commit()
    }

    private func applyControls(force: Bool) {
        updateTransport()
        animateMark()
        if force {
            if playing {
                showControls()
                scheduleControlsHide()
            } else {
                hideWork?.cancel()
                hideWork = nil
                showControls()
            }
        }
    }

    private func updateTransport() {
        let symbol = ended ? "arrow.counterclockwise" : (playing ? "pause.fill" : "play.fill")
        transport.symbol = symbol
        transport.label = playing
            ? Localized.text("Pause %@", name) : Localized.text("Play %@", name)
        mark.symbol = symbol
        mark.isHidden = playing
        if !bar.isHidden { clockPlate.isHidden = true }
        if !scrubbing {
            timeLabel.stringValue = MediaTileReading.progress(at: position, of: duration) ?? ""
            scrubber.fraction = MediaTileReading.fraction(at: position, of: duration)
        }
    }

    private func watchScroll() {
        guard scrollObserver == nil, let clip = enclosingScrollView?.contentView else { return }
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
        ) { [weak self] _ in
            MainThread.call {
                guard let self, self.playing, self.visibleRect.isEmpty else { return }
                self.pause()
            }
        }
    }

    private func teardown() {
        playing = false
        hideWork?.cancel()
        hideWork = nil
        readyObservation?.invalidate()
        readyObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        scrollObserver = nil
        if let timeObserver, let player { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player?.pause()
        player = nil
        playerLayer.player = nil
        if Self.live === self { Self.live = nil }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window == nil else { return }
        stop()
    }

    /// A small symbol drawn as a button that answers the press itself rather than on the release:
    /// a play control that waits for the hand to lift reads as a lag.
    final class GlyphButton: NSButton {
        var symbol: String = "" {
            didSet { paint() }
        }
        var label: String = "" {
            didSet { setAccessibilityLabel(label) }
        }
        var onPress: (() -> Void)?

        init() {
            super.init(frame: .zero)
            isBordered = false
            bezelStyle = .regularSquare
            imagePosition = .imageOnly
            sendAction(on: [.leftMouseDown])
            target = self
            action = #selector(pressed)
            focusRingType = .none
            translatesAutoresizingMaskIntoConstraints = false
            paint()
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        @objc private func pressed() { onPress?() }

        private func paint() {
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(
                    NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
                        .applying(.init(paletteColors: [.white])))
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .pointingHand)
        }
    }

    /// The gradient band under the transport: a press on it is a press on the clip, so the bar
    /// itself never becomes a dead strip between the controls.
    final class TransportBar: NSView {
        var onBackgroundPress: (() -> Void)?

        init() {
            super.init(frame: .zero)
            wantsLayer = true
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            onBackgroundPress?()
        }
    }

    /// The play mark at the middle of a resting tile, and the same mark while paused: a drawn
    /// circle and glyph rather than a button, because the whole tile is the button.
    final class PlayMarkView: NSView {
        var symbol: String = "play.fill" {
            didSet { paint() }
        }
        private let glyph = NSImageView()
        private let disc = NSView()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            disc.wantsLayer = true
            disc.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.55).cgColor
            disc.layer?.cornerRadius = 22
            disc.translatesAutoresizingMaskIntoConstraints = false
            glyph.contentTintColor = .white
            glyph.translatesAutoresizingMaskIntoConstraints = false
            addSubview(disc)
            addSubview(glyph)
            NSLayoutConstraint.activate([
                widthAnchor.constraint(equalToConstant: 44),
                heightAnchor.constraint(equalToConstant: 44),
                disc.leadingAnchor.constraint(equalTo: leadingAnchor),
                disc.trailingAnchor.constraint(equalTo: trailingAnchor),
                disc.topAnchor.constraint(equalTo: topAnchor),
                disc.bottomAnchor.constraint(equalTo: bottomAnchor),
                glyph.centerXAnchor.constraint(equalTo: centerXAnchor, constant: 1),
                glyph.centerYAnchor.constraint(equalTo: centerYAnchor),
                glyph.widthAnchor.constraint(equalToConstant: 20),
                glyph.heightAnchor.constraint(equalToConstant: 20),
            ])
            paint()
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        private func paint() {
            glyph.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 19, weight: .semibold))
        }
    }

    /// The bar a clip moves along: the track is a layer, the fill follows the hand and the player
    /// alike, and the whole strip takes a press, which a slider alone does not.
    final class ClipScrubber: NSView {
        var onScrub: ((Double, Bool) -> Void)?

        var fraction: Double = 0 {
            didSet {
                guard !dragging, fraction != oldValue else { return }
                needsLayout = true
            }
        }

        private let track = CALayer()
        private let fill = CALayer()
        private let thumb = CALayer()
        private var dragging = false
        private var hovering = false

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            track.backgroundColor = NSColor.white.withAlphaComponent(0.28).cgColor
            track.cornerRadius = 1.5
            fill.backgroundColor = NSColor.white.cgColor
            fill.cornerRadius = 1.5
            thumb.backgroundColor = NSColor.white.cgColor
            thumb.cornerRadius = 4.5
            layer?.addSublayer(track)
            layer?.addSublayer(fill)
            layer?.addSublayer(thumb)
            setAccessibilityElement(true)
            setAccessibilityRole(.slider)
            setAccessibilityLabel(Localized.text("Place in the clip"))
            setAccessibilityMinValue(0)
            setAccessibilityMaxValue(1)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let height: CGFloat = hovering || dragging ? 5 : 3
            let y = (bounds.height - height) / 2
            let width = bounds.width
            let filled = max(0, min(1, fraction)) * width
            track.frame = NSRect(x: 0, y: y, width: width, height: height)
            fill.frame = NSRect(x: 0, y: y, width: filled, height: height)
            thumb.frame = NSRect(
                x: max(0, min(width - 9, filled - 4.5)), y: bounds.midY - 4.5, width: 9, height: 9)
            CATransaction.commit()
            setAccessibilityValue(min(1, max(0, fraction)))
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            addTrackingArea(
                NSTrackingArea(
                    rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                    owner: self, userInfo: nil))
        }

        override func mouseEntered(with event: NSEvent) {
            hovering = true
            needsLayout = true
        }

        override func mouseExited(with event: NSEvent) {
            hovering = false
            needsLayout = true
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .pointingHand)
        }

        override func mouseDown(with event: NSEvent) {
            dragging = true
            needsLayout = true
            drag(event, began: true)
        }

        override func mouseDragged(with event: NSEvent) {
            drag(event, began: false)
        }

        override func mouseUp(with event: NSEvent) {
            guard dragging else { return }
            dragging = false
            drag(event, began: false)
            needsLayout = true
        }

        override func accessibilityPerformIncrement() -> Bool {
            onScrub?(min(1, fraction + 0.05), false)
            return true
        }

        override func accessibilityPerformDecrement() -> Bool {
            onScrub?(max(0, fraction - 0.05), false)
            return true
        }

        private func drag(_ event: NSEvent, began: Bool) {
            guard bounds.width > 0 else { return }
            let point = convert(event.locationInWindow, from: nil)
            fraction = min(1, max(0, (point.x - 4.5) / max(1, bounds.width - 9)))
            needsLayout = true
            onScrub?(fraction, began)
        }
    }
}

/// A press anywhere on a clip plays and pauses it, and its own keys move through it.
extension InlineVideoStage.TransportBar: KeyTwin {}

extension InlineVideoStage.ClipScrubber: KeyTwin {}

extension InlineVideoStage: KeyRevealing {
    func revealForKeys(_ on: Bool) {
        hovering = on
        if on { showControls() } else { scheduleControlsHide() }
    }
}
