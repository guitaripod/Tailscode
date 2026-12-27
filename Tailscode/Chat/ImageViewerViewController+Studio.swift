import TailscodeCore
import UIKit

extension ImageViewerViewController {
    /// A picture with words in it, other versions and a turn behind it fills the bar, and then the
    /// buttons stand closer rather than past the edge of a narrow phone.
    func spaceActions() {
        let shown = actions.arrangedSubviews.filter { !$0.isHidden }.count
        let isTight = shown > 5 && view.bounds.width < 430
        actions.spacing = isTight ? Theme.Spacing.m : Theme.Spacing.l
        actionInsets.forEach { $0.constant = isTight ? Theme.Spacing.l : Theme.Spacing.xl }
    }

    /// The way from this picture to the Studio. The Studio's own viewer has its verbs under More, so
    /// it has no such button.
    func dressStudioButton() {
        studioButton.setImage(Self.symbol(StudioEntryPoint.symbol), for: .normal)
        studioButton.tintColor = .white
        studioButton.accessibilityLabel = StudioEntryPoint.title
        studioButton.isHidden = companion.menu != nil
        studioButton.showsMenuAsPrimaryAction = true
        studioButton.menu = StudioCourier.rows(StudioErrand.picture) { [weak self] errand in
            guard let self, let payload = self.currentPayload else { return }
            StudioCourier.carry(payload, for: errand, over: self) { [weak self] in self?.toast($0) }
        }
    }
}
