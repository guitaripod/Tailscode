import CodingAgentKit
import TailscodeCore
import UIKit

/// A document an agent named, standing in the chat as something to open: what it is called, how long
/// it is and how it begins. Named with others it is one line of a list, so five of them are not five
/// pages. A web page is never run to draw this.
final class DocumentCardCell: UICollectionViewCell, RowGapCell {
    static let reuseID = "DocumentCardCell"

    private let card = UIView()
    private let tile = UIView()
    private let glyph = UIImageView()
    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let excerptLabel = UILabel()
    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private lazy var cardTop = card.topAnchor.constraint(equalTo: contentView.topAnchor)
    private var listening: (any NSObjectProtocol)?
    private var key = ""
    private var place: (path: String, profileID: String) = ("", "")
    private var isListed = false
    private var failure: DocumentFailure?
    var onOpen: ((UIView) -> Void)?
    var onRetry: (() -> Void)?
    var onResized: (() -> Void)?
    var onMenu: (() -> UIMenu?)?

    var gapAbove: CGFloat = 0 {
        didSet { cardTop.constant = gapAbove }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        card.backgroundColor = Theme.Color.secondaryBackground
        card.layer.cornerRadius = Theme.Radius.card
        card.layer.cornerCurve = .continuous
        card.answersPointer(cornerRadius: Theme.Radius.card)
        card.sinksWhenPressed()
        card.addGestureRecognizer(PressGesture(target: self, action: #selector(pressed)))
        card.addInteraction(UIContextMenuInteraction(delegate: self))
        card.isAccessibilityElement = true
        card.accessibilityTraits = .button

        tile.layer.cornerRadius = Theme.Radius.control
        tile.layer.cornerCurve = .continuous
        glyph.contentMode = .center
        glyph.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        titleLabel.font = Theme.Ramp.font(.cardTitle)
        titleLabel.textColor = Theme.Color.label
        detailLabel.font = Theme.Ramp.font(.panelDetail)
        detailLabel.textColor = Theme.Color.secondaryLabel
        detailLabel.lineBreakMode = .byTruncatingMiddle
        excerptLabel.font = Theme.Ramp.font(.cardBody)
        excerptLabel.textColor = Theme.Color.secondaryLabel
        excerptLabel.numberOfLines = 3
        chevron.tintColor = Theme.Color.tertiaryLabel
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        let names = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        names.axis = .vertical
        names.spacing = 2
        let head = UIStackView(arrangedSubviews: [tile, names, chevron])
        head.alignment = .center
        head.spacing = Theme.Spacing.m
        let stack = UIStackView(arrangedSubviews: [head, excerptLabel])
        stack.axis = .vertical
        stack.spacing = Theme.Spacing.s
        for view in [card, glyph, stack] { view.translatesAutoresizingMaskIntoConstraints = false }
        tile.addSubview(glyph)
        card.addSubview(stack)
        contentView.addSubview(card)
        let full = card.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l)
        full.priority = .defaultHigh
        NSLayoutConstraint.activate([
            cardTop, full,
            card.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            card.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l),
            card.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor, constant: -Theme.Spacing.l),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 560),
            tile.widthAnchor.constraint(equalToConstant: 40),
            tile.heightAnchor.constraint(equalToConstant: 40),
            glyph.centerXAnchor.constraint(equalTo: tile.centerXAnchor),
            glyph.centerYAnchor.constraint(equalTo: tile.centerYAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: Theme.Spacing.m),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Theme.Spacing.m),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Theme.Spacing.m),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -Theme.Spacing.m),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let listening { NotificationCenter.default.removeObserver(listening) }
        listening = nil
        onOpen = nil
        onRetry = nil
        onResized = nil
        onMenu = nil
        card.alpha = 1
    }

    /// `isListed` is for one that stands among others.
    func configure(path: String, profileID: String, isListed: Bool) {
        place = (path, profileID)
        self.isListed = isListed
        key = DocumentShelf.key(path, on: profileID)
        if let listening { NotificationCenter.default.removeObserver(listening) }
        let key = key
        listening = NotificationCenter.default.addObserver(forName: DocumentShelf.didChange, object: nil, queue: .main) {
            [weak self] note in
            guard (note.userInfo?[DocumentShelf.keyInfo] as? String) == key else { return }
            MainActor.assumeIsolated { self?.render() }
        }
        render(remeasuring: false)
    }

    private func render(remeasuring: Bool = true) {
        let name = (place.path as NSString).lastPathComponent
        let kind = DocumentKind.of(path: place.path) ?? .markdown
        let hadExcerpt = !excerptLabel.isHidden
        let tint = kind == .markdown ? Theme.Color.accent : Theme.Color.info
        glyph.image = UIImage(systemName: kind.symbol)
        glyph.tintColor = tint
        tile.backgroundColor = tint.withAlphaComponent(0.14)
        titleLabel.numberOfLines = isListed ? 1 : 2
        failure = nil
        var excerpt = ""
        switch DocumentShelf.shared.state(of: place.path, on: place.profileID) {
        case .ready(let glance)?:
            titleLabel.text = glance.title
            detailLabel.text = glance.line(name: name)
            excerpt = isListed ? "" : glance.excerpt
        case .failed(let why)?:
            failure = why
            titleLabel.text = name
            detailLabel.text = why.sentence(name)
        case .reading?, nil:
            titleLabel.text = name
            detailLabel.text = kind.word
        }
        excerptLabel.text = excerpt
        excerptLabel.isHidden = excerpt.isEmpty
        let opens = failure.map(\.isRetryable) ?? true
        chevron.isHidden = failure != nil
        card.alpha = opens ? 1 : 0.6
        card.accessibilityLabel = [titleLabel.text, detailLabel.text, excerpt.isEmpty ? nil : excerpt]
            .compactMap { $0 }.joined(separator: ", ")
        card.accessibilityTraits = opens ? .button : .staticText
        if remeasuring, hadExcerpt == excerptLabel.isHidden || titleLabel.numberOfLines > 1 { onResized?() }
    }

    @objc private func pressed() {
        guard let failure else { return onOpen?(card) ?? () }
        if failure.isRetryable {
            Theme.Haptics.tap()
            onRetry?()
        }
    }
}

extension DocumentCardCell: UIContextMenuInteractionDelegate {
    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.onMenu?() }
    }
}
