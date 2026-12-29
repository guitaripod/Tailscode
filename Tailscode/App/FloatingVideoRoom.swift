import UIKit

/// Keeps a video another app floats over this one (Picture in Picture) off what a page has docked at its foot.
///
/// The system rests such a video above the keys, but leaves out a row the app put on the keyboard and knows
/// nothing of a box that stands on it, so the video lay over both. What it does keep clear of is the safe area of
/// the page in front. Raising the page's own would move everything laid out in it, so this one, which lies unseen
/// over the page and holds nothing, raises its own instead: the system reads it and the page never feels it. The
/// system leaves a hidden view out, and one that does not reach the page's foot.
@MainActor
final class FloatingVideoRoom: UIViewController {
    private let foot = UIView()

    /// Has a floating video rest above `top`, wherever that goes, for as long as `page` is the one in front.
    static func keep(above top: NSLayoutYAxisAnchor, in page: UIViewController) {
        let room = FloatingVideoRoom()
        page.addChild(room)
        room.view.frame = page.view.bounds
        page.view.addSubview(room.view)
        room.follow(top)
        room.didMove(toParent: page)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        foot.isHidden = true
        foot.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(foot)
    }

    private func follow(_ top: NSLayoutYAxisAnchor) {
        NSLayoutConstraint.activate([
            foot.topAnchor.constraint(equalTo: top).withPriority(.defaultHigh),
            foot.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            foot.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            foot.widthAnchor.constraint(equalToConstant: 0),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        measure()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        measure()
    }

    /// Reads how far up the foot reaches past what the page keeps clear by itself.
    private func measure() {
        guard let page = parent?.viewIfLoaded else { return }
        let wanted = max(0, foot.bounds.height - page.safeAreaInsets.bottom)
        if abs(additionalSafeAreaInsets.bottom - wanted) > 0.5 { additionalSafeAreaInsets.bottom = wanted }
    }
}
