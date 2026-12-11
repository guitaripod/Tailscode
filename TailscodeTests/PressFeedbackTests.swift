import Testing
import UIKit

@testable import Tailscode

/// A pressed surface sinks and comes back to exactly where it stood: a held view shrinks and
/// springs back to identity, a layout pass that lands mid-press still puts it on its rectangle,
/// and a tap-answered view gains one tracker that never takes the touch from its own tap.
@MainActor
struct PressFeedbackTests {
    @Test func aHeldViewSinksAndSpringsBack() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        view.showsPress(true)
        #expect(view.transform == CGAffineTransform(scaleX: PressTracker.scale, y: PressTracker.scale))
        view.showsPress(false)
        #expect(view.transform == .identity)
    }

    @Test func aViewPlacedMidPressLandsOnItsRectangle() {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let rect = CGRect(x: 20, y: 30, width: 160, height: 90)
        view.showsPress(true)
        view.setFrameKeepingTransform(rect)
        view.showsPress(false)
        #expect(view.frame == rect)
    }

    @Test func aTapAnsweredViewGainsOneTrackerThatLeavesTheTouchAlone() throws {
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let tap = UITapGestureRecognizer()
        view.addGestureRecognizer(tap)
        view.sinksWhenPressed()
        view.sinksWhenPressed()
        let trackers = (view.gestureRecognizers ?? []).compactMap { $0 as? PressTracker }
        #expect(trackers.count == 1)
        let tracker = try #require(trackers.first)
        #expect(!tracker.cancelsTouchesInView)
        #expect(!tracker.delaysTouchesBegan)
        #expect(!tracker.canPrevent(tap))
    }

    @Test func aBareControlSinksItsSurfaceWhileHeld() {
        let surface = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        let control = UIControl(frame: surface.bounds)
        surface.addSubview(control)
        control.sinks(surface)
        control.sendActions(for: .touchDown)
        #expect(surface.transform == CGAffineTransform(scaleX: PressTracker.scale, y: PressTracker.scale))
        control.sendActions(for: .touchUpInside)
        #expect(surface.transform == .identity)
    }
}
