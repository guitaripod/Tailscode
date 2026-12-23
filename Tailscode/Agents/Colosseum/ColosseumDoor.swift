import TailscodeCore
import UIKit

/// A button the globe can stand in for: it is not to be seen while the globe is out, and takes it
/// back in when it comes home.
@MainActor
protocol ColosseumDoorway: AnyObject {
    func globeLeft()
    func globeCameHome()
    /// What it is like where it is a window onto the world, which then grows out of it whole and needs no globe.
    var glass: ColosseumPort? { get }
    /// Hands over what is to be seen in it now, for the world to begin and to end with.
    func look(_ seen: @escaping @MainActor (CGImage?) -> Void)
}

extension ColosseumDoorway {
    var glass: ColosseumPort? { nil }
    func look(_ seen: @escaping @MainActor (CGImage?) -> Void) { seen(nil) }
}

/// Where the world comes out of or goes back to on a screen, and what that is like where it is a window onto it.
struct ColosseumDoorstep {
    var rect: CGRect
    var window: ColosseumPort?
}

/// What the globe comes out of and goes back into: whatever was pressed, or where a finger last
/// came down, or Home's own window into it. It is asked where it is on the way in and again on the way out,
/// because a screen may have turned in between.
@MainActor
struct ColosseumDoor {
    /// A touch older than this is not what opened it.
    private static let recent: TimeInterval = 0.8
    /// The most of a wide row the globe is as large as.
    private static let widest: CGFloat = 40

    private weak var source: (any UIPopoverPresentationControllerSourceItem)?
    private let touch: CGPoint?
    /// Whether it stands at the edge a finger pulls it in from, and leads back to the orb.
    private var edge: CGRect?

    init(_ source: (any UIPopoverPresentationControllerSourceItem)?, in window: UIWindow?) {
        self.source = source
        touch = (window as? TouchReportingWindow)?.lastTouch.flatMap { touch in
            ProcessInfo.processInfo.systemUptime - touch.at < Self.recent ? touch.point : nil
        }
    }

    init(edge: CGRect) {
        self.edge = edge
        touch = nil
    }

    /// Where the world sets out from, in `view`'s points.
    func wayIn(_ view: UIView) -> ColosseumDoorstep? {
        if let edge { return ColosseumDoorstep(rect: edge) }
        return Self.step(of: source, in: view) ?? touch.map { ColosseumDoorstep(rect: Self.bead(at: view.convert($0, from: nil))) }
            ?? Self.step(of: orb(view), in: view)
    }

    /// Where it goes back to; nil when there is nothing left to go back into.
    func wayOut(_ view: UIView) -> ColosseumDoorstep? { Self.step(of: source, in: view) ?? Self.step(of: orb(view), in: view) }

    /// Hands over what is to be seen in the window it comes out of or goes back into; nothing where that is a button.
    func look(over view: UIView, _ seen: @escaping @MainActor (CGImage?) -> Void) {
        guard let doorway = (source ?? homeOrb(view)) as? any ColosseumDoorway else { return seen(nil) }
        doorway.look(seen)
    }

    /// The globe is out, or back in the button it stands for, which may be under another screen by then.
    func set(isOut: Bool, over view: UIView) {
        let doorway = (source ?? homeOrb(view)) as? any ColosseumDoorway
        if isOut { doorway?.globeLeft() } else { doorway?.globeCameHome() }
    }

    /// Whether the globe is the very button it came out of.
    var isDoorway: Bool { source is any ColosseumDoorway }

    private func orb(_ view: UIView) -> UIView? { homeOrb(view).flatMap { $0.window == nil ? nil : $0 } }

    /// Home's own way in: the window across its bar, or the orb where there is none.
    private func homeOrb(_ view: UIView) -> (UIView & ColosseumDoorway)? {
        guard let home = (view.window?.rootViewController as? WorkspaceSplitViewController)?.home else { return nil }
        return home.showsBarWindow ? home.barWindow.glimpse : home.agentsOrb
    }

    private static func step(of source: (any UIPopoverPresentationControllerSourceItem)?, in view: UIView) -> ColosseumDoorstep? {
        place(of: source, in: view).map { ColosseumDoorstep(rect: $0, window: (source as? any ColosseumDoorway)?.glass) }
    }

    /// A row gives up its leading end, where its mark is, rather than all of its width; a window gives all of itself.
    private static func place(of source: (any UIPopoverPresentationControllerSourceItem)?, in view: UIView) -> CGRect? {
        guard let source, (source as? UIView)?.window !== nil || !(source is UIView), let rect = source.frame(in: view),
            rect.width > 1, rect.height > 1, rect.intersects(view.bounds)
        else { return nil }
        guard rect.width > rect.height * 1.6, !(source is ColosseumGlimpseView) else { return rect }
        let side = min(rect.height, widest)
        return CGRect(x: rect.minX + (rect.height - side) / 2, y: rect.midY - side / 2, width: side, height: side)
    }

    private static func bead(at point: CGPoint) -> CGRect { CGRect(x: point.x - 14, y: point.y - 14, width: 28, height: 28) }
}
