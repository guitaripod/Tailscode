import UIKit

/// Where the model stands in a chat's bar.
extension ChatViewController {
    /// The model as the bar's own button, on the glass the system gives it.
    func makeModelItem() -> UIBarButtonItem {
        modelBar.isBare = true
        return UIBarButtonItem(customView: modelBar)
    }

    /// A bar down the side of the screen is too narrow for it, so there it stands beside the face.
    func seatModel(inTitle: Bool) {
        guard inTitle != (modelBar.superview is UIStackView) else { return }
        modelBar.isBare = !inTitle
        guard inTitle else { return modelItem.customView = modelBar }
        modelItem.customView = nil
        modelBar.most = nil
        (headerFaceButton.superview as? UIStackView)?.addArrangedSubview(modelBar)
    }

    /// Leaves the face the very middle of the bar: the model takes no more of its trailing half than the face and the
    /// buttons beside it leave free. Where the bar has a title, that may have the most of it.
    func giveModelRoom() {
        guard !(modelBar.superview is UIStackView), let bar = navigationController?.navigationBar, bar.bounds.width > 0 else { return }
        let half = bar.bounds.width / 2 - floatingFaceSide / 2
        let others = CGFloat((navigationItem.rightBarButtonItems ?? []).count { $0 !== modelItem && !$0.isHidden }) * Self.buttonWidth
        let ends = max(bar.layoutMargins.left, bar.layoutMargins.right)
        modelBar.most = navigationItem.titleView === floatingTitle ? half - others - ends - Self.buttonGap : bar.bounds.width * 0.3
    }

    private static let buttonWidth: CGFloat = 44
    private static let buttonGap: CGFloat = 20
}
