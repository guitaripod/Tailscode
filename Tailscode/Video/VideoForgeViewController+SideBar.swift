import UIKit

extension VideoForgeViewController {
    /// Hands the forge's actions to the bar the system draws now: at the foot of a side bar the
    /// machine and the verbs a finished clip can be made to do, under the thumb; nothing at all
    /// while the bar runs across the screen, where the verbs bar under the stage already holds
    /// them. The verbs bar gives its room back to the stage while the side bar carries them, so
    /// the same action is never in two places and the stage never loses a row for nothing.
    func refreshSideBar() {
        sideBar.read(traitCollection)
        let vertical = sideBar.isVertical
        verbs.isHidden = vertical
        verbsHeight.constant = vertical ? 0 : StudioVerbsBar.height
        guard let navigationController, navigationController.topViewController === self else { return }
        let wanted = sideBar.toolbarItems()
        let toolbar = wanted.isEmpty ? nil : wanted
        if toolbarItems != toolbar { toolbarItems = toolbar }
        if navigationController.isToolbarHidden == vertical {
            navigationController.setToolbarHidden(!vertical, animated: false)
        }
    }

    /// A wide canvas has room for the words beside the mark, so the button grows to say what
    /// pressing it does. A phone keeps the square whose word wraps under the icon.
    func layoutRenderButton() {
        guard let renderWidth, var config = renderButton.configuration else { return }
        let wide = view.bounds.width >= 620
        let width: CGFloat = wide ? 152 : 64
        if renderWidth.constant != width { renderWidth.constant = width }
        let placement: NSDirectionalRectEdge = wide ? .leading : .top
        let padding: CGFloat = wide ? 6 : 2
        guard config.imagePlacement != placement || config.imagePadding != padding else { return }
        config.imagePlacement = placement
        config.imagePadding = padding
        config.titleLineBreakMode = .byTruncatingTail
        renderButton.configuration = config
    }
}
