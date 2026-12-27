import Testing
import UIKit

@testable import Tailscode

/// A bar stepping out of a reader's way: seen to be gone, never taken out of its window.
@MainActor
@Suite("The bar slides away and stays in its stack", .serialized)
struct HeaderSlideTests {
    private let slide = HeaderSlide()
    private let screen = UIViewController()
    private let stack: UINavigationController
    private let window: UIWindow

    init() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        stack = UINavigationController(rootViewController: screen)
        window = UIWindow(windowScene: scene)
        window.rootViewController = stack
        window.isHidden = false
        window.layoutIfNeeded()
    }

    private var bar: UINavigationBar { stack.navigationBar }
    private var seen: CGRect { bar.convert(bar.bounds, to: nil) }

    @Test("Away, the bar is past the window's edge and the screen has the room it stood in")
    func away() {
        let shown = screen.view.safeAreaInsets.top
        #expect(shown > window.safeAreaInsets.top)
        slide.move(away: true, over: screen, animated: false)
        #expect(slide.isAway)
        #expect(seen.maxY < 0)
        #expect(bar.window === window && !stack.isNavigationBarHidden)
        #expect(abs(screen.view.safeAreaInsets.top - window.safeAreaInsets.top) < 1)
        #expect(!bar.isUserInteractionEnabled && bar.accessibilityElementsHidden)
        slide.move(away: false, over: screen, animated: false)
        window.isHidden = true
    }

    @Test("Home again, the bar, the room and the presses are what they were")
    func home() {
        let place = seen
        let shown = screen.view.safeAreaInsets.top
        slide.move(away: true, over: screen, animated: false)
        slide.move(away: false, over: screen, animated: false)
        #expect(!slide.isAway && seen == place && bar.transform == .identity)
        #expect(screen.additionalSafeAreaInsets == .zero)
        #expect(abs(screen.view.safeAreaInsets.top - shown) < 1)
        #expect(bar.isUserInteractionEnabled && !bar.accessibilityElementsHidden)
        window.isHidden = true
    }

    @Test("A new title, new buttons and a window of another size leave it away")
    func staysAway() {
        slide.move(away: true, over: screen, animated: false)
        screen.navigationItem.title = "A longer name than the chat had when the bar left"
        screen.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .search)
        window.frame.size = CGSize(width: window.frame.height, height: window.frame.width)
        window.setNeedsLayout()
        window.layoutIfNeeded()
        slide.fit(over: screen)
        window.layoutIfNeeded()
        #expect(seen.maxY < 0)
        #expect(abs(screen.view.safeAreaInsets.top - window.safeAreaInsets.top) < 1)
        slide.move(away: false, over: screen, animated: false)
        window.layoutIfNeeded()
        #expect(seen.minY >= 0 && screen.view.safeAreaInsets.top > window.safeAreaInsets.top)
        window.isHidden = true
    }

    @Test("A screen with no stack over it has no bar to send away")
    func noStack() {
        let alone = UIViewController()
        alone.loadViewIfNeeded()
        slide.move(away: true, over: alone, animated: false)
        #expect(!slide.isAway && alone.additionalSafeAreaInsets == .zero)
        window.isHidden = true
    }
}
