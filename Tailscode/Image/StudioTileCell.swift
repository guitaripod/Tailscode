import TailscodeCore
import UIKit

/// One tile of the pictures' shelf, from the press that asked for it to the file the machine keeps.
///
/// A render and the picture it becomes are one tile, so nothing is swapped when it lands: the sketch
/// it wore gives way to the picture in the same place. Until then it says what it is waiting for, how
/// far the sampler has got, or that it did not come. The one on the stage is framed in the accent,
/// and one that landed while something else was there wears a dot until it is looked at.
final class StudioTileCell: UICollectionViewCell {
    struct Content {
        let id: String
        var words: String
        /// The machine's own file, once it keeps one.
        var item: ImageGenLibraryItem?
        /// Where this device already holds the bytes.
        var path: String?
        /// What a render wears while it is one.
        var face: StudioTileFace?
        /// What a render is doing, for somebody who hears the shelf rather than sees it.
        var line: String?
        var isSelected = false
        var isUnseen = false
        /// Who painted it, on a shelf that has somebody else's beside it.
        var painter: PaintSource?
    }

    private let picture = UIImageView()
    private let placeholder = UIImageView()
    private let badge = ActivityBadgeView(pointSize: 18)
    private let ring = UIView()
    private let dot = UIView()
    private let maker = UIImageView()
    private let step = UILabel()
    private let track = UIView()
    private let fill = UIView()
    private var content: Content?
    private var token = UUID()
    /// The picture whose own pixels the tile is wearing, which a sketch never is.
    private var drawnID: String?
    /// The machine's file the tile is waiting for a small copy of.
    private var awaited: ImageGenLibraryItem?
    /// Which telling of the shelf the tile shows, so one that is asked to draw the same again does not.
    var telling: Int?

    private static let dotSide: CGFloat = 11
    private static let makerSide: CGFloat = 18
    private static let emptyMark = mark("photo")
    private static let failedMark = mark("exclamationmark.triangle")
    private static let restingMark = mark("clock")

