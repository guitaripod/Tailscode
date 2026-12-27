import AVFoundation
import AVKit
import CodingAgentKit
import PhotosUI
import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// What a composer is still being handed: a video the photo library has to fetch from iCloud, a film
/// another app is copying over. A chip stands for it from the moment it was picked, and a Send
/// pressed meanwhile goes by itself once everything is in hand.
@MainActor
final class AttachmentGathering {
    /// The chip, or its going, wants the strip laid out again.
    var onChange: (() -> Void)?
    private(set) var chip: GatheringChip?
    private var readings = 0
    private var held: (() -> Void)?

    var isGathering: Bool { readings > 0 }

    /// Reads `providers` and hands `take` what they held. A chip appears once that takes longer than
    /// a glance.
    func gather(
        _ providers: [NSItemProvider], carrying: Bool, take: @escaping @MainActor (PhoneClipboard.Holding) -> Void
    ) {
        readings += 1
        let appearing = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self?.showChip()
        }
        Task { [weak self] in
            let holding = await PhoneClipboard.read(providers, carrying: carrying) { [weak self] progress in
                self?.showChip(following: progress)
            }
            appearing.cancel()
            guard let self else { return holding.release() }
            readings -= 1
            if readings == 0, chip != nil {
                chip = nil
                onChange?()
            }
            take(holding)
            guard readings == 0, let act = held else { return }
            held = nil
            act()
        }
    }

    /// Keeps `act` for when everything is in hand. False, and `act` dropped, when it already is.
    func hold(_ act: @escaping () -> Void) -> Bool {
        guard isGathering else { return false }
        held = act
        return true
    }

    private var following: Progress?

    private func showChip(following progress: Progress? = nil) {
        following = progress ?? following
        guard isGathering else { return }
        guard let chip else {
            guard progress == nil else { return }
            let made = GatheringChip()
            chip = made
            made.follow(following)
            onChange?()
            return
        }
        chip.follow(following)
    }
}

/// The chip of a file that is still being fetched, with a ring that fills as it comes.
@MainActor
final class GatheringChip: UIView {
    private let ring = UploadRing()
    private var watching: NSKeyValueObservation?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = Theme.Color.secondaryBackground
        layer.cornerRadius = Theme.Radius.control
        layer.cornerCurve = .continuous
        ring.tintColor = Theme.Color.accent
        ring.fraction = 0.02
        ring.translatesAutoresizingMaskIntoConstraints = false
        let label = UILabel()
        label.text = Localized.text("Fetching…")
        label.font = Theme.Ramp.font(.panelFootnote)
        label.textColor = Theme.Color.secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ring)
        addSubview(label)
        NSLayoutConstraint.activate([
            ring.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Theme.Spacing.s),
            ring.centerYAnchor.constraint(equalTo: centerYAnchor),
            ring.widthAnchor.constraint(equalToConstant: 20),
            ring.heightAnchor.constraint(equalToConstant: 20),
            label.leadingAnchor.constraint(equalTo: ring.trailingAnchor, constant: Theme.Spacing.s),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Theme.Spacing.m),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 36),
        ])
        isAccessibilityElement = true
        accessibilityLabel = Localized.text("Fetching…")
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func follow(_ progress: Progress?) {
        watching = progress?.observe(\.fractionCompleted, options: [.initial]) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor in self?.ring.fraction = max(0.02, fraction) }
        }
    }
}

/// A thin ring that fills from the top.
@MainActor
final class UploadRing: UIView {
    var fraction: Double = 0 { didSet { if fraction != oldValue { setNeedsLayout() } } }

    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for shape in [track, arc] {
            shape.fillColor = nil
            shape.lineWidth = 2.5
            shape.lineCap = .round
            layer.addSublayer(shape)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: min(bounds.width, bounds.height) / 2 - 1.5,
            startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true
        ).cgPath
        track.path = path
        arc.path = path
        track.strokeColor = tintColor.withAlphaComponent(0.28).cgColor
        arc.strokeColor = tintColor.cgColor
        arc.strokeEnd = min(1, max(0, fraction))
    }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        setNeedsLayout()
    }
}

/// The picture at the front of a carried file's chip: a video's first frame with a play mark, and
/// over it the ring of an upload under way. Keeps itself and the chip's words up to date from the
/// upload desk, so a strip is never rebuilt to show how far a file has come.
@MainActor
final class AttachmentPoster: UIView {
    /// The words after the file's name changed.
    var onDetail: ((String) -> Void)?

    private let attachment: PendingAttachment
    private let picture = UIImageView()
    private let mark = UIImageView()
    private let ring = UploadRing()
    private let veil = UIView()
    private var seconds: Double?
    private var watching: NSObjectProtocol?

