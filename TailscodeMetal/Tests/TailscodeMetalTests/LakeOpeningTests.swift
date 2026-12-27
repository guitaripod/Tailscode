import Foundation
import Metal
import QuartzCore
import Testing

#if canImport(AppKit)
import AppKit
#endif

@testable import TailscodeMetal

/// Opening the Journal never waits for Metal: compiling the lake's programs held the interface's thread
/// for a second on an iPhone Air.
@Suite struct LakeOpeningTests {
    /// Builds a kit only when it is let to, and remembers on which thread it was asked.
    private final class Workshop: @unchecked Sendable {
        private let gate = DispatchSemaphore(value: 0)
        private let asked = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var onMain: [Bool] = []

        var asks: [Bool] { lock.withLock { onMain } }

        func build() -> LakeKit? {
            lock.withLock { onMain.append(Thread.isMainThread) }
            asked.signal()
            gate.wait()
            return LakeKit(device: LakeKit.screen)
        }

        func open() { gate.signal() }

        func wasAsked() async -> Bool {
            await withCheckedContinuation { answer in
                DispatchQueue.global().async { answer.resume(returning: self.asked.wait(timeout: .now() + 20) == .success) }
            }
        }
    }

    @MainActor @Test(.enabled(if: LakeKit.screen != nil))
    func aLakeIsMadeAndStartedWhileItsProgramsAreStillCompiling() async throws {
        let workshop = Workshop()
        let engine = LakeEngine(build: workshop.build)
        let view = LakeView(engine: engine)
        view.dress = LakeDress(ground: .init(red: 0, green: 0, blue: 0), isDark: true)
        #expect(workshop.asks.isEmpty)
        let layer = CAMetalLayer()
        layer.device = LakeKit.screen
        engine.start(on: layer)
        view.stroke()
        view.isStill = true
        #expect(await workshop.wasAsked())
        #expect(workshop.asks == [false])
        workshop.open()
    }

    @MainActor @Test(.enabled(if: LakeKit.screen != nil))
    func aPageClosedWhileTheProgramsCompileLetsGoOfItsLake() async throws {
        let workshop = Workshop()
        weak var gone: LakeEngine?
        do {
            let engine = LakeEngine(build: workshop.build)
            gone = engine
            let layer = CAMetalLayer()
            layer.device = LakeKit.screen
            engine.start(on: layer)
            #expect(await workshop.wasAsked())
            engine.stop()
        }
        workshop.open()
        for _ in 0..<400 where gone != nil { try await Task.sleep(for: .milliseconds(25)) }
        #expect(gone == nil)
    }

    #if canImport(AppKit)
        /// The sky that stands in has its blue at the top and meets the page at its foot, on a Mac too, whose
        /// layers count from the bottom.
        @MainActor @Test(.enabled(if: LakeKit.screen != nil), arguments: [true, false])
        func theSkyThatStandsInRunsOutIntoThePage(isDark: Bool) throws {
            let workshop = Workshop()
            defer { workshop.open() }
            let room = NSRect(x: 0, y: 0, width: 120, height: 200)
            let window = NSWindow(contentRect: room, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let view = LakeView(engine: LakeEngine(build: workshop.build))
            view.frame = room
            let tone = isDark ? 0.0 : 0.949
            view.dress = LakeDress(ground: .init(red: tone, green: tone, blue: tone), isDark: isDark)
            window.contentView = view
            window.layoutIfNeeded()
            let picture = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: picture)
            let top = try #require(picture.colorAt(x: picture.pixelsWide / 2, y: 1)?.usingColorSpace(.sRGB))
            let foot = try #require(picture.colorAt(x: picture.pixelsWide / 2, y: picture.pixelsHigh - 1)?.usingColorSpace(.sRGB))
            #expect(top.blueComponent > top.redComponent + 0.2, "\(top)")
            #expect(abs(foot.redComponent - tone) < 0.03 && abs(foot.blueComponent - tone) < 0.03, "\(foot)")
        }
    #endif
}
