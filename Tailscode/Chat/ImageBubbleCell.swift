import CodingAgentKit
import TailscodeCore
import UIKit

@MainActor
protocol ImageBubbleCellDelegate: AnyObject {
    func imageBubbleCell(_ cell: ImageBubbleCell, didTap image: UIImage, from view: UIView)
    func imageBubbleCell(_ cell: ImageBubbleCell, menuFor payload: ImagePayload) -> UIMenu
}

/// A picture you sent, rendered at the size it actually is (capped) rather than in a fixed box,
/// so a screenshot reads as a screenshot and a photo as a photo. It needs no caption and is drawn
/// small (``ImagePreview``) — you already know what you handed over, and a tap still opens it full
/// size. Press and hold for the things you do with a picture, or drag it straight into another
/// app. The pictures an agent made are a `PictureGalleryCell`.
final class ImageBubbleCell: UICollectionViewCell, PictureHoming {
    static let reuseID = "ImageBubbleCell"
    weak var delegate: ImageBubbleCellDelegate?
    /// Called once the bytes land, so the list can re-measure a row that was
    /// laid out against a placeholder ratio — a self-sizing cell keeps the
    /// height it was first given otherwise, and the image renders cropped.
    var onLoaded: (() -> Void)?

    private let bubble = UIView()
    private let imageView = UIImageView()
    private let shimmer = CAGradientLayer()
    private let failure = UILabel()
    private var leadingPin: NSLayoutConstraint!
    private var trailingPin: NSLayoutConstraint!
    private var bubbleTop: NSLayoutConstraint!
    private var ratio: NSLayoutConstraint?
    private var widthPin: NSLayoutConstraint!
    private var maxHeightPin: NSLayoutConstraint!
    private var loadToken = UUID()
    private var file: FileReference?
    private var originalData: Data?
    private var backend: (any CodingAgentBackend)?

    private static let bubbleShare: CGFloat = 0.72

    var gapAbove: CGFloat = 0 {
        didSet { bubbleTop.constant = gapAbove }
    }

    var displayedImage: UIImage? { imageView.image }

    /// The bubble holds one picture, so any index asks for it.
    func pictureHome(at index: Int) -> PictureHome? {
        layoutIfNeeded()
        guard imageView.image != nil else { return nil }
        return PictureHome(
            view: imageView, pixels: imageView.bounds, cornerRadius: Theme.Radius.bubble,
            image: imageView.image)
    }
    var imageContainer: UIView { imageView }

    var payload: ImagePayload? {
        guard let shown = imageView.image else { return nil }
        return ImagePayload(
            image: fullImage(standingInFor: shown), data: originalData,
            filename: file?.displayName ?? "", file: file)
    }

