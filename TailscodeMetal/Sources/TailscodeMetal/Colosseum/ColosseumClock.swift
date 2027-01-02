import Foundation
import QuartzCore

/// What asks a world for its frames: the display itself for one that fills a screen, the beat of everything around it
/// for a small window.
protocol ColosseumClock: AnyObject {
    var isPaused: Bool { get set }
    var preferredFrameRateRange: CAFrameRateRange { get set }
    func add(to runLoop: RunLoop, forMode mode: RunLoop.Mode)
    func invalidate()
}

extension CAMetalDisplayLink: ColosseumClock {}

#if os(iOS)
    /// The beat of a small window. It stands among faces and marks that are hung from the main thread thirty times a
    /// second, so its frames are hung there too: each tick puts up the frame the last one asked for, in one transaction
    /// with everything else that moved, and asks for the next. The screen is put together once for all of it, however
    /// long the frame took. The thread that draws never commits a transaction of its own: that lays out every window that
    /// is waiting to be, which UIKit allows on the main thread alone.
    final class GlimpseClock: NSObject, ColosseumClock, @unchecked Sendable {
        private struct Box {
            var drawn: (any CAMetalDrawable)?
            var isDrawing = false
            var isPaused = false
            var isOver = false
            var range: CAFrameRateRange
        }

        private let lock = NSLock()
        private var box: Box
        /// Made, asked and ended on the main thread.
        private var link: CADisplayLink?
        /// What the thread that draws waits on between two frames: a run loop with nothing to wait for ends.
        private let door = Port()
        /// The run loop of that thread, and how it runs.
        private var loop: (loop: RunLoop, mode: RunLoop.Mode)?
        /// Draws the frame for a moment, on the thread the clock was added to, and gives it back unshown.
        private let draw: (Double, GlimpseClock) -> (any CAMetalDrawable)?

        init(_ range: CAFrameRateRange, draw: @escaping (Double, GlimpseClock) -> (any CAMetalDrawable)?) {
            box = Box(range: range)
            self.draw = draw
        }

        var isPaused: Bool {
            get { lock.withLock { box.isPaused } }
            set {
                let isNews = lock.withLock {
                    defer { box.isPaused = newValue }
                    return box.isPaused != newValue
                }
                guard isNews, !newValue else { return }
                DispatchQueue.main.async { [self] in link?.isPaused = false }
            }
        }

        var preferredFrameRateRange: CAFrameRateRange {
            get { lock.withLock { box.range } }
            set {
                lock.withLock { box.range = newValue }
                DispatchQueue.main.async { [self] in link?.preferredFrameRateRange = newValue }
            }
        }

        func add(to runLoop: RunLoop, forMode mode: RunLoop.Mode) {
            runLoop.add(door, forMode: mode)
            self.loop = (runLoop, mode)
            let loop = UncheckedLoop(loop: runLoop.getCFRunLoop(), mode: mode.rawValue as CFString)
            DispatchQueue.main.async { [self] in
                let (isOver, range) = lock.withLock { (box.isOver, box.range) }
                guard !isOver else { return }
                let link = CADisplayLink(target: GlimpseTick { [weak self] in self?.tick($0, asking: loop) }, selector: #selector(GlimpseTick.tick(_:)))
                link.preferredFrameRateRange = range
                link.add(to: .main, forMode: .common)
                self.link = link
            }
        }

        /// Ends it, on the thread it was added to.
        func invalidate() {
            if let loop { loop.loop.remove(door, forMode: loop.mode) }
            loop = nil
            lock.withLock { (box.isOver, box.drawn) = (true, nil) }
            DispatchQueue.main.async { [self] in
                link?.invalidate()
                link = nil
            }
        }

        /// Hangs what has been drawn and asks for the next, unless that is still being drawn. One that has been paused goes
        /// on until its last frame hangs.
        private func tick(_ link: CADisplayLink, asking loop: UncheckedLoop) {
            let (drawn, isDrawing, isPaused) = lock.withLock {
                defer {
                    box.drawn = nil
                    if !box.isPaused { box.isDrawing = true }
                }
                return (box.drawn, box.isDrawing, box.isPaused)
            }
            drawn?.present()
            guard !isDrawing else { return }
            guard !isPaused else { return link.isPaused = true }
            let moment = link.targetTimestamp
            CFRunLoopPerformBlock(loop.loop, loop.mode) { [self] in
                let drawn = draw(moment, self)
                lock.withLock {
                    box.isDrawing = false
                    if !box.isOver { box.drawn = drawn }
                }
            }
            CFRunLoopWakeUp(loop.loop)
        }
    }

    /// A run loop of another thread, which may be handed work and woken from any.
    private struct UncheckedLoop: @unchecked Sendable {
        let loop: CFRunLoop
        let mode: CFString
    }

    /// Hears a display link for a clock, which the link would otherwise keep for as long as it runs.
    private final class GlimpseTick: NSObject {
        private let heard: (CADisplayLink) -> Void

        init(_ heard: @escaping (CADisplayLink) -> Void) { self.heard = heard }

        @objc func tick(_ link: CADisplayLink) { heard(link) }
    }
#endif