    /// Who painted it, as the corner of a tile wears it.
    private static func makerMark(_ painter: PaintSource) -> UIImage? {
        UIImage(
            systemName: painter == .cloud ? painter.symbol + ".fill" : painter.symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 9, weight: .semibold))
    }

    private static func mark(_ name: String) -> UIImage? {
        UIImage(
            systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .light))
    }

    /// How thick the accent ring is on the picture that is on the stage. A small tile wears a finer one,
    /// because a ring that eats a fifth of the picture stops being a mark and becomes a frame.
    private static func ringWidth(on side: CGFloat) -> CGFloat { side < 100 ? 2 : 3 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme.Color.reasoningBackground
        contentView.layer.cornerRadius = 7
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        picture.contentMode = .scaleAspectFill
        picture.isAccessibilityElement = false
        placeholder.contentMode = .center
        ring.layer.cornerRadius = 7
        ring.layer.cornerCurve = .continuous
        ring.isUserInteractionEnabled = false
        ring.isHidden = true
        dot.backgroundColor = Theme.Color.accent
        dot.layer.cornerRadius = Self.dotSide / 2
        dot.layer.borderWidth = 1.5
        dot.isHidden = true
        step.numberOfLines = 1
        step.textAlignment = .center
        step.layer.cornerRadius = 7
        step.layer.masksToBounds = true
        step.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        step.isAccessibilityElement = false
        track.backgroundColor = Theme.Color.separator
        fill.backgroundColor = Theme.Color.accent
        maker.tintColor = .white
        maker.contentMode = .center
        maker.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        maker.layer.cornerRadius = Self.makerSide / 2
        maker.isHidden = true
        [placeholder, picture, badge, step, track, fill, ring, dot, maker].forEach(contentView.addSubview)
        isAccessibilityElement = true
        accessibilityTraits = [.image, .button]
        answersPointer(cornerRadius: 7)
        repaintsLayers()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { contentView.showsPress(isHighlighted) }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        token = UUID()
        content = nil
        drawnID = nil
        awaited = nil
        telling = nil
        picture.image = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let bounds = contentView.bounds
        picture.frame = bounds
        placeholder.frame = bounds
        layOutMarks(in: bounds)
    }

    /// Places the marks a tile wears, and only those: a tile between two sizes is laid out on every frame,
    /// and most wear none.
    private func layOutMarks(in bounds: CGRect) {
        if !ring.isHidden {
            ring.frame = bounds
            ring.layer.borderWidth = Self.ringWidth(on: bounds.width)
            ring.layer.borderColor = Theme.Color.accent.cgColor
        }
        if !dot.isHidden {
            dot.layer.borderColor = Theme.Color.groupedBackground.cgColor
            dot.frame = CGRect(
                x: bounds.maxX - Self.dotSide - 4, y: 4, width: Self.dotSide, height: Self.dotSide)
        }
        if !maker.isHidden {
            maker.frame = CGRect(
                x: 4, y: bounds.maxY - Self.makerSide - 4, width: Self.makerSide, height: Self.makerSide)
        }
        if !badge.isHidden {
            badge.frame = CGRect(x: 0, y: 0, width: 28, height: 28)
            badge.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        if !step.isHidden {
            let size = step.sizeThatFits(CGSize(width: bounds.width, height: 16))
            step.frame = CGRect(x: 4, y: 4, width: min(bounds.width - 8, size.width + 8), height: 14)
        }
        if !track.isHidden {
            track.frame = CGRect(x: 0, y: bounds.height - 3, width: bounds.width, height: 3)
            let share = CGFloat(content?.face?.fraction ?? 0)
            fill.frame = CGRect(x: 0, y: bounds.height - 3, width: bounds.width * share, height: 3)
        }
    }

    func apply(_ next: Content, library: ImageLibrary) {
        if next.id != content?.id {
            leave(library)
            token = UUID()
            drawnID = nil
            picture.image = nil
        }
        content = next
        ring.isHidden = !next.isSelected
        dot.isHidden = !next.isUnseen
        if let painter = next.painter { maker.image = Self.makerMark(painter) }
        maker.isHidden = next.painter == nil
        speak(next)
        wear(next.face)
        if next.face == nil { load(next, from: library) }
        setNeedsLayout()
    }

    private func speak(_ next: Content) {
        accessibilityLabel = next.words.isEmpty ? next.item?.filename : next.words
        accessibilityValue = next.line
        var traits: UIAccessibilityTraits = [.image, .button]
        if next.isSelected { traits.insert(.selected) }
        if next.face?.isFailed == false { traits.insert(.updatesFrequently) }
        accessibilityTraits = traits
    }

    /// The marks of a render, or none of them once there is a picture.
    private func wear(_ face: StudioTileFace?) {
        let failed = face?.isFailed == true
        let waiting = face != nil && !failed && face?.sketch == nil
        badge.isHidden = !waiting || face?.rests == true
        badge.activity = badge.isHidden ? nil : .working
        step.isHidden = face?.badge == nil
        if let words = face?.badge {
            step.attributedText = NSAttributedString(string: words, attributes: StudioBadge.attributes)
        }
        track.isHidden = face?.fraction == nil
        fill.isHidden = track.isHidden
        placeholder.isHidden = !badge.isHidden
        let refused = face?.isRefused == true ? face?.symbol : nil
        placeholder.tintColor = failed && refused == nil ? Theme.Color.danger : Theme.Color.tertiaryLabel
        placeholder.image =
            failed ? refused.flatMap(Self.mark) ?? Self.failedMark : face?.rests == true ? Self.restingMark : Self.emptyMark
        guard let face else { return }
        drawnID = nil
        if let sketch = face.sketch {
            picture.image = UIImage(cgImage: sketch)
        } else if failed || picture.image != nil {
            picture.image = nil
        }
    }

    /// The tile's own small copy: the one in memory, else the file this device already holds, else
    /// the machine's. A sketch stays where it is until that is here to take its place.
    private func load(_ next: Content, from library: ImageLibrary) {
        guard drawnID != next.id else { return }
        if let item = next.item, let held = library.cachedThumbnail(of: item) {
            drawnID = next.id
            picture.image = held
            return
        }
        guard awaited == nil || awaited != next.item else { return }
        awaited = next.path?.isEmpty == false ? nil : next.item
        token = UUID()
        let mine = token
        Task { [weak self] in
            let image = await Self.small(next, from: library)
            guard let self, self.token == mine else { return }
            self.awaited = nil
            guard let image else { return }
            self.drawnID = next.id
            UIView.transition(with: self.picture, duration: 0.18, options: .transitionCrossDissolve) {
                self.picture.image = image
            }
        }
    }

    /// The tile has gone out of sight, and what it was still waiting for with it.
    func leave(_ library: ImageLibrary) {
        telling = nil
        guard let awaited else { return }
        self.awaited = nil
        token = UUID()
        library.abandon(awaited)
    }

    private static func small(_ content: Content, from library: ImageLibrary) async -> UIImage? {
        await small(item: content.item, path: content.path, from: library)
    }

    /// A picture of the shelf at a tile's size: from the file on this device, else the library's.
    static func small(item: ImageGenLibraryItem?, path: String?, from library: ImageLibrary) async -> UIImage? {
        if let path, !path.isEmpty,
            let image = await Task.detached(priority: .userInitiated, operation: {
                FileManager.default.contents(atPath: path).flatMap {
                    ImageLibrary.downsample($0, longestSide: ImageLibrary.tileSide)
                }
            }).value
        {
            return UIImage(cgImage: image)
        }
        guard let item else { return nil }
        return await library.thumbnail(of: item)
    }

    /// Where the picture is and what it looks like, for a drag or a viewer that leaves from here.
    var standing: UIImage? { picture.image }
}

