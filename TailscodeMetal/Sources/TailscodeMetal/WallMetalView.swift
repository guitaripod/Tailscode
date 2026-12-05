import Metal
import MetalKit
import QuartzCore
import TailscodeCore

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The wall's ground: one `MTKView` that asks `sceneProvider` for a scene once a frame and draws it with
/// a `WallRenderer`. The words sit above it in the client's own views, so it never takes a touch.
@MainActor
public final class WallMetalView: MTKView {
    /// Asked once per frame with `CACurrentMediaTime()`; nil draws nothing.
    public var sceneProvider: ((_ t: TimeInterval) -> WallScene?)?

    /// The frames a second the view runs at; 0 pauses it.
    public var framesPerSecond: Int = 0 {
        didSet { if framesPerSecond != oldValue { applyFrameRate() } }
    }

    public static var isSupported: Bool { MTLCreateSystemDefaultDevice() != nil }

    /// Seconds the last finished frame spent on the GPU.
    public var lastGPUTime: Double { renderer?.lastGPUTime ?? 0 }

    /// Every finished frame's GPU time since the view was made.
    public var gpuTally: WallGPUTally { renderer?.gpuTally ?? WallGPUTally() }

    /// Told the calling thread's CPU time each drawn frame took, from asking for the scene to
    /// committing it. Nil, the frame reads no clock.
    public var onFrameDrawn: ((_ cpuSeconds: TimeInterval) -> Void)?

    private var renderer: WallRenderer?
    private var queue: MTLCommandQueue?

    private var link: CADisplayLink?
    private var lastTick = CACurrentMediaTime()

    public init(frame: CGRect) {
        let device = MTLCreateSystemDefaultDevice()
        super.init(frame: frame, device: device)
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        isPaused = true
        enableSetNeedsDisplay = false
        autoResizeDrawable = true
        #if os(macOS)
        (layer as? CAMetalLayer)?.isOpaque = true
        #else
        isOpaque = true
        isUserInteractionEnabled = false
        #endif
        if let device {
            renderer = WallRenderer(device: device, pixelFormat: colorPixelFormat)
            queue = device.makeCommandQueue()
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not available") }

    /// Renders one frame now, even while paused.
    public func drawOnce() { draw() }

    public override func draw(_ rect: CGRect) {
        lastTick = CACurrentMediaTime()
        guard let meter = onFrameDrawn else {
            drawFrame()
            return
        }
        let began = Self.threadTime()
        if drawFrame() { meter(Self.threadTime() - began) }
    }

    @discardableResult
    private func drawFrame() -> Bool {
        guard let renderer, let queue, drawableSize.width >= 1, drawableSize.height >= 1,
            let scene = sceneProvider?(CACurrentMediaTime()),
            let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
            let buffer = queue.makeCommandBuffer()
        else { return false }
        let pointsPerPixel = bounds.width / drawableSize.width
        renderer.encode(
            scene, commandBuffer: buffer, pass: pass, drawableSize: drawableSize, pointsPerPixel: pointsPerPixel)
        buffer.present(drawable)
        buffer.commit()
        return true
    }

    private static func threadTime() -> TimeInterval {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000
    }

    #if os(macOS)
    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyFrameRate()
    }
    #else
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        applyFrameRate()
    }
    #endif

    /// Makes the display link again when it has gone two seconds without a frame while the view is
    /// meant to be running, and says whether it had to. Asked once a second by the wall's own clock.
    @discardableResult
    public func reviveIfStalled() -> Bool {
        guard framesPerSecond >= 2, window != nil, CACurrentMediaTime() - lastTick > 2 else { return false }
        applyFrameRate()
        draw()
        return true
    }

    /// Runs the frames on a display link of the view's own, made again whenever the view changes
    /// window, never on `MTKView`'s internal loop: on a Mac that loop can stop firing while it still
    /// reads as running (a display that slept, a scaled screen reconfigured), and the wall then kept
    /// an old frame of glass under words that had moved on until the view was hidden and shown.
    private func applyFrameRate() {
        link?.invalidate()
        link = nil
        isPaused = true
        guard framesPerSecond > 0, window != nil else { return }
        let cap = Float(min(max(framesPerSecond, 1), 60))
        #if os(macOS)
        let next = displayLink(target: WallLinkTarget(self), selector: #selector(WallLinkTarget.tick))
        #else
        let next = CADisplayLink(target: WallLinkTarget(self), selector: #selector(WallLinkTarget.tick))
        #endif
        next.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: cap, preferred: cap)
        next.add(to: .main, forMode: .common)
        link = next
        lastTick = CACurrentMediaTime()
    }
}

/// What a display link holds instead of the view, so the link never keeps the view alive.
private final class WallLinkTarget: NSObject {
    private weak var view: WallMetalView?

    @MainActor init(_ view: WallMetalView) { self.view = view }

    @MainActor @objc func tick() { view?.drawOnce() }
}
