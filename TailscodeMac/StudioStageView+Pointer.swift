import AppKit
import TailscodeCore

/// The hand on the stage: a double click, a pinch or a force click opens the picture, a drag carries
/// it out, a swipe walks the shelf, a right click has everything it can do, and a picture dropped
/// there is what the next render starts from.
extension StudioStageView {
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        guard showsPicture, pictureRect.contains(point) else { return }
        if event.clickCount == 2 {
            press = nil
            onOpen?()
        } else {
            press = (event, point)
        }
    }

    override func mouseUp(with event: NSEvent) { press = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let press else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - press.at.x, point.y - press.at.y) > 4 else { return }
        self.press = nil
        guard let carried = promiseProvider?() else { return }
        let item = NSDraggingItem(pasteboardWriter: carried)
        let size = Self.draggedSize(of: pictureRect.size)
        let origin = NSPoint(
            x: press.at.x - size.width * (press.at.x - pictureRect.minX) / max(pictureRect.width, 1),
            y: press.at.y - size.height * (press.at.y - pictureRect.minY) / max(pictureRect.height, 1))
        item.setDraggingFrame(
            NSRect(origin: origin, size: size), contents: draggedImage.map { NSImage(cgImage: $0, size: size) })
        beginDraggingSession(with: [item], event: press.event, source: self)
    }

    /// A picture under a hand is small enough to see what it is about to land on.
    private static func draggedSize(of size: NSSize) -> NSSize {
        let scale = min(1, 180 / max(size.width, size.height, 1))
        return NSSize(width: size.width * scale, height: size.height * scale)
    }

    override func menu(for event: NSEvent) -> NSMenu? { menuProvider?() }

    override func quickLook(with event: NSEvent) { openIfShowing() }

    override func smartMagnify(with event: NSEvent) { openIfShowing() }

    override func magnify(with event: NSEvent) {
        if event.phase == .began { pinched = 0 }
        guard pinched.isFinite else { return }
        pinched += event.magnification
        guard pinched > 0.25 else { return }
        pinched = .infinity
        openIfShowing()
    }

    private func openIfShowing() {
        guard showsPicture else { return }
        onOpen?()
    }

    /// One step along the shelf for each swipe, however far it goes: a gesture that ran through the
    /// shelf would land nowhere a hand meant.
    override func scrollWheel(with event: NSEvent) {
        guard event.hasPreciseScrollingDeltas else { return super.scrollWheel(with: event) }
        if event.phase == .began { swiped = 0 }
        guard event.momentumPhase.isEmpty, let travelled = swiped else { return }
        guard abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) || travelled != 0 else { return }
        let next = travelled + event.scrollingDeltaX
        swiped = next
        if event.phase == .ended || event.phase == .cancelled { swiped = nil }
        guard abs(next) > 70 else { return }
        swiped = nil
        onStep?(next < 0 ? 1 : -1)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource as? NSView !== self, StudioDrop.accepts(sender.draggingPasteboard)
        else { return [] }
        setDropping(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { dropping ? .copy : [] }

    override func draggingExited(_ sender: NSDraggingInfo?) { setDropping(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        setDropping(false)
        let drops = StudioDrop.readAll(sender.draggingPasteboard)
        guard !drops.isEmpty else { return false }
        onDrop?(drops)
        return true
    }

    private func setDropping(_ on: Bool) {
        dropping = on
        dropNote.isHidden = !on
        drawDash()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dash.strokeColor = (on ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel).cgColor
        }
        needsLayout = true
    }

    @objc func copy(_ sender: Any?) {
        guard showsPicture else { return }
        onVerb?(StudioStageVerb(.copy))
    }

    override func drawFocusRingMask() {
        NSBezierPath(
            roundedRect: bounds, xRadius: StudioTheme.stageRadius, yRadius: StudioTheme.stageRadius
        ).fill()
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func accessibilityPerformPress() -> Bool {
        guard showsPicture else { return false }
        onOpen?()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = menuProvider?() else { return false }
        menu.popUp(positioning: nil, at: NSPoint(x: pictureRect.midX, y: pictureRect.midY), in: self)
        return true
    }
}

extension StudioStageView: NSDraggingSource {
    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }
}

extension StudioStageView: NSMenuItemValidation {
    /// Edit ▸ Copy reaches the stage through the responder chain when the stage has focus, and is
    /// available exactly when a finished picture is on it.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(copy(_:)) { return showsPicture }
        return true
    }
}
