import AppKit
import CodingAgentKit
import TailscodeCore

/// A video or a large file waiting beside the box: a video's first frame, its name, how long it is
/// and what it weighs, and a ring that fills while it goes to the server. Pressing a video plays it,
/// and the x takes it out of the message and off the server.
@MainActor
final class ClipChip: NSView {
    static let nameWidth: CGFloat = 180

    private let attachment: PendingAttachment
    private let poster = PosterView()
    private let detail = NSTextField(labelWithString: "")
    private let clear: RowKit.ActionButton
    private var seconds: Double?
    private var watching: NSObjectProtocol?

    init(_ attachment: PendingAttachment, onRemove: @escaping () -> Void) {
        self.attachment = attachment
        clear = RowKit.ActionButton(title: "", action: onRemove)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        let name = NSTextField(labelWithString: attachment.name)
        name.font = MacTheme.Ramp.font(.attachment)
        name.textColor = MacTheme.Color.label
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.widthAnchor.constraint(lessThanOrEqualToConstant: Self.nameWidth * MacTheme.UIScale.factor)
            .isActive = true
        detail.font = .monospacedDigitSystemFont(ofSize: MacTheme.Ramp.font(.attachment).pointSize - 1, weight: .regular)
        detail.textColor = MacTheme.Color.secondaryLabel
        detail.setContentCompressionResistancePriority(.required, for: .horizontal)

        let remove = Localized.text("Remove %@", attachment.name)
        clear.isBordered = false
        clear.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: remove)?
            .withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 12 * MacTheme.UIScale.factor, weight: .regular))
        clear.imagePosition = .imageOnly
        clear.contentTintColor = MacTheme.Color.secondaryLabel
        clear.toolTip = remove
        clear.setAccessibilityLabel(remove)
        clear.refusesFirstResponder = true
        clear.translatesAutoresizingMaskIntoConstraints = false
        poster.isVideo = attachment.isVideo
        NSLayoutConstraint.activate([
            clear.widthAnchor.constraint(equalToConstant: CarryChipView.clearSide),
            clear.heightAnchor.constraint(equalToConstant: CarryChipView.clearSide),
        ])

        let content = NSStackView(views: [poster, name, detail, clear])
        content.orientation = .horizontal
        content.alignment = .centerY
        content.spacing = MacTheme.Spacing.xs + 2
        content.setCustomSpacing(0, after: detail)
        content.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 0)
        content.translatesAutoresizingMaskIntoConstraints = false
        RowKit.ground(behind: content, fill: NSColor.quaternaryLabelColor, radius: 8)
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        if attachment.isVideo {
            toolTip = Localized.text("Play %@", attachment.name)
            addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(play)))
        }
        refresh()
        watch()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        if let watching { NotificationCenter.default.removeObserver(watching) }
    }

    /// What the chip says after the file's name.
    var reading: String { detail.stringValue }

    private func watch() {
        guard let file = attachment.carried else { return }
        watching = NotificationCenter.default.addObserver(
            forName: UploadDesk.didChange, object: nil, queue: .main
        ) { [weak self] note in
            guard note.userInfo?["id"] as? String == file.id else { return }
            MainActor.assumeIsolated { self?.refresh() }
        }
        guard attachment.isVideo, let url = UploadDesk.shared.url(of: file.id) else { return }
        Task { [weak self] in
            self?.seconds = await AppleClipPoster.seconds(of: url)
            self?.refresh()
            let frame = await AppleClipPoster.picture(of: url, longest: 96)
            self?.poster.frameImage = frame
        }
    }

    private func refresh() {
        detail.stringValue = UploadReading.detail(of: attachment, seconds: seconds)
        poster.fraction = UploadReading.ring(of: attachment)
        toolTip = UploadReading.refusal(of: attachment) ?? toolTip
        setAccessibilityLabel("\(attachment.name), \(detail.stringValue)")
    }

    @objc private func play() {
        guard let file = attachment.carried, let url = UploadDesk.shared.url(of: file.id) else { return }
        MediaViewer.shared.play(
            clip: url, title: attachment.name, host: window,
            save: { report in NSWorkspace.shared.activateFileViewerSelecting([url]); report("") },
            share: { anchor in
                NSSharingServicePicker(items: [url]).show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            })
    }

    /// The first frame, or a document's mark, under the ring of an upload.
    private final class PosterView: NSView {
        var isVideo = false { didSet { needsDisplay = true } }
        var frameImage: CGImage? { didSet { needsDisplay = true } }
        var fraction: Double? { didSet { if fraction != oldValue { needsDisplay = true } } }

        override var intrinsicContentSize: NSSize { NSSize(width: 22, height: 22) }

        override func draw(_ dirtyRect: NSRect) {
            guard let context = NSGraphicsContext.current?.cgContext else { return }
            let box = CGRect(x: bounds.midX - 11, y: bounds.midY - 11, width: 22, height: 22)
            context.saveGState()
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).addClip()
            if isVideo {
                context.setFillColor(.black)
                context.fill(box)
            }
            if let frameImage {
                let scale = max(box.width / CGFloat(frameImage.width), box.height / CGFloat(frameImage.height))
                let size = CGSize(width: CGFloat(frameImage.width) * scale, height: CGFloat(frameImage.height) * scale)
                context.interpolationQuality = .high
                context.draw(
                    frameImage,
                    in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
            }
            if fraction != nil, isVideo {
                context.setFillColor(CGColor(gray: 0, alpha: 0.45))
                context.fill(box)
            }
            context.restoreGState()
            guard let fraction else { return drawMark(in: box) }
            let ink = isVideo ? NSColor.white : MacTheme.Color.accent
            let ring = NSBezierPath()
            ring.appendArc(withCenter: CGPoint(x: box.midX, y: box.midY), radius: 7.5, startAngle: 0, endAngle: 360)
            ring.lineWidth = 2
            ink.withAlphaComponent(0.3).setStroke()
            ring.stroke()
            let arc = NSBezierPath()
            arc.appendArc(
                withCenter: CGPoint(x: box.midX, y: box.midY), radius: 7.5, startAngle: 90,
                endAngle: 90 - 360 * max(0.03, fraction), clockwise: true)
            arc.lineWidth = 2
            arc.lineCapStyle = .round
            ink.setStroke()
            arc.stroke()
        }

        private func drawMark(in box: CGRect) {
            let name = isVideo ? "play.fill" : "doc"
            let look = NSImage.SymbolConfiguration(pointSize: isVideo ? 8 : 12, weight: .semibold)
                .applying(.init(paletteColors: [isVideo ? .white : MacTheme.Color.secondaryLabel]))
            guard let mark = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look)
            else { return }
            mark.draw(
                in: CGRect(
                    x: box.midX - mark.size.width / 2, y: box.midY - mark.size.height / 2, width: mark.size.width,
                    height: mark.size.height))
        }
    }
}
