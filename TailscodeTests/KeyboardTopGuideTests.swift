import Testing
import UIKit

@testable import Tailscode

/// What stands on the keyboard follows what the keyboard says of itself, and the row of levels is part of it.
@MainActor
@Suite(.serialized)
struct KeyboardTopGuideTests {
    /// A screen's worth of view with something standing on its keyboard, alone or pushed over another.
    @MainActor private struct Stage {
        let window: UIWindow
        let host = UIView()
        let foot = UIView()
        var screen: CGRect { window.screen.bounds }
        var stands: CGFloat { window.layoutIfNeeded(); return host.bounds.maxY - foot.frame.maxY }
        var rests: CGFloat { host.safeAreaInsets.bottom }

        init(isPushed: Bool = false) throws {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            window = UIWindow(windowScene: scene)
            window.frame = window.screen.bounds
            let controller = UIViewController()
            controller.view = host
            let pages = UINavigationController()
            pages.setViewControllers([UIViewController()] + (isPushed ? [controller] : []), animated: false)
            window.rootViewController = isPushed ? pages : controller
            window.isHidden = false
            foot.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(foot)
            NSLayoutConstraint.activate([
                foot.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                foot.widthAnchor.constraint(equalToConstant: 40),
                foot.heightAnchor.constraint(equalToConstant: 40),
                foot.bottomAnchor.constraint(equalTo: host.keyboardTopAnchor),
            ])
            window.layoutIfNeeded()
        }

        /// Announces a keyboard that reaches `up` the screen, or one that is gone.
        func announce(_ up: CGFloat, over duration: Double = 0.38) {
            let frame = CGRect(x: 0, y: screen.maxY - up, width: screen.width, height: up > 0 ? up : 300)
            NotificationCenter.default.post(
                name: UIResponder.keyboardWillChangeFrameNotification, object: nil,
                userInfo: [
                    UIResponder.keyboardFrameEndUserInfoKey: frame, UIResponder.keyboardAnimationDurationUserInfoKey: duration,
                    UIResponder.keyboardAnimationCurveUserInfoKey: UInt(7),
                ])
        }
    }

    @Test func itRestsAtTheSafeAreaWithNoKeyboard() throws {
        let stage = try Stage()
        #expect(stage.stands == stage.rests)
        #expect(stage.host.keyboardTopGuide.overlap == 0)
    }

    @Test func aHeldGuideStandsWhereTheKeyboardWasAndGoesDownWithIt() throws {
        let stage = try Stage()
        stage.announce(320)
        KeyboardTopGuide.hold()
        #expect(stage.stands == 320)
        stage.announce(410, over: 0)
        #expect(stage.stands == 320)
        stage.announce(0)
        #expect(stage.stands == stage.rests)
    }

    @Test func aGuideHeldBeforeTheKeyboardIsUpFollowsWhatItAnnounces() throws {
        let stage = try Stage()
        KeyboardTopGuide.hold()
        #expect(stage.stands == stage.rests)
        stage.announce(320)
        #expect(stage.stands == 320)
        stage.announce(0)
        #expect(stage.stands == stage.rests)
    }

    @Test func itStandsWhereItIsWhileItsPageSlidesOffWithTheKeyboard() async throws {
        let stage = try Stage(isPushed: true)
        let pages = try #require(stage.window.rootViewController as? UINavigationController)
        for _ in 0..<100 where stage.host.window == nil { try await Task.sleep(for: .milliseconds(50)) }
        stage.announce(320)
        pages.popViewController(animated: true)
        for _ in 0..<100 where pages.transitionCoordinator?.view(forKey: .from) == nil { try await Task.sleep(for: .milliseconds(5)) }
        stage.announce(0)
        #expect(stage.stands == 320)
        for _ in 0..<100 where pages.transitionCoordinator != nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(stage.host.keyboardTopGuide.overlap == 0)
    }

    @Test func aKeyboardsHeightIsKeptByScreen() {
        let short = Int.random(in: 10_000...50_000), long = short * 2
        let upright = CGSize(width: short, height: long), across = CGSize(width: long, height: short)
        #expect(KeyboardPlace.height(on: upright) == nil)
        #expect(((KeyboardPlace.height(on: across) ?? 0) > 200) == (UIDevice.current.userInterfaceIdiom == .phone))
        KeyboardPlace.note(height: 336, on: upright)
        KeyboardPlace.note(height: 231, on: across)
        KeyboardPlace.note(height: 69, on: upright)
        #expect(KeyboardPlace.height(on: upright) == 336)
        #expect(KeyboardPlace.height(on: across) == 231)
    }
}
