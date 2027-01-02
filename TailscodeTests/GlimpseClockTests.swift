import Metal
import TailscodeCore
import TailscodeMetal
import Testing
import UIKit

@testable import Tailscode

/// A small window onto the Colosseum draws on a thread of its own and hangs each frame from the main one, so either of
/// the two can leave the other waiting.
@MainActor
@Suite("A small window's beat", .serialized, .enabled(if: MTLCreateSystemDefaultDevice() != nil))
struct GlimpseClockTests {
    /// Counts frames on the thread that draws.
    private final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var frames = 0
        var count: Int { lock.withLock { frames } }
        func add() { lock.withLock { frames += 1 } }
    }

    private static func world(in window: UIWindow, tally: Tally) -> ColosseumMetalView {
        let world = ColosseumMetalView(frame: CGRect(x: 0, y: 100, width: 390, height: 96), pace: 1, glimpse: true)
        world.meter = { _, _ in tally.add() }
        window.addSubview(world)
        world.show(wall: AgentDemo.colosseumWall(now: Date(), beat: 0), hour: nil, theme: ThemeSelection.theme, style: ColosseumStyleStore.current)
        return world
    }

    /// The scene of the app the tests run in: a window without one is never shown.
    private static func scene() throws -> UIWindowScene {
        try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    }

    private static func window() throws -> UIWindow {
        let window = UIWindow(windowScene: try scene())
        window.isHidden = false
        return window
    }

    private static func wait(for frames: Int, _ tally: Tally) async throws {
        let start = tally.count
        for _ in 0..<200 where tally.count < start + frames { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test("it draws while it is seen, rests while nobody sees it and goes on once somebody does")
    func rest() async throws {
        let window = try Self.window(), tally = Tally(), world = Self.world(in: window, tally: tally)
        try await Self.wait(for: 5, tally)
        world.isUnseen = true
        try await Task.sleep(for: .milliseconds(300))
        let before = tally.count
        try await Task.sleep(for: .milliseconds(700))
        #expect(before >= 5 && tally.count == before)
        world.isUnseen = false
        try await Self.wait(for: 5, tally)
        #expect(tally.count >= before + 5)
        world.stop()
        window.isHidden = true
    }
}
