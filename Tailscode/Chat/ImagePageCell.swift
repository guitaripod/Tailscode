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

    private(set) var image: UIImage?
    private(set) var data: Data?
    var onSingleTap: (() -> Void)?
    var onLoaded: ((_ hasText: Bool) -> Void)?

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
        imageView.addInteraction(analysisInteraction)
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
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        token = UUID()
        image = nil
        data = nil
        imageView.image = nil
        analysisInteraction.analysis = nil
        analysisInteraction.preferredInteractionTypes = []
        failure.isHidden = true
        spinner.working(false)
        scrollView.zoomScale = 1
        onSingleTap = nil
        onLoaded = nil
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

    func configure(
        _ item: GalleryImage, backend: (any CodingAgentBackend)?,
        fetch: ImageViewerViewController.Fetch? = nil, liveText: Bool
    ) {
        liveTextRequested = liveText
        if let cached = AttachmentImageStore.shared.cached(item.file) {
            show(cached, data: AttachmentImageStore.shared.cachedData(item.file) ?? item.localData)
            return
        }
        if let local = item.localData, let decoded = UIImage(data: local) {
            AttachmentImageStore.shared.store(decoded, for: item.file, data: local)
            show(decoded, data: local)
            return
        }
        if let fetch {
            spinner.working(true, spoken: String(localized: "Loading the picture"))
            let token = self.token
            Task { [weak self] in
                let bytes = await fetch(item)
                let decoded = await Self.decode(bytes)
                guard let self, self.token == token else { return }
                self.spinner.working(false)
                guard let bytes, let decoded else {
                    self.failure.text = String(localized: "Couldn't load \(item.filename)")
                    self.failure.isHidden = false
                    return
                }
                AttachmentImageStore.shared.store(decoded, for: item.file, data: bytes)
                self.show(decoded, data: bytes)
            }
            return
        }
        guard let backend else {
            failure.text = String(localized: "Couldn't load \(item.filename)")
            failure.isHidden = false
            return
        }
        spinner.working(true, spoken: String(localized: "Loading the picture"))
        let token = self.token
        Task { [weak self] in
            let loaded = await AttachmentImageStore.shared.image(for: item.file, using: backend)
            guard let self, self.token == token else { return }
            self.spinner.working(false)
            guard let loaded else {
                self.failure.text = String(localized: "Couldn't load \(item.filename)")
                self.failure.isHidden = false
                return
            }
            self.show(loaded, data: AttachmentImageStore.shared.cachedData(item.file))
        }
    }

    private func show(_ image: UIImage, data: Data?) {
        spinner.working(false)
        failure.isHidden = true
        self.image = image
        self.data = data
        imageView.image = image
        layoutImage()
        onLoaded?(false)
        analyze(image)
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
        scrollView.contentInset = UIEdgeInsets(
            top: vertical, left: horizontal, bottom: vertical, right: horizontal)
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
    /// instead of dismissing the viewer.
    private func analyze(_ image: UIImage) {
        guard ImageAnalyzer.isSupported else { return }
        let token = self.token
        Task { [weak self] in
            let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
            let analysis = try? await ImageAnalyzer().analyze(image, configuration: configuration)
            guard let self, self.token == token else { return }
            self.analysisInteraction.analysis = analysis
            let hasText = analysis?.hasResults(for: .text) == true
            if hasText, self.liveTextRequested {
                self.analysisInteraction.preferredInteractionTypes = .textSelection
            }
            guard hasText else { return }
            self.onLoaded?(true)
        }
    }

    func setLiveText(_ enabled: Bool) {
        liveTextRequested = enabled
        analysisInteraction.preferredInteractionTypes = enabled ? .textSelection : []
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

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerImage()
    }
}
