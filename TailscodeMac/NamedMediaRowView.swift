import AppKit
import CodingAgentKit
import TailscodeCore

/// The rows a video or a song an agent named stands as (`MediaMentions`): a video is its first frame
/// at a picture's size, playing where it stands on a press and handed to the viewer when it is
/// opened full size; a song is one slim line that plays where it is. A row is built from
/// `NamedMediaStore` and rebuilt by the transcript when what it is changes; a playing song's line
/// moves in place.
@MainActor
enum NamedMediaRowView {
    static let frameWidth: CGFloat = 360

    static func make(
        _ reference: FileReference, kind: MediaKind, key: String, context: TranscriptContext
    ) -> NSView {
        let store = NamedMediaStore.shared
        let name = MediaTileReading.name(of: reference)
        let state = store.state(for: reference)
        if state == nil { context.requestMedia?(reference, false) }
        if case .failed(let failure)? = state {
            return failed(failure, name: name, reference: reference, context: context)
        }
        var ready: NamedMediaStore.Ready?
        if case .ready(let held)? = state { ready = held }
        switch kind {
        case .audio:
            return AudioLine(reference: reference, name: name, ready: ready, seek: context.seekMedia)
        default:
            return video(reference, name: name, ready: ready, context: context)
        }
    }

    private static func video(
        _ reference: FileReference, name: String, ready: NamedMediaStore.Ready?,
        context: TranscriptContext
    ) -> NSView {
        let height = (frameWidth * 9 / 16).rounded()
        let stage: NSView
        if let ready {
            let inline = InlineVideoStage(ready: ready, reference: reference, name: name)
            inline.onOpenFullSize = { [weak context] seconds in context?.playMedia?(reference, seconds) }
            inline.onStudio = { [weak context] errand, seconds in
                context?.studioMedia?(reference, errand, seconds)
            }
            inline.onShare = { [weak context] anchor in context?.shareMedia?(reference, anchor) }
            stage = inline
        } else {
            let placeholder = ClipStage(cornerRadius: CGFloat(ChatChrome.Radius.control), fill: .black)
            placeholder.setContentHuggingPriority(.required, for: .horizontal)
            if let still = NamedMediaStore.shared.still(for: reference) {
                placeholder.layer?.contents = still
                placeholder.layer?.contentsGravity = .resizeAspect
            }
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.translatesAutoresizingMaskIntoConstraints = false
            spinner.startAnimation(nil)
            placeholder.addSubview(spinner)
            NSLayoutConstraint.activate([
                spinner.centerXAnchor.constraint(equalTo: placeholder.centerXAnchor),
                spinner.centerYAnchor.constraint(equalTo: placeholder.centerYAnchor),
            ])
            stage = placeholder
        }
        stage.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stage.widthAnchor.constraint(equalToConstant: frameWidth),
            stage.heightAnchor.constraint(equalToConstant: height),
        ])
        let caption = RowKit.label(
            MediaTileReading.caption(name: name, kind: .video, duration: ready?.duration),
            font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        caption.lineBreakMode = .byTruncatingMiddle
        let column = NSStackView(views: [stage, caption])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        caption.widthAnchor.constraint(lessThanOrEqualToConstant: frameWidth).isActive = true
        return column
    }

    /// A file a reply named that is not on its server: one quiet line.
    static func missing(_ reference: FileReference) -> NSView {
        RowKit.label(
            MediaTileReading.missing(MediaTileReading.name(of: reference)),
            font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel)
    }

    private static func failed(
        _ failure: NamedMediaFailure, name: String, reference: FileReference,
        context: TranscriptContext
    ) -> NSView {
        let request = context.requestMedia
        return line(
            MediaTileReading.words(failure, name: name),
            retry: failure.isRetryable ? { request?(reference, true) } : nil)
    }

    /// What a file that is not on the screen stands as: its name and why, and a press that tries again
    /// where another try may help.
    static func line(_ words: String, retry: (() -> Void)?) -> NSView {
        let line = RowKit.label(
            words, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.tertiaryLabel)
        guard let retry else { return line }
        let press = ClipStage(cornerRadius: 0, fill: .clear)
        line.translatesAutoresizingMaskIntoConstraints = false
        press.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: press.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: press.trailingAnchor),
            line.topAnchor.constraint(equalTo: press.topAnchor),
            line.bottomAnchor.constraint(equalTo: press.bottomAnchor),
        ])
        press.onPress = retry
        press.setAccessibilityRole(.button)
        press.setAccessibilityLabel(line.stringValue)
        return press
    }

    /// A pressable frame a clip stands in while it is being read: the box the spinner sits in, and
    /// the retry a failed row offers.
    final class ClipStage: NSView {
        var onPress: (() -> Void)?

        init(cornerRadius: CGFloat, fill: NSColor) {
            super.init(frame: .zero)
            translatesAutoresizingMaskIntoConstraints = false
            wantsLayer = true
            layer?.cornerRadius = cornerRadius
            layer?.masksToBounds = true
            layer?.backgroundColor = fill.cgColor
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
        override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseUp(with event: NSEvent) {
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onPress?()
        }

        override func keyDown(with event: NSEvent) {
            if event.charactersIgnoringModifiers == " " || event.keyCode == 36 {
                onPress?()
            } else {
                super.keyDown(with: event)
            }
        }

        override func accessibilityPerformPress() -> Bool {
            onPress?()
            return onPress != nil
        }

        override func resetCursorRects() {
            if onPress != nil { addCursorRect(bounds, cursor: .pointingHand) }
        }
    }

    /// A song as one line that keeps itself current while it plays: the button, the name, where it
    /// is against its length, and a thin bar.
    final class AudioLine: NSView {
        private let reference: FileReference
        private let ready: NamedMediaStore.Ready?
        private let button = NSButton()
        private let detail: NSTextField
        private let bar = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
        private let seek: ((FileReference, Double) -> Void)?
        private var listening: NSObjectProtocol?

        init(
            reference: FileReference, name: String, ready: NamedMediaStore.Ready?,
            seek: ((FileReference, Double) -> Void)?
        ) {
            self.reference = reference
            self.ready = ready
            self.seek = seek
            detail = RowKit.label("", font: MacTheme.Ramp.font(.rowStamp), color: MacTheme.Color.secondaryLabel)
            super.init(frame: .zero)
            translatesAutoresizingMaskIntoConstraints = false
            let ground = GroundView(
                cornerRadius: CGFloat(ChatChrome.Radius.control), fill: MacTheme.Color.canvasRaised)
            addSubview(ground)
            button.isBordered = false
            button.bezelStyle = .regularSquare
            button.imagePosition = .imageOnly
            button.contentTintColor = MacTheme.Color.accent
            button.target = self
            button.action = #selector(toggle)
            button.isEnabled = ready != nil
            let title = RowKit.label(name, font: MacTheme.Ramp.font(.rowTitle), color: MacTheme.Color.label)
            title.lineBreakMode = .byTruncatingMiddle
            bar.controlSize = .small
            bar.isContinuous = true
            bar.target = self
            bar.action = #selector(moved)
            bar.isEnabled = ready?.duration != nil
            bar.setAccessibilityLabel(Localized.text("Position in %@", name))
            let words = NSStackView(views: [title, detail, bar])
            words.orientation = .vertical
            words.alignment = .leading
            words.spacing = 2
            for view in [button, words] {
                view.translatesAutoresizingMaskIntoConstraints = false
                ground.addSubview(view)
            }
            NSLayoutConstraint.activate([
                ground.leadingAnchor.constraint(equalTo: leadingAnchor),
                ground.topAnchor.constraint(equalTo: topAnchor),
                ground.bottomAnchor.constraint(equalTo: bottomAnchor),
                ground.widthAnchor.constraint(equalToConstant: NamedMediaRowView.frameWidth),
                ground.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
                button.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: 8),
                button.centerYAnchor.constraint(equalTo: ground.centerYAnchor),
                button.widthAnchor.constraint(equalToConstant: 32),
                button.heightAnchor.constraint(equalToConstant: 32),
                words.leadingAnchor.constraint(equalTo: button.trailingAnchor, constant: 8),
                words.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -12),
                words.topAnchor.constraint(equalTo: ground.topAnchor, constant: 8),
                words.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -8),
                bar.widthAnchor.constraint(equalTo: words.widthAnchor),
            ])
            let key = NamedMediaStore.key(reference)
            listening = NotificationCenter.default.addObserver(
                forName: NamedMediaStore.changed, object: nil, queue: .main
            ) { [weak self] note in
                guard (note.userInfo?[NamedMediaStore.keyInfo] as? String) == key else { return }
                MainActor.assumeIsolated { self?.refresh() }
            }
            refresh()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        isolated deinit {
            if let listening { NotificationCenter.default.removeObserver(listening) }
        }

        private func refresh() {
            let store = NamedMediaStore.shared
            let name = MediaTileReading.name(of: reference)
            let playing = store.playingKey == NamedMediaStore.key(reference)
            let running = playing && !store.isPaused
            button.image = NSImage(
                systemSymbolName: running ? "pause.circle.fill" : "play.circle.fill",
                accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 26, weight: .regular))
            button.setAccessibilityLabel(
                running ? Localized.text("Pause %@", name) : Localized.text("Play %@", name))
            guard let ready else {
                detail.stringValue = Localized.text("Loading…")
                bar.doubleValue = 0
                return
            }
            let position = playing ? store.position : nil
            detail.stringValue =
                MediaTileReading.progress(at: position, of: ready.duration)
                ?? MediaTileReading.kindWord(.audio)
            if NSEvent.pressedMouseButtons & 1 == 0 {
                bar.doubleValue = MediaTileReading.fraction(at: position, of: ready.duration)
            }
        }

        @objc private func toggle() {
            NamedMediaStore.shared.toggle(reference)
        }

        /// A hand on the bar: the song moves there, or starts there when it was not playing.
        @objc private func moved() {
            seek?(reference, bar.doubleValue)
        }
    }
}
