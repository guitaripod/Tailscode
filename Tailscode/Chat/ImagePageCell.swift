import CodingAgentKit
import TailscodeCore
import UIKit
import VisionKit

/// One page of the viewer: a zoomable picture that loads its own bytes and,
/// once it has them, offers the text inside it up for selection.
final class ImagePageCell: UICollectionViewCell {
    static let reuseID = "ImagePageCell"

    private let scrollView = UIScrollView()
    private let imageView = UIImageView()
    private let spinner = ActivityBadgeView(pointSize: 28)
    private let failure = UILabel()
    private let analysisInteraction = ImageAnalysisInteraction()
    private var token = UUID()
    private var liveTextRequested = false
    /// What was read in the picture, kept beside it until its words are asked for.
    private var analysis: ImageAnalysis?
    /// Where the page before this one stood, taken up once this one's picture is laid out.
    private var standing: Standing?

    private(set) var image: UIImage?
    private(set) var data: Data?
    var onSingleTap: (() -> Void)?
    var onLoaded: ((_ hasText: Bool) -> Void)?
    /// Two fingers have taken the picture.
    var onPinch: (() -> Void)?

    /// Whether what is drawn is a small copy standing in for a file that is gone.
    private(set) var isKeptCopy = false
    /// Whether what is drawn is the picture itself rather than its small copy.
    private(set) var isWhole = false

    /// How far a page is zoomed and what of it is in the middle, as shares of its picture: what two
    /// versions of one picture are compared by.
    struct Standing {
        let zoom: CGFloat
        let centre: CGPoint
    }