    /// What a menu or a drag hands on is the picture, never the thumbnail the bubble draws: the
    /// bitmap the viewer already holds, or one made lazily from the original bytes, which costs
    /// nothing until something reads its pixels. The thumbnail itself only when neither exists.
    private func fullImage(standingInFor shown: UIImage) -> UIImage {
        if let file, let held = AttachmentImageStore.shared.cached(file) { return held }
        if let originalData, let full = UIImage(data: originalData) { return full }
        return shown
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        bubble.layer.cornerRadius = Theme.Radius.bubble
        bubble.layer.cornerCurve = .continuous
        bubble.clipsToBounds = true
        bubble.backgroundColor = Theme.Color.assistantBubble
        bubble.translatesAutoresizingMaskIntoConstraints = false
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.setContentHuggingPriority(.defaultLow, for: .horizontal)
        imageView.setContentHuggingPriority(.defaultLow, for: .vertical)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        imageView.isUserInteractionEnabled = true
        imageView.isAccessibilityElement = true
        imageView.accessibilityTraits = [.image, .button]
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.answersPointer(cornerRadius: Theme.Radius.bubble)
        failure.font = Theme.Ramp.font(.panelFootnote)
        failure.textColor = Theme.Color.tertiaryLabel
        failure.textAlignment = .center
        failure.numberOfLines = 2
        failure.isHidden = true
        failure.translatesAutoresizingMaskIntoConstraints = false
        shimmer.colors = [
            UIColor.clear.cgColor, UIColor.white.withAlphaComponent(0.14).cgColor,
            UIColor.clear.cgColor,
        ]
        shimmer.startPoint = CGPoint(x: 0, y: 0.5)
        shimmer.endPoint = CGPoint(x: 1, y: 0.5)
        bubble.layer.addSublayer(shimmer)
        contentView.addSubview(bubble)
        bubble.addSubview(imageView)
        bubble.addSubview(failure)

        leadingPin = bubble.leadingAnchor.constraint(
            equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l)
        trailingPin = bubble.trailingAnchor.constraint(
            equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l)
        widthPin = Self.widthPin(bubble: bubble, container: contentView, mine: false)
        maxHeightPin = imageView.heightAnchor.constraint(
            lessThanOrEqualToConstant: CGFloat(Theme.Chat.metrics.imageMaxHeight))
        bubbleTop = bubble.topAnchor.constraint(
            equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            bubbleTop,
            bubble.bottomAnchor.constraint(
                equalTo: contentView.bottomAnchor),
            widthPin,
            maxHeightPin,
            imageView.topAnchor.constraint(equalTo: bubble.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: bubble.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: bubble.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: bubble.bottomAnchor),
            failure.centerYAnchor.constraint(equalTo: imageView.centerYAnchor),
            failure.leadingAnchor.constraint(
                equalTo: bubble.leadingAnchor, constant: Theme.Spacing.m),
            failure.trailingAnchor.constraint(
                equalTo: bubble.trailingAnchor, constant: -Theme.Spacing.m),
        ])
        imageView.addGestureRecognizer(
            PressGesture(target: self, action: #selector(handleTap)))
        imageView.sinksWhenPressed { [weak self] _ in self?.bubble }
        imageView.addInteraction(UIContextMenuInteraction(delegate: self))
        let drag = UIDragInteraction(delegate: self)
        drag.isEnabled = true
        imageView.addInteraction(drag)
        NotificationCenter.default.addObserver(
            self, selector: #selector(retuneShimmer),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        shimmer.frame = bubble.bounds
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loadToken = UUID()
        imageView.image = nil
        imageView.alpha = 1
        failure.isHidden = true
        file = nil
        originalData = nil
        backend = nil
        delegate = nil
        onLoaded = nil
    }

    func configure(
        file: FileReference, role: MessageRole, backend: any CodingAgentBackend,
        localData: Data? = nil
    ) {
        let isUser = role == .user
        applyDirection(mine: isUser)
        leadingPin.constant = isUser ? Theme.Spacing.l : Theme.Spacing.s
        trailingPin.constant = isUser ? -Theme.Spacing.l : -Theme.Spacing.s
        leadingPin.isActive = !isUser
        trailingPin.isActive = isUser
        self.file = file
        self.originalData = localData
        self.backend = backend
        imageView.accessibilityLabel = file.displayName
        loadToken = UUID()
        let token = loadToken
        let box = thumbnailBox(mine: isUser)
        let store = AttachmentImageStore.shared
        if let thumbnail = store.cachedThumbnail(file, box: box) {
            originalData = localData ?? store.cachedData(file)
            show(thumbnail, animated: false)
            return
        }
        if let data = localData ?? store.cachedData(file) {
            originalData = data
            if localData != nil { store.keep(data, for: file) }
            startShimmer(aspect: ImageThumbnail.aspect(of: data))
            Task { [weak self] in
                let thumbnail = await store.thumbnail(for: file, data: data, box: box)
                self?.finishLoading(thumbnail, file: file, token: token)
            }
            return
        }
        if let cached = store.cached(file) {
            show(cached, animated: false)
            return
        }
        startShimmer()
        Task { [weak self] in
            let thumbnail = await store.thumbnail(for: file, box: box, using: backend)
            self?.finishLoading(thumbnail, file: file, token: token)
        }
    }

    private func finishLoading(_ thumbnail: UIImage?, file: FileReference, token: UUID) {
        guard loadToken == token else { return }
        guard let thumbnail else {
            showFailure(file)
            return
        }
        originalData = originalData ?? AttachmentImageStore.shared.cachedData(file)
        show(thumbnail, animated: true)
        onLoaded?()
    }

    /// The bubble's frame in points, for the thumbnail to be cut to: the screen's width is the
    /// widest the bubble can ever be, so the same picture asks for the same pixels wherever it is
    /// drawn and a cell scrolled back into view finds its thumbnail waiting.
    private func thumbnailBox(mine: Bool) -> ThumbnailBox {
        let share = CGFloat(ImagePreview.share(Double(Self.bubbleShare), mine: mine))
        return .pinnedWidth(
            UIScreen.main.bounds.width * share, maxHeight: maxHeightPin.constant,
            scale: UIScreen.main.scale)
    }

    /// A picture you sent is a receipt, not something to read: it keeps the same shape and the
    /// same tap, at ``ImagePreview``'s share of the box a picture from the agent gets.
    private func applyDirection(mine: Bool) {
        maxHeightPin.constant = CGFloat(
            ImagePreview.bound(Theme.Chat.metrics.imageMaxHeight, mine: mine))
        widthPin.isActive = false
        widthPin = Self.widthPin(bubble: bubble, container: contentView, mine: mine)
        widthPin.isActive = true
    }

    private static func widthPin(bubble: UIView, container: UIView, mine: Bool)
        -> NSLayoutConstraint
    {
        let pin = bubble.widthAnchor.constraint(
            equalTo: container.widthAnchor,
            multiplier: CGFloat(ImagePreview.share(Double(bubbleShare), mine: mine)))
        pin.priority = UILayoutPriority(999)
        return pin
    }

    /// The intrinsic aspect ratio drives the bubble's height, clamped so a tall
    /// screenshot cannot eat the whole scroll view.
    private func show(_ image: UIImage, animated: Bool) {
        stopShimmer()
        failure.isHidden = true
        imageView.image = image
        setRatio(Double(max(image.size.width, 1) / max(image.size.height, 1)))
        guard animated else { return }
        imageView.alpha = 0
        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseOut]) {
            self.imageView.alpha = 1
        }
    }

