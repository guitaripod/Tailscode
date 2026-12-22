import AppKit

/// A button the globe can stand in for: it is not to be seen while the globe is out, and takes it
/// back in when it comes home.
@MainActor
protocol ColosseumDoorway: NSView {
    /// Where the globe is as large as the mark it stands for, in the button's own points.
    var globeRect: NSRect { get }
    func globeLeft()
    func globeCameHome()
}

/// What the globe comes out of and goes back into, in whichever window that is. It is asked where it
/// is on the way in and again on the way out, because either window may have been moved in between.
@MainActor
struct ColosseumDoor {
    private weak var source: (any ColosseumDoorway)?

    init(_ source: (any ColosseumDoorway)?) { self.source = source }

    /// Where it is in the points of `stage`; nil when it is out of sight or not under that window, and
    /// the globe then has to come out of the ground.
    func place(in stage: NSView) -> CGRect? {
        guard let source, let glass = stage.window, let window = source.window, window.isVisible, !window.isMiniaturized,
            !source.isHiddenOrHasHiddenAncestor, !source.visibleRect.isEmpty
        else { return nil }
        let onScreen = window.convertToScreen(source.convert(source.globeRect, to: nil))
        let rect = stage.convert(glass.convertFromScreen(onScreen), from: nil)
        return stage.bounds.contains(rect) ? rect : nil
    }

    func globeLeft() { source?.globeLeft() }
    func globeCameHome() { source?.globeCameHome() }
}