    var isZoomed: Bool { scrollView.zoomScale > scrollView.minimumZoomScale + 0.01 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        scrollView.delegate = self
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .scrollableAxes
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.bouncesZoom = true
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        contentView.addSubview(scrollView)

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scrollView.addSubview(imageView)

        spinner.overrideColor = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(spinner)

        failure.font = Theme.Ramp.font(.panelLabel)
        failure.textColor = UIColor.white.withAlphaComponent(0.7)
        failure.textAlignment = .center
        failure.numberOfLines = 3
        failure.isHidden = true
        failure.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(failure)

        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            failure.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            failure.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            failure.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor, constant: Theme.Spacing.xl),
            failure.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.xl),
        ])

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)
        let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap))
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard scrollView.frame != contentView.bounds else { return }
        scrollView.frame = contentView.bounds
        layoutImage()
        guard image != nil, let standing else { return }
        self.standing = nil
        stand(standing)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        token = UUID()
        image = nil
        data = nil
        isKeptCopy = false
        isWhole = false
        standing = nil
        imageView.image = nil
        analysis = nil
        offerText()
        failure.isHidden = true
        spinner.working(false)
        scrollView.zoomScale = 1
        onSingleTap = nil
        onLoaded = nil
        onPinch = nil
    }

    /// Decoded before it is drawn and off the main thread, so a page turn never waits on a picture of
    /// many megapixels.
    private nonisolated static func decode(_ bytes: Data?) async -> UIImage? {
        guard let bytes else { return nil }
        return await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: bytes) else { return nil }
            return image.preparingForDisplay() ?? image
        }.value
    }

    /// Shows a page's picture: at once where this device has it whole, else its small copy while the
    /// whole one is on its way. `isPassing` says the pages are being run through, so one only passed
    /// is not fetched.
    func configure(
        _ item: GalleryImage, backend: (any CodingAgentBackend)?,
        fetch: ImageViewerViewController.Fetch? = nil, liveText: Bool, standing: Standing? = nil,
        isPassing: Bool = false
    ) {
        liveTextRequested = liveText
        self.standing = standing
        let store = AttachmentImageStore.shared
        if let cached = store.cached(item.file) {
            show(cached, data: store.cachedData(item.file) ?? item.localData)
            return
        }
        if let local = item.localData, let decoded = UIImage(data: local) {
            store.store(decoded, for: item.file, data: local)
            show(decoded, data: local)
            return
        }
        let small = store.standIn(for: item.file)
        if let small { place(small) }
        guard fetch != nil || backend != nil else {
            fail(item, small: small)
            return
        }
        if small == nil { spinner.working(true, spoken: String(localized: "Loading the picture")) }
        let token = self.token
        Task { [weak self] in
            if isPassing { try? await Task.sleep(for: .milliseconds(140)) }
            guard self?.token == token else { return }
            let loaded = await Self.load(item, backend: backend, fetch: fetch)
            guard let self, self.token == token else { return }
            guard let loaded else {
                self.fail(item, small: store.standIn(for: item.file) ?? small)
                return
            }
            self.show(loaded, data: store.cachedData(item.file))
        }
    }

    private static func load(
        _ item: GalleryImage, backend: (any CodingAgentBackend)?, fetch: ImageViewerViewController.Fetch?
    ) async -> UIImage? {
        let store = AttachmentImageStore.shared
        guard let fetch else {
            guard let backend else { return nil }
            return await store.image(for: item.file, using: backend)
        }
        let bytes = await fetch(item)
        guard let bytes, let decoded = await decode(bytes) else { return nil }
        store.store(decoded, for: item.file, data: bytes)
        return decoded
    }

    /// The whole picture cannot be had. Its small copy stays and is the picture from here on, to be
    /// saved and shared like any; with none there is only the reason.
    private func fail(_ item: GalleryImage, small: UIImage?) {
        spinner.working(false)
        let isGone = AttachmentImageStore.shared.isGone(item.file)
        if let small {
            show(small, data: nil, isWhole: false)
            isKeptCopy = isGone
            onLoaded?(false)
            return
        }
        failure.text = isGone ? ViewerWords.missing : String(localized: "Couldn't load \(item.filename)")
        failure.isHidden = false
        onLoaded?(false)
    }

    private func show(_ image: UIImage, data: Data?, isWhole: Bool = true) {
        self.isWhole = isWhole
        spinner.working(false)
        failure.isHidden = true
        self.data = data
        place(image)
        onLoaded?(false)
        analyze(image)
    }

    /// Draws a picture where the page stands. The whole one taking its small copy's place keeps the
    /// zoom and the spot a hand has already moved the page to.
    private func place(_ image: UIImage) {
        let before = self.image == nil ? nil : self.standingNow
        self.image = image
        imageView.image = image
        layoutImage()
        guard let taken = standing ?? before, scrollView.bounds.width > 0 else { return }
        standing = nil
        stand(taken)
    }

    var standingNow: Standing? {
        let size = scrollView.contentSize
        guard isZoomed, size.width > 0, size.height > 0 else { return nil }
        let middle = CGPoint(
            x: scrollView.contentOffset.x + scrollView.bounds.width / 2,
            y: scrollView.contentOffset.y + scrollView.bounds.height / 2)
        return Standing(
            zoom: scrollView.zoomScale, centre: CGPoint(x: middle.x / size.width, y: middle.y / size.height))
    }

    private func stand(_ standing: Standing) {
        scrollView.setZoomScale(min(standing.zoom, scrollView.maximumZoomScale), animated: false)
        centerImage()
        let size = scrollView.contentSize, inset = scrollView.contentInset
        func held(_ value: CGFloat, _ extent: CGFloat, _ room: CGFloat, _ before: CGFloat, _ after: CGFloat) -> CGFloat {
            min(max(value * extent - room / 2, -before), max(-before, extent - room + after))
        }
        scrollView.contentOffset = CGPoint(
            x: held(standing.centre.x, size.width, scrollView.bounds.width, inset.left, inset.right),
            y: held(standing.centre.y, size.height, scrollView.bounds.height, inset.top, inset.bottom))
    }

    /// Lays the picture out aspect-fit and lets it zoom to its own pixels — a
    /// screenshot of code is unreadable at fit scale and exact at 1:1.
    private func layoutImage() {
        guard let image, scrollView.bounds.width > 0 else { return }
        let target = Self.fitted(image.size, in: scrollView.bounds.size)
        scrollView.zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: target)
        scrollView.contentSize = target
        let pixels = image.size.width * image.scale
        scrollView.maximumZoomScale = min(max(4, pixels / max(target.width, 1)), 12)
        centerImage()
    }

    private func centerImage() {
        let horizontal = max(0, (scrollView.bounds.width - scrollView.contentSize.width) / 2)
        let vertical = max(0, (scrollView.bounds.height - scrollView.contentSize.height) / 2)
        let inset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        if scrollView.contentInset != inset { scrollView.contentInset = inset }
    }

    private static func fitted(_ size: CGSize, in bounds: CGSize) -> CGSize {
        let aspect = size.width / max(size.height, 1)
        var width = bounds.width
        var height = width / max(aspect, 0.0001)
        if height > bounds.height {
            height = bounds.height
            width = height * aspect
        }
        return CGSize(width: width, height: height)
    }

    /// Where a page as large as `bounds` draws a picture of this size at rest.
    static func fittedFrame(of size: CGSize, in bounds: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let fitted = Self.fitted(size, in: bounds)
        return CGRect(
            x: (bounds.width - fitted.width) / 2, y: (bounds.height - fitted.height) / 2,
            width: fitted.width, height: fitted.height)
    }

    func imageFrame(in view: UIView) -> CGRect {
        scrollView.convert(imageView.frame, to: view)
    }

    func resetZoom() {
        guard isZoomed else { return }
        scrollView.setZoomScale(scrollView.minimumZoomScale, animated: false)
        centerImage()
    }

    /// Live Text is offered rather than imposed: analysis runs as soon as the
    /// picture lands so the button can appear, but selection only turns on when
    /// it is asked for — otherwise a drag across a screenshot selects words
    /// instead of dismissing the viewer. A page only passed is not read, and one a hand is moving is
    /// read once it rests.
    private func analyze(_ image: UIImage) {
        guard ImageAnalyzer.isSupported else { return }
        let token = self.token
        Task { [weak self] in
            repeat { try? await Task.sleep(for: .milliseconds(300)) } while self?.token == token && self?.isMoving == true
            guard self?.token == token else { return }
            let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
            let analysis = try? await ImageAnalyzer().analyze(image, configuration: configuration)
            guard let self, self.token == token else { return }
            guard let analysis, analysis.hasResults(for: .text) else { return }
            self.analysis = analysis
            self.offerText()
            self.onLoaded?(true)
        }
    }

    func setLiveText(_ enabled: Bool) {
        liveTextRequested = enabled
        offerText()
    }

    private var isMoving: Bool {
        scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating || scrollView.isZooming
            || scrollView.isZoomBouncing
    }

    /// Lays the words over the picture while they are asked for, and takes them off it otherwise: they
    /// are laid out again at every step of a zoom, which doubled what a frame of a pinch cost.
    private func offerText() {
        let wanted = liveTextRequested && analysis != nil
        analysisInteraction.analysis = wanted ? analysis : nil
        analysisInteraction.preferredInteractionTypes = wanted ? .textSelection : []
        guard wanted != (analysisInteraction.view != nil) else { return }
        if wanted {
            imageView.addInteraction(analysisInteraction)
        } else {
            imageView.removeInteraction(analysisInteraction)
        }
    }

    @objc private func handleSingleTap() {
        onSingleTap?()
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if isZoomed {
            scrollView.setZoomScale(scrollView.minimumZoomScale, animated: true)
            return
        }
        let point = gesture.location(in: imageView)
        let scale = min(scrollView.maximumZoomScale, 3)
        let size = CGSize(
            width: scrollView.bounds.width / scale, height: scrollView.bounds.height / scale)
        scrollView.zoom(
            to: CGRect(
                x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width,
                height: size.height),
            animated: true)
    }
}

extension ImagePageCell: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        guard scrollView.pinchGestureRecognizer?.state == .began || scrollView.pinchGestureRecognizer?.state == .changed
        else { return }
        onPinch?()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
        MotionQuiet.shared.hold(for: 0.15)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if isMoving { MotionQuiet.shared.hold(for: 0.15) }
    }
}
