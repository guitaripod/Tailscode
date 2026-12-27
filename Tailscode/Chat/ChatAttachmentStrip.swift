import UIKit

/// The files, videos and folded pastes a message will take along, one row that scrolls sideways: a
/// chip keeps the width its name and its length need, however many there are.
final class ChatAttachmentStrip: UIScrollView {
    private let row = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        translatesAutoresizingMaskIntoConstraints = false
        row.axis = .horizontal
        row.spacing = Theme.Spacing.s
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            heightAnchor.constraint(equalTo: row.heightAnchor),
        ])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func clear() { row.arrangedSubviews.forEach { $0.removeFromSuperview() } }

    func add(_ chip: UIView) { row.addArrangedSubview(chip) }

    /// Brings the chip that was put in last into sight.
    func showEnd() {
        layoutIfNeeded()
        contentOffset.x = max(0, contentSize.width - bounds.width)
    }
}
