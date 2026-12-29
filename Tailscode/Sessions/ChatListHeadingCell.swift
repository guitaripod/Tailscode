import TailscodeCore
import UIKit

/// A heading of the chat list, which can stand a moving mark after its words. A list configuration
/// has no room for a view of ours, so the mark is laid over it, as far in as the words are wide.
final class ChatListHeadingCell: UICollectionViewListCell {
    private let mark = ActivityBadgeView(pointSize: 13)
    private var inset: NSLayoutConstraint?

    /// Called after the words are set: the text's guide belongs to the content view they made.
    func stand(_ icon: ActivityIcon?, after words: NSAttributedString) {
        mark.show(icon, spoken: nil)
        guard icon != nil, let guide = (contentView as? UIListContentView)?.textLayoutGuide else { return }
        if inset == nil || mark.superview !== contentView {
            mark.removeFromSuperview()
            mark.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(mark)
            let leading = mark.leadingAnchor.constraint(equalTo: guide.leadingAnchor)
            leading.priority = .defaultHigh
            NSLayoutConstraint.activate([
                leading, mark.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
                mark.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),
            ])
            inset = leading
        }
        inset?.constant = words.size().width.rounded(.up) + Theme.Spacing.s
    }
}
