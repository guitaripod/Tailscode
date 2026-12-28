import ImageIO
import QuickLookThumbnailing
import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// The top of the sheet: what arrived, drawn as itself, on a card in the colour of its kind. One
/// thing stands beside its name, its kind and its size; several stand in a strip over one line that
/// counts them; words show how they begin. One picture or clip by itself has the way to the Studio
/// under it.
@MainActor
final class HandoffPreviewCell: UICollectionViewCell {
    private let strip = UIStackView()
    private let scroller = UIScrollView()
    private let lone = UIView()
    private let headline = UILabel()
    private let detail = UILabel()
    private let glimpse = UILabel()
    private let leftBehind = UILabel()
    private let studio = UIStackView()
    private let head = UIStackView()
    private let ground = HandoffGroundView()
    private var loads: [Task<Void, Never>] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        style(headline, .cardTitle, Theme.Color.label, lines: 2)
        headline.lineBreakMode = .byTruncatingMiddle
        style(detail, .panelFootnote, Theme.Color.secondaryLabel, lines: 0)
        style(glimpse, .panelFootnote, Theme.Color.secondaryLabel, lines: 3)
        style(leftBehind, .panelFootnote, Theme.Color.warning, lines: 0)
        strip.spacing = Theme.Spacing.s
        strip.translatesAutoresizingMaskIntoConstraints = false
        scroller.showsHorizontalScrollIndicator = false
        scroller.clipsToBounds = false
        scroller.addSubview(strip)
        let words = UIStackView(arrangedSubviews: [headline, detail, glimpse])
        words.axis = .vertical
        words.spacing = Theme.Spacing.xs
        head.addArrangedSubview(lone)
        head.addArrangedSubview(words)
        head.alignment = .center
        head.spacing = Theme.Spacing.m
        studio.spacing = Theme.Spacing.s
        studio.distribution = .fillEqually
        let column = UIStackView(arrangedSubviews: [scroller, head, leftBehind, studio])
        column.axis = .vertical
        column.spacing = Theme.Spacing.m
        column.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(column)
        contentView.clipsToBounds = true
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Theme.Spacing.m),
            column.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.m),
            column.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.m),
            column.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Theme.Spacing.m),
            strip.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor),
            strip.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
            strip.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor),
            strip.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor),
            strip.heightAnchor.constraint(equalTo: scroller.frameLayoutGuide.heightAnchor),
            scroller.heightAnchor.constraint(equalToConstant: Self.tile),
        ])
        var background = UIBackgroundConfiguration.listCell()
        background.backgroundColor = Theme.Color.groupedSurface
        background.customView = ground
        backgroundConfiguration = background
        isAccessibilityElement = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static let tile: CGFloat = 76

    private func style(_ label: UILabel, _ role: TypeRole, _ color: UIColor, lines: Int) {
        label.font = Theme.Ramp.font(role)
        label.textColor = color
        label.numberOfLines = lines
        label.adjustsFontForContentSizeCategory = true
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loads.forEach { $0.cancel() }
        loads = []
    }

    func show(_ handoff: Handoff, onStudio: @escaping @MainActor (StudioErrand) -> Void) {
        loads.forEach { $0.cancel() }
        loads = []
        ground.tint = handoff.tint
        (strip.arrangedSubviews + lone.subviews).forEach { $0.removeFromSuperview() }
        let isStrip = handoff.files.count > 1
        scroller.isHidden = !isStrip
        lone.isHidden = isStrip
        if isStrip {
            handoff.files.prefix(12).forEach { strip.addArrangedSubview(tile(for: $0, named: true)) }
        } else {
            stand(handoff.files.first.map { tile(for: $0, named: false) } ?? plate(symbol: handoff.symbol, tint: handoff.tint))
        }
        headline.text = handoff.headline
        detail.text = handoff.detail
        detail.isHidden = handoff.detail == nil
        glimpse.text = handoff.words.map(Self.glimpse)
        glimpse.isHidden = handoff.words == nil
        leftBehind.text = handoff.leftLine
        leftBehind.isHidden = handoff.leftLine == nil
        accessibilityLabel = [handoff.headline, handoff.detail, glimpse.text, handoff.leftLine].compactMap { $0 }
            .joined(separator: ", ")
        offer(handoff.studioErrands, act: onStudio)
    }

    private func stand(_ view: UIView) {
        lone.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: lone.topAnchor),
            view.bottomAnchor.constraint(equalTo: lone.bottomAnchor),
            view.leadingAnchor.constraint(equalTo: lone.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: lone.trailingAnchor),
        ])
    }

    /// Side by side while both titles fit, and one under the other at the largest type. They wear
    /// the Studio's own colour, the one its row in the sidebar wears.
    private func offer(_ errands: [StudioErrand], act: @escaping @MainActor (StudioErrand) -> Void) {
        studio.arrangedSubviews.forEach { $0.removeFromSuperview() }
        studio.isHidden = errands.isEmpty
        studio.axis = traitCollection.preferredContentSizeCategory >= .extraExtraLarge ? .vertical : .horizontal
        let tint = SidebarOutline.tint(of: .studio)
        for errand in errands {
            var look = UIButton.Configuration.tinted()
            look.title = errand.title
            look.image = UIImage(systemName: errand.symbol)
            look.imagePadding = 6
            look.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
            look.baseForegroundColor = tint
            look.baseBackgroundColor = tint
            look.cornerStyle = .capsule
            look.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
            look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { words in
                var words = words
                words.font = Theme.Ramp.font(.panelFootnote)
                return words
            }
            studio.addArrangedSubview(
                UIButton(configuration: look, primaryAction: UIAction { _ in act(errand) }))
        }
        accessibilityCustomActions = errands.map { errand in
            UIAccessibilityCustomAction(name: errand.title) { _ in
                act(errand)
                return true
            }
        }
    }

    private static func glimpse(_ words: String) -> String {
        words.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// - Parameter name: what is written under the symbol, for a file nothing else on the card names.
    private func plate(symbol: String, tint: UIColor, name: String? = nil) -> UIView {
        let frame = UIView()
        frame.backgroundColor = HandoffTileCell.wash(tint, 0.24)
        frame.layer.cornerRadius = Theme.Radius.control
        frame.layer.cornerCurve = .continuous
        frame.clipsToBounds = true
        frame.translatesAutoresizingMaskIntoConstraints = false
        let mark = UIImageView(image: UIImage(systemName: symbol))
        mark.tintColor = tint
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: name == nil ? 28 : 22, weight: .medium)
        let caption = UILabel()
        caption.text = name
        caption.isHidden = name == nil
        caption.font = Theme.Font.capped(.caption2, maximum: 13)
        caption.textColor = Theme.Color.label
        caption.lineBreakMode = .byTruncatingMiddle
        caption.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [mark, caption])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.xs
        stack.translatesAutoresizingMaskIntoConstraints = false
        frame.addSubview(stack)
        NSLayoutConstraint.activate([
            frame.heightAnchor.constraint(equalToConstant: Self.tile),
            frame.widthAnchor.constraint(equalToConstant: name == nil ? Self.tile : Self.tile * 1.35),
            stack.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: frame.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: frame.widthAnchor, constant: -Theme.Spacing.s),
        ])
        return frame
    }

    /// The file's kind at once, and its picture, frame or first page over it as soon as it is read.
    /// A file of plain words keeps its symbol, because a page of small print says less than its name.
    private func tile(for file: URL, named: Bool) -> UIView {
        let type = UTType(filenameExtension: file.pathExtension)
        let isImage = type?.conforms(to: .image) == true
        let isFilm = type?.conforms(to: .movie) == true
        let hasFace = isImage || isFilm || type?.conforms(to: .pdf) == true || type?.conforms(to: .presentation) == true
        let frame = plate(
            symbol: Handoff.symbol(for: type), tint: Handoff.tint(for: type),
            name: named && !hasFace ? file.lastPathComponent : nil)
        guard hasFace else { return frame }
        let picture = UIImageView()
        picture.contentMode = .scaleAspectFill
        picture.translatesAutoresizingMaskIntoConstraints = false
        frame.addSubview(picture)
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: frame.topAnchor),
            picture.bottomAnchor.constraint(equalTo: frame.bottomAnchor),
            picture.leadingAnchor.constraint(equalTo: frame.leadingAnchor),
            picture.trailingAnchor.constraint(equalTo: frame.trailingAnchor),
        ])
        let scale = max(1, traitCollection.displayScale)
        let pixels = Self.tile * scale * 2
        loads.append(
            Task { [weak picture] in
                let thumbnail =
                    isImage
                    ? await Task.detached(priority: .userInitiated) {
                        Self.thumbnail(of: file, side: pixels)
                    }.value
                    : await Self.firstPage(of: file, scale: scale)
                guard !Task.isCancelled, let thumbnail, let picture else { return }
                if !isImage { picture.backgroundColor = .white }
                picture.image = thumbnail
                if isFilm { Self.markPlayable(picture) }
            })
        return frame
    }

    private static func markPlayable(_ picture: UIImageView) {
        let play = UIImageView(image: UIImage(systemName: "play.circle.fill"))
        play.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 26)
            .applying(UIImage.SymbolConfiguration(paletteColors: [.white, .black.withAlphaComponent(0.45)]))
        play.translatesAutoresizingMaskIntoConstraints = false
        picture.addSubview(play)
        NSLayoutConstraint.activate([
            play.centerXAnchor.constraint(equalTo: picture.centerXAnchor),
            play.centerYAnchor.constraint(equalTo: picture.centerYAnchor),
        ])
    }

    private static func firstPage(of file: URL, scale: CGFloat) async -> UIImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: file, size: CGSize(width: tile * 1.4, height: tile * 1.4), scale: scale,
            representationTypes: .thumbnail)
        return try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).uiImage
    }

    nonisolated private static func thumbnail(of file: URL, side: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(UIImage.init)
    }
}

/// The card's ground: the raised surface with the colour of what arrived falling across it from the
/// corner the thing itself stands in.
@MainActor
private final class HandoffGroundView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    var tint = Theme.Color.accent { didSet { paint() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        if let gradient = layer as? CAGradientLayer {
            gradient.startPoint = CGPoint(x: 0, y: 0)
            gradient.endPoint = CGPoint(x: 1, y: 1)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self, ThemeIdentityTrait.self]) {
            (view: HandoffGroundView, _) in view.paint()
        }
        paint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func paint() {
        (layer as? CAGradientLayer)?.colors = [0.30, 0.06].map {
            HandoffTileCell.wash(tint, $0).resolvedColor(with: traitCollection).cgColor
        }
    }
}