extension StudioTileCell.Content {
    /// A tile of the shelf as the studio knows it.
    @MainActor
    init(_ entry: StudioShelfEntry, in studio: ImageStudio, selected: String?) {
        self.init(id: entry.id, words: "")
        item = entry.item
        path = entry.localPath
        isSelected = entry.id == selected
        isUnseen = entry.isUnseen
        if let job = entry.job {
            let now = studio.desk.job(job.id) ?? job
            words = now.ask.prompt
            face = StudioTileFace(now, sketch: studio.sketch(of: now))
            line = now.endpoint.isCloud ? now.waitingLine() : now.line()
        } else if let exhibit = entry.exhibit {
            words = studio.caption(of: exhibit).words
            painter = studio.mark(of: exhibit)
            line = painter?.title
        }
    }
}

/// The way back to the shelf from what was hidden, standing where the newest tile otherwise does: which
/// list this is and how many are on it, behind an arrow that leaves.
final class StudioBackCell: UICollectionViewCell {
    private let arrow = UIImageView()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = Theme.Color.reasoningBackground
        contentView.layer.cornerRadius = 7
        contentView.layer.cornerCurve = .continuous
        arrow.contentMode = .center
        arrow.tintColor = Theme.Color.accent
        arrow.image = UIImage(
            systemName: "chevron.backward",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        label.textAlignment = .center
        label.numberOfLines = 2
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        let stack = UIStackView(arrangedSubviews: [arrow, label])
        stack.axis = .vertical
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -4),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = ImageGenLibraryWords.showShelf
        answersPointer(cornerRadius: 7)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { contentView.showsPress(isHighlighted) }
    }

    func apply(_ heading: String) {
        label.attributedText = NSAttributedString(
            string: heading,
            attributes: [
                .font: Theme.Font.capped(.caption2, maximum: 13), .foregroundColor: Theme.Color.secondaryLabel,
            ])
        accessibilityValue = heading
    }
}
