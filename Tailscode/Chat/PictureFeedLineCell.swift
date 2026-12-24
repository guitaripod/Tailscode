import CodingAgentKit
import TailscodeCore
import UIKit

/// The line under a turn's pictures that opens everything the agent worked through: the newest few
/// as a small stack, the words, and how many there are.
final class PictureFeedLineCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "PictureFeedLineCell"

    private let button = UIButton(type: .system)
    private let stack = PictureStackView()
    private let title = UILabel()
    private let count = UILabel()
    private let chevron = UIImageView()
    private var top: NSLayoutConstraint!
    private var onOpen: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        build()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    var gapAbove: CGFloat = 0 {
        didSet { top.constant = gapAbove }
    }

    private func build() {
        title.font = Theme.Ramp.font(.rowDetail)
        title.textColor = Theme.Color.secondaryLabel
        count.font = Theme.Ramp.font(.rowDetail)
        count.textColor = Theme.Color.tertiaryLabel
        for label in [title, count] { label.adjustsFontForContentSizeCategory = true }
        title.setContentCompressionResistancePriority(.defaultHigh - 1, for: .horizontal)
        chevron.image = UIImage(
            systemName: "chevron.right",
            withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption2, scale: .medium))
        chevron.tintColor = Theme.Color.tertiaryLabel
        let row = UIStackView(arrangedSubviews: [stack, title, count, chevron])
        row.alignment = .center
        row.spacing = 6
        row.setCustomSpacing(Theme.Spacing.s, after: stack)
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        button.translatesAutoresizingMaskIntoConstraints = false
        button.addAction(UIAction { [weak self] _ in self?.open() }, for: .touchUpInside)
        button.addSubview(row)
        contentView.addSubview(button)
        top = button.topAnchor.constraint(equalTo: contentView.topAnchor)
        NSLayoutConstraint.activate([
            top,
            button.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            button.trailingAnchor.constraint(
                lessThanOrEqualTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            button.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 40),
            row.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            row.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            row.topAnchor.constraint(greaterThanOrEqualTo: button.topAnchor, constant: 6),
        ])
    }

    private func open() {
        Theme.Haptics.tap()
        onOpen?()
    }

    func configure(_ line: PictureFeedLine, backend: any CodingAgentBackend, onOpen: @escaping () -> Void) {
        self.onOpen = onOpen
        title.text = line.title
        count.text = line.countWords
        button.accessibilityLabel = line.spoken
        stack.show(line.newest, backend: backend)
    }
}

/// The newest pictures of a turn as small squares, each standing out from under the one before it,
/// the newest on top.
final class PictureStackView: UIView {
    private static let side: CGFloat = 24
    private static let step: CGFloat = 14
    private var tiles: [UIImageView] = []
    private var files: [FileReference] = []

    override var intrinsicContentSize: CGSize {
        guard !files.isEmpty else { return .zero }
        return CGSize(width: Self.side + CGFloat(files.count - 1) * Self.step, height: Self.side)
    }

    /// A picture arriving at a turn at work slides the stack on by one: a tile keeps the picture it
    /// has until the next one's pixels are here, so the stack never blinks empty.
    func show(_ next: [FileReference], backend: any CodingAgentBackend) {
        guard next != files else { return }
        files = next
        while tiles.count < next.count {
            let tile = UIImageView()
            tile.contentMode = .scaleAspectFill
            tile.clipsToBounds = true
            tile.layer.cornerRadius = 6
            tile.layer.cornerCurve = .continuous
            tile.layer.borderWidth = 1.5
            tile.backgroundColor = Theme.Color.assistantBubble
            addSubview(tile)
            tiles.append(tile)
        }
        while tiles.count > next.count { tiles.removeLast().removeFromSuperview() }
        for (tile, file) in zip(tiles, next) { load(file, into: tile, backend: backend) }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    private func load(_ file: FileReference, into tile: UIImageView, backend: any CodingAgentBackend) {
        let store = AttachmentImageStore.shared
        if let held = store.cachedThumbnail(file, box: .small) {
            tile.image = held
            return
        }
        Task { [weak self, weak tile] in
            let image = await store.thumbnail(for: file, box: .small, using: backend)
            guard let self, let tile, let image, let at = self.tiles.firstIndex(of: tile),
                self.files.indices.contains(at), self.files[at] == file
            else { return }
            tile.image = image
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let edge = Theme.Color.background.resolvedColor(with: traitCollection).cgColor
        for (index, tile) in tiles.enumerated() {
            tile.frame = CGRect(x: CGFloat(index) * Self.step, y: 0, width: Self.side, height: Self.side)
            tile.layer.borderColor = edge
        }
    }
}
