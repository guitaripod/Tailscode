import CColosseum
import Foundation
import TailscodeCore

/// Draws the Colosseum's frames into a picture nobody sees, for a snapshot or a tool that saves them.
public final class ColosseumDarkroom {
    private let stage: ColosseumStage
    private var size = (width: 0, height: 0)
    /// A texture of its own beside the world's, where a frame lands.
    private static let paper: Int32 = 60

    public init(stage: ColosseumStage) { self.stage = stage }

    public convenience init(parts: [(name: String, text: String)]? = nil) throws {
        try self.init(stage: ColosseumStage(parts: parts ?? ColosseumShaders.parts))
    }

    public var name: String { stage.renderer }

    /// Draws `frame` on paper of its own size and sends it off.
    public func expose(_ frame: ColosseumFrame) {
        size = (frame.width, frame.height)
        _ = tailscode_colosseum_target(stage.handle, Self.paper, Int32(frame.width), Int32(frame.height), 0, 0)
        stage.draw(frame, into: tailscode_colosseum_framebuffer(stage.handle, Self.paper))
    }

    /// Waits until everything sent off is drawn.
    public func finish() { stage.finish() }

    /// Milliseconds the GPU spent on a frame, on average since the last ask.
    public func gpuTime() -> Double? { stage.gpuTime() }

    /// Saves the last frame drawn as a PNG, what the world leaves clear left clear.
    public func save(to path: String) -> Bool {
        var pixels = [UInt8](repeating: 0, count: size.width * size.height * 4)
        guard tailscode_colosseum_read(stage.handle, Self.paper, &pixels) != 0 else { return false }
        return tailscode_colosseum_png(path, pixels, Int32(size.width), Int32(size.height)) != 0
    }

    /// The last frame drawn as a small window would leave it behind.
    public func still() -> ColosseumStill? {
        var pixels = Data(count: size.width * size.height * 4)
        let isRead = pixels.withUnsafeMutableBytes { bytes in
            bytes.bindMemory(to: UInt8.self).baseAddress.map { tailscode_colosseum_read(stage.handle, Self.paper, $0) != 0 } ?? false
        }
        return isRead ? ColosseumStill(width: size.width, height: size.height, pixels: ColosseumBytes(pixels)) : nil
    }
}