    init(_ attachment: PendingAttachment) {
        self.attachment = attachment
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = true
        layer.cornerRadius = 4
        backgroundColor = attachment.isVideo ? .black : .clear
        picture.contentMode = .scaleAspectFill
        mark.image = UIImage(
            systemName: attachment.isVideo ? "play.fill" : "doc",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: attachment.isVideo ? 10 : 14, weight: .semibold))
        mark.tintColor = attachment.isVideo ? .white : Theme.Color.secondaryLabel
        mark.contentMode = .center
        veil.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        ring.tintColor = .white
        for view in [picture, veil, mark, ring] {
            view.frame = bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 28), heightAnchor.constraint(equalToConstant: 28),
        ])
        guard let file = attachment.carried else { return }
        watching = NotificationCenter.default.addObserver(
            forName: UploadDesk.didChange, object: nil, queue: .main
        ) { [weak self] note in
            guard note.userInfo?["id"] as? String == file.id else { return }
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
        Task { [weak self] in await self?.look() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        if let watching { NotificationCenter.default.removeObserver(watching) }
    }

    var detail: String { UploadReading.detail(of: attachment, seconds: seconds) }

    private func refresh() {
        let fraction = UploadReading.ring(of: attachment)
        ring.isHidden = fraction == nil
        veil.isHidden = fraction == nil
        mark.isHidden = fraction != nil && attachment.isVideo
        ring.fraction = max(0.03, fraction ?? 0)
        onDetail?(detail)
    }

    private func look() async {
        guard attachment.isVideo, let file = attachment.carried, let url = UploadDesk.shared.url(of: file.id) else { return }
        seconds = await AppleClipPoster.seconds(of: url)
        refresh()
        guard let frame = await AppleClipPoster.picture(of: url, longest: 112) else { return }
        picture.image = UIImage(cgImage: frame)
    }
}

extension AttachmentPoster {
    /// Plays a video that has not been sent yet, so the person can tell it is the right one.
    static func play(_ attachment: PendingAttachment, from view: UIView) {
        guard attachment.isVideo, let file = attachment.carried, let url = UploadDesk.shared.url(of: file.id),
            var top = view.window?.rootViewController
        else { return }
        while let next = top.presentedViewController { top = next }
        let player = AVPlayerViewController()
        player.player = AVPlayer(url: url)
        top.present(player, animated: true) { player.player?.play() }
    }
}

/// How the pickers are opened when the server and the model take videos, and what they gave.
@MainActor
enum VideoPicking {
    /// A picker of pictures, and of videos where one can be sent. Videos arrive as they were recorded:
    /// asking for a compatible copy would have the phone convert each before handing it over.
    static func photos(_ abilities: ModelAbilities, limit: Int) -> PHPickerConfiguration {
        var config = PHPickerConfiguration()
        config.filter = abilities.videos ? .any(of: [.images, .videos]) : .images
        config.preferredAssetRepresentationMode = .current
        config.selectionLimit = limit
        config.selection = .ordered
        return config
    }

    static func camera(_ abilities: ModelAbilities) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        guard abilities.videos else { return picker }
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        picker.videoQuality = .typeHigh
        picker.videoMaximumDuration = 20 * 60
        return picker
    }

    /// The video a camera recorded, given to the upload desk. Nil for a photo.
    static func recorded(
        _ info: [UIImagePickerController.InfoKey: Any], number: Int
    ) -> Result<PendingAttachment, AttachmentIntake.Refusal>? {
        guard let url = info[.mediaURL] as? URL else { return nil }
        let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension.lowercased()
        return AttachmentIntake.read(path: url.path, name: "video-\(number).\(ext)", carrying: true, moving: true)
    }

    static func photosTitle(_ abilities: ModelAbilities) -> String {
        abilities.videos ? Localized.text("Photos and Videos") : String(localized: "Photo Library")
    }

    static func cameraTitle(_ abilities: ModelAbilities) -> String {
        abilities.videos ? Localized.text("Take Photo or Video") : String(localized: "Take Photo")
    }
}

/// Keeps the phone awake for a file on its way when the app is left, for as long as the system
/// allows. What has not gone by then goes on when the app is back, from the piece it stopped at.
@MainActor
final class UploadGrace {
    static let shared = UploadGrace()

    private var task = UIBackgroundTaskIdentifier.invalid
    private var watching: NSObjectProtocol?

    func wentBack() {
        guard UploadDesk.shared.isBusy, task == .invalid else { return }
        task = UIApplication.shared.beginBackgroundTask(withName: "upload") { [weak self] in self?.end() }
        watching = NotificationCenter.default.addObserver(
            forName: UploadDesk.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { if !UploadDesk.shared.isBusy { self?.endSoon() } }
        }
    }

    func cameForward() { end() }

    /// A message waiting on its video still has to be posted once the video is there.
    private func endSoon() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            if !UploadDesk.shared.isBusy { self?.end() }
        }
    }

    private func end() {
        if let watching { NotificationCenter.default.removeObserver(watching) }
        watching = nil
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