    private func setRatio(_ aspect: Double) {
        ratio?.isActive = false
        ratio = imageView.widthAnchor.constraint(
            equalTo: imageView.heightAnchor, multiplier: CGFloat(PictureShape.shape(of: aspect)))
        ratio?.priority = UILayoutPriority(998)
        ratio?.isActive = true
    }

    private func showFailure(_ file: FileReference) {
        stopShimmer()
        failure.isHidden = false
        failure.text = String(localized: "Couldn't load \(file.displayName)")
        ratio?.isActive = false
        ratio = imageView.widthAnchor.constraint(equalTo: imageView.heightAnchor, multiplier: 1.9)
        ratio?.priority = UILayoutPriority(998)
        ratio?.isActive = true
    }

    /// The wait for the pixels. A picture whose shape is already known from its header takes its
    /// final frame now, so the row is the height it will keep and nothing moves when the thumbnail
    /// lands; one fetched from the server holds a placeholder frame until its bytes arrive.
    private func startShimmer(aspect: Double? = nil) {
        shimmer.isHidden = false
        slideShimmer()
        setRatio(aspect ?? PictureShape.placeholderAspect)
    }

    /// The wait's own motion, laid on apart from the shape it waits in, so a reader who changes
    /// their mind about movement while the bytes are still coming re-decides the motion and leaves
    /// the bubble's size exactly where it was. Whether it moves at all is the vocabulary's to say.
    private func slideShimmer() {
        let slide = CABasicAnimation(keyPath: "locations")
        slide.fromValue = [-1.0, -0.5, 0.0]
        slide.toValue = [1.0, 1.5, 2.0]
        slide.duration = 1.1
        slide.repeatCount = .infinity
        shimmer.locations = [0.0, 0.5, 1.0]
        shimmer.setRepeatingMotion(slide, forKey: "shimmer")
    }

    /// Reads the reader's mind again when they change it mid-download. A bubble whose picture has
    /// already landed is left alone: there is no wait left to draw.
    @objc private func retuneShimmer() {
        guard !shimmer.isHidden else { return }
        slideShimmer()
    }

    private func stopShimmer() {
        shimmer.removeAnimation(forKey: "shimmer")
        shimmer.isHidden = true
    }

    @objc private func handleTap() {
        guard let image = imageView.image else { return }
        Theme.Haptics.tap()
        delegate?.imageBubbleCell(self, didTap: image, from: imageView)
    }
}

extension ImageBubbleCell: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let payload, let delegate else { return nil }
        window?.endEditing(true)
        return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) {
            [weak self] _ in
            guard let self else { return nil }
            return delegate.imageBubbleCell(self, menuFor: payload)
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: NSCopying
    ) -> UITargetedPreview? {
        preview()
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        dismissalPreviewForItemWithIdentifier identifier: NSCopying
    ) -> UITargetedPreview? {
        preview()
    }

    private func preview() -> UITargetedPreview? {
        guard imageView.image != nil else { return nil }
        let parameters = UIPreviewParameters()
        parameters.visiblePath = UIBezierPath(
            roundedRect: imageView.bounds, cornerRadius: Theme.Radius.bubble)
        return UITargetedPreview(view: imageView, parameters: parameters)
    }
}

extension ImageBubbleCell: UIDragInteractionDelegate {
    func dragInteraction(
        _ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession
    ) -> [UIDragItem] {
        guard let payload else { return [] }
        let provider = Self.provider(of: payload, using: backend)
        provider.suggestedName = payload.exportFilename
        let item = UIDragItem(itemProvider: provider)
        item.localObject = payload.image
        return item.itemProvider.registeredTypeIdentifiers.isEmpty ? [] : [item]
    }

    /// The picture's own file, fetched only once it has been dropped somewhere that takes it.
    private static func provider(of payload: ImagePayload, using backend: (any CodingAgentBackend)?)
        -> NSItemProvider
    {
        guard payload.data == nil, payload.file != nil, let backend else {
            return NSItemProvider(object: payload.image)
        }
        let provider = NSItemProvider()
        provider.registerDataRepresentation(
            forTypeIdentifier: payload.type.identifier, visibility: .all
        ) { done in
            Task { @MainActor in
                let whole = await AttachmentImageStore.shared.whole(payload, using: backend)
                done(whole?.exportData, whole == nil ? CocoaError(.fileReadUnknown) : nil)
            }
            return nil
        }
        return provider
    }

    func dragInteraction(
        _ interaction: UIDragInteraction, previewForLifting item: UIDragItem,
        session: any UIDragSession
    ) -> UITargetedDragPreview? {
        let parameters = UIDragPreviewParameters()
        parameters.visiblePath = UIBezierPath(
            roundedRect: imageView.bounds, cornerRadius: Theme.Radius.bubble)
        return UITargetedDragPreview(view: imageView, parameters: parameters)
    }
}
