import Foundation
import MidgarCore
import QuartzCore

#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// The short climb a balance gets when pictures were added to it: the number counts from what was there to
/// what is there, once, and nothing else moves. Reduce Motion gets the answer at once.
@MainActor
final class CloudCountUp {
    private static let span: CFTimeInterval = 0.7

    private let from: Int
    let to: Int
    #if canImport(AppKit) && !canImport(UIKit)
        private weak var host: NSView?
    #endif
    private let render: (@MainActor (Int, Double) -> Void)?
    private lazy var hand: Hand = Hand(self)
    private var link: CADisplayLink?
    private var began: CFTimeInterval = 0

    init(from: Int, to: Int, host: AnyObject? = nil, render: (@MainActor (Int, Double) -> Void)?) {
        self.from = from
        self.to = to
        #if canImport(AppKit) && !canImport(UIKit)
            self.host = host as? NSView
        #endif
        self.render = render
    }

    func run() {
        guard to > from, !Self.reducesMotion else {
            render?(to, 1)
            return
        }
        began = CACurrentMediaTime()
        #if canImport(UIKit)
            let made = CADisplayLink(target: hand, selector: #selector(Hand.tick(_:)))
        #else
            guard let made = host?.displayLink(target: hand, selector: #selector(Hand.tick(_:))) else {
                render?(to, 1)
                return
            }
        #endif
        made.preferredFrameRateRange = MidgarFrameRate.motion.range()
        made.add(to: .main, forMode: .common)
        link = made
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    fileprivate func step(_ link: CADisplayLink) {
        let share = min(1, max(0, (link.timestamp - began) / Self.span))
        render?(from + Int(Double(to - from) * (1 - pow(1 - share, 3))), share)
        if share >= 1 { stop() }
    }

    private static var reducesMotion: Bool {
        #if canImport(UIKit)
            return UIAccessibility.isReduceMotionEnabled
        #else
            return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
    }

    private final class Hand: NSObject {
        weak var climb: CloudCountUp?
        init(_ climb: CloudCountUp) { self.climb = climb }

        @MainActor @objc func tick(_ link: CADisplayLink) {
            guard let climb else { return link.invalidate() }
            climb.step(link)
        }
    }
}