import ObjectiveC
import UIKit

/// The top edge of the keyboard as it is drawn. On an iPhone in landscape `keyboardLayoutGuide`
/// leaves out the suggestion bar and reports the keyboard about 55 points lower than it sits, so
/// anything pinned to it hides under that bar. This guide takes whichever is higher: the system
/// guide or the frame the keyboard announces.
@MainActor
final class KeyboardTopGuide: UILayoutGuide {
    private var announcedTop: NSLayoutConstraint!

    /// How much of the host the announced keyboard covers, known before the layout that makes room for it.
    var overlap: CGFloat { -announcedTop.constant }

    fileprivate func install(in host: UIView) {
        host.addLayoutGuide(self)
        announcedTop = topAnchor.constraint(lessThanOrEqualTo: host.bottomAnchor)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: host.leadingAnchor),
            trailingAnchor.constraint(equalTo: host.trailingAnchor),
            bottomAnchor.constraint(equalTo: host.bottomAnchor),
            topAnchor.constraint(lessThanOrEqualTo: host.keyboardLayoutGuide.topAnchor),
            announcedTop,
            topAnchor.constraint(equalTo: host.bottomAnchor).withPriority(.defaultLow),
        ])
        NotificationCenter.default.addObserver(
            self, selector: #selector(keyboardMoves), name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil)
    }

    @objc private func keyboardMoves(_ note: Notification) {
        let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        let duration = note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double
        follow(end, duration: duration ?? 0.25)
    }

    /// Lifts the guide to the announced keyboard frame, in the host's coordinates, when the keyboard
    /// covers the host's bottom edge; a floating, hidden or elsewhere keyboard lets the system guide rule.
    private func follow(_ screenFrame: CGRect?, duration: Double) {
        guard let host = owningView, let window = host.window else { return }
        var overlap: CGFloat = 0
        if let screenFrame, !screenFrame.isEmpty {
            let inWindow = window.convert(screenFrame, from: window.screen.coordinateSpace)
            let frame = host.convert(inWindow, from: window)
            if frame.maxY >= host.bounds.maxY - 1, frame.minX <= host.bounds.minX + 1,
                frame.maxX >= host.bounds.maxX - 1
            {
                overlap = max(0, host.bounds.maxY - frame.minY)
            }
        }
        guard announcedTop.constant != -overlap else { return }
        announcedTop.constant = -overlap
        UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState]) {
            host.layoutIfNeeded()
        }
    }
}

extension UIView {
    private static var keyboardTopGuideKey: UInt8 = 0

    /// The keyboard's drawn top edge, see `KeyboardTopGuide`; use it wherever content stands on the keyboard.
    var keyboardTopAnchor: NSLayoutYAxisAnchor { keyboardTopGuide.topAnchor }

    var keyboardTopGuide: KeyboardTopGuide {
        if let guide = objc_getAssociatedObject(self, &Self.keyboardTopGuideKey) as? KeyboardTopGuide {
            return guide
        }
        let guide = KeyboardTopGuide()
        guide.install(in: self)
        objc_setAssociatedObject(self, &Self.keyboardTopGuideKey, guide, .OBJC_ASSOCIATION_RETAIN)
        return guide
    }
}
