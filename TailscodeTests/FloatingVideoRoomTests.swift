import Testing
import UIKit

@testable import Tailscode

/// What the system is told to keep a floating video clear of, and that the page is told nothing.
@MainActor
@Suite("A floating video rests above what is docked", .serialized)
struct FloatingVideoRoomTests {
    private let page = UIViewController()
    private let dock = UIView()
    private let window: UIWindow
    private let height: NSLayoutConstraint

    init() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        window = UIWindow(windowScene: scene)
        height = dock.heightAnchor.constraint(equalToConstant: 80)
        dock.translatesAutoresizingMaskIntoConstraints = false
        page.view.addSubview(dock)
        NSLayoutConstraint.activate([
            height,
            dock.bottomAnchor.constraint(equalTo: page.view.safeAreaLayoutGuide.bottomAnchor),
            dock.leadingAnchor.constraint(equalTo: page.view.leadingAnchor),
            dock.trailingAnchor.constraint(equalTo: page.view.trailingAnchor),
        ])
        FloatingVideoRoom.keep(above: dock.topAnchor, in: page)
        window.rootViewController = UINavigationController(rootViewController: page)
        window.isHidden = false
        window.layoutIfNeeded()
    }

    private var room: UIViewController { page.children[0] }
    private var clear: CGFloat { room.view.bounds.maxY - room.view.safeAreaInsets.bottom }

    @Test("It is kept clear of the dock, and follows it as it grows and shrinks")
    func follows() {
        #expect(abs(clear - dock.frame.minY) < 1)
        for tall in [240.0, 44, 400] {
            height.constant = tall
            window.layoutIfNeeded()
            #expect(abs(clear - dock.frame.minY) < 1)
        }
        window.isHidden = true
    }

    @Test("The page's own safe area never moves")
    func leavesThePageAlone() {
        let before = page.view.safeAreaInsets
        height.constant = 300
        window.layoutIfNeeded()
        #expect(page.view.safeAreaInsets == before && page.additionalSafeAreaInsets == .zero)
        window.isHidden = true
    }

    @Test("It is seen by the system and by nobody else")
    func isUnseen() {
        #expect(!room.view.isHidden && room.view.frame == page.view.bounds)
        #expect(!room.view.isUserInteractionEnabled && room.view.accessibilityElementsHidden)
        #expect(page.view.hitTest(CGPoint(x: 40, y: dock.frame.midY), with: nil) === dock)
        window.isHidden = true
    }

    @Test("Another size of window is another place for the dock")
    func turns() {
        window.frame.size = CGSize(width: window.frame.height, height: window.frame.width)
        window.layoutIfNeeded()
        #expect(abs(clear - dock.frame.minY) < 1)
        window.isHidden = true
    }
}
