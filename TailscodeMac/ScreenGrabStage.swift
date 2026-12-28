import AppKit
import CodingAgentKit
import ScreenCaptureKit
import TailscodeCore

/// The drag over part of the screen for a copy the App Store hands out, whose sandbox does not let
/// the system's interactive capture draw one. Every display is photographed first and the picture is
/// what the person drags over, so a menu that closes at the next click is still there to be asked
/// about, and the panel that asked is never in it. Escape, a right click and a click that drags
/// nothing call it off.
@MainActor
final class ScreenGrabStage {
    enum Outcome {
        case picture(CGImage)
        case cancelled
        /// Screen Recording is not allowed for this app.
        case refused
        case failed
    }

    private static var open: ScreenGrabStage?

    private let done: @MainActor (Outcome) -> Void
    private var panels: [NSPanel] = []
    private var keys: Any?
    private var displays: (any NSObjectProtocol)?

    private init(then done: @escaping @MainActor (Outcome) -> Void) { self.done = done }

    /// - Parameter hidden: the window that is stepping out of the way, left out of the picture
    ///   whether or not it has gone yet.
    static func begin(hiding hidden: NSWindow, then done: @escaping @MainActor (Outcome) -> Void) {
        guard open == nil else { return done(.cancelled) }
        guard isAllowed() else { return done(.refused) }
        let stage = ScreenGrabStage(then: done)
        open = stage
        let number = CGWindowID(clamping: hidden.windowNumber)
        Task {
            do {
                stage.present(try await photograph(without: number))
            } catch {
                stage.end(CGPreflightScreenCaptureAccess() ? .failed : .refused)
            }
        }
    }

    private static let askedKey = "tailscode.screenRecordingAsked"

    /// The system asks once, with a door to its settings in the question. After that it says nothing,
    /// so the settings are opened at the row the person has to turn on.
    private static func isAllowed() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let hasAsked = UserDefaults.standard.bool(forKey: askedKey)
        UserDefaults.standard.set(true, forKey: askedKey)
        if CGRequestScreenCaptureAccess() { return true }
        if hasAsked,
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        {
            NSWorkspace.shared.open(url)
        }
        return false
    }

    /// Every display as it is now, at its own pixels.
    private static func photograph(without hidden: CGWindowID) async throws -> [(screen: NSScreen, image: CGImage)] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let left = content.windows.filter { $0.windowID == hidden }
        var shots: [(NSScreen, CGImage)] = []
        for screen in NSScreen.screens {
            guard let display = content.displays.first(where: { $0.displayID == number(of: screen) }) else { continue }
            let filter = SCContentFilter(display: display, excludingWindows: left)
            let set = SCStreamConfiguration()
            set.width = Int((filter.contentRect.width * CGFloat(filter.pointPixelScale)).rounded())
            set.height = Int((filter.contentRect.height * CGFloat(filter.pointPixelScale)).rounded())
            set.showsCursor = false
            set.captureResolution = .best
            shots.append((screen, try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: set)))
        }
        return shots
    }

    private static func number(of screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private func present(_ shots: [(screen: NSScreen, image: CGImage)]) {
        guard !shots.isEmpty else { return end(.failed) }
        for shot in shots {
            let view = ScreenGrabView(image: shot.image)
            view.onEnd = { [weak self] picture in self?.end(picture.map(Outcome.picture) ?? .cancelled) }
            panels.append(Self.panel(over: shot.screen, holding: view))
        }
        keys = EventLine.add(.keyDown, ahead: true) { [weak self] event in
            if event.keyCode == 53 { MainThread.call { self?.end(.cancelled) } }
            return nil
        }
        displays = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainThread.call { self?.end(.cancelled) }
        }
        for panel in panels { panel.orderFrontRegardless() }
        let pointer = NSEvent.mouseLocation
        (panels.first { NSMouseInRect(pointer, $0.frame, false) } ?? panels.first)?.makeKey()
        NSCursor.crosshair.set()
    }

    private static func panel(over screen: NSScreen, holding view: ScreenGrabView) -> NSPanel {
        let panel = ScreenGrabPanel(
            contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.contentView = view
        panel.setFrame(screen.frame, display: false)
        return panel
    }

    private func end(_ outcome: Outcome) {
        guard Self.open === self else { return }
        Self.open = nil
        EventLine.remove(keys)
        keys = nil
        if let displays { NotificationCenter.default.removeObserver(displays) }
        displays = nil
        for panel in panels { panel.orderOut(nil) }
        panels = []
        NSCursor.arrow.set()
        done(outcome)
    }
}

/// A borderless window that still takes the keyboard, so Escape reaches it.
@MainActor
private final class ScreenGrabPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// One display's picture under a shade, and the part being dragged over clear of it.
@MainActor
final class ScreenGrabView: NSView {
    /// What was dragged over, or nothing where the drag was called off.
    var onEnd: ((CGImage?) -> Void)?

    private let image: CGImage
    private let shade = CAShapeLayer()
    private let edge = CAShapeLayer()
    private var anchor: NSPoint?
    private var selection = NSRect.zero

    /// The least a drag has to cover, either way, to be one.
    static let least: CGFloat = 4

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contents = image
        layer?.contentsGravity = .resize
        shade.fillRule = .evenOdd
        shade.fillColor = NSColor.black.withAlphaComponent(0.28).cgColor
        edge.fillColor = nil
        edge.strokeColor = NSColor.white.cgColor
        edge.lineWidth = 1
        for each in [shade, edge] { layer?.addSublayer(each) }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(Localized.text("Screen"))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func layout() {
        super.layout()
        mark(selection)
    }

    override func mouseDown(with event: NSEvent) { press(at: convert(event.locationInWindow, from: nil)) }
    override func mouseDragged(with event: NSEvent) { drag(to: convert(event.locationInWindow, from: nil)) }
    override func mouseUp(with event: NSEvent) { release() }
    override func rightMouseDown(with event: NSEvent) { onEnd?(nil) }

    func press(at point: NSPoint) {
        anchor = point
        mark(.zero)
    }

    func drag(to point: NSPoint) {
        guard let anchor else { return }
        let to = NSPoint(x: min(max(point.x, 0), bounds.width), y: min(max(point.y, 0), bounds.height))
        mark(NSRect(x: min(anchor.x, to.x), y: min(anchor.y, to.y), width: abs(to.x - anchor.x), height: abs(to.y - anchor.y)))
    }

    func release() {
        anchor = nil
        guard selection.width >= Self.least, selection.height >= Self.least else { onEnd?(nil); return }
        let part = Self.pixels(
            under: selection, of: bounds.size, in: CGSize(width: image.width, height: image.height))
        onEnd?(image.cropping(to: part))
    }

    /// The pixels of a picture `size` large under a part of the view it fills, both counted from the top left.
    static func pixels(under part: NSRect, of view: CGSize, in size: CGSize) -> CGRect {
        guard view.width > 0, view.height > 0 else { return .zero }
        let across = size.width / view.width, down = size.height / view.height
        return CGRect(
            x: part.minX * across, y: part.minY * down, width: part.width * across, height: part.height * down
        ).integral.intersection(CGRect(origin: .zero, size: size))
    }

    private func mark(_ part: NSRect) {
        selection = part
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let path = CGMutablePath()
        path.addRect(bounds)
        if !part.isEmpty { path.addRect(part) }
        shade.frame = bounds
        edge.frame = bounds
        shade.path = path
        edge.path = part.isEmpty ? nil : CGPath(rect: part.insetBy(dx: -0.5, dy: -0.5), transform: nil)
        CATransaction.commit()
    }
}
