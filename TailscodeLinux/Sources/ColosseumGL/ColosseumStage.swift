import CColosseum
import Foundation
import TailscodeCore

/// An OpenGL context that draws the Colosseum's frames. It belongs to the thread that opened it.
public final class ColosseumStage {
    public struct Refusal: Error, CustomStringConvertible {
        public let description: String
    }

    private let stage: OpaquePointer
    private var counts: [Int32: Int] = [:]

    /// Opens a context on `display`, or on the first GPU there is, and builds every program.
    public init(display: UnsafeMutableRawPointer? = nil, parts: [(name: String, text: String)] = ColosseumShaders.parts) throws {
        var reason: UnsafePointer<CChar>?
        guard let opened = tailscode_colosseum_open(display, &reason) else {
            throw Refusal(description: reason.map { String(cString: $0) } ?? "no OpenGL")
        }
        stage = opened
        for program in ColosseumProgram.allCases {
            let source = ColosseumShaders.glsl(program, parts: parts)
            tailscode_colosseum_program(stage, program.rawValue, source.vertex, source.fragment)
        }
        var log = [CChar](repeating: 0, count: 4096)
        for program in ColosseumProgram.allCases where tailscode_colosseum_ready(stage, program.rawValue, &log, Int32(log.count)) == 0 {
            throw Refusal(description: "\(program.name): " + log.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
        }
    }

    deinit { tailscode_colosseum_close(stage) }

    public var renderer: String { String(cString: tailscode_colosseum_renderer(stage)) }
    /// Whether the processor is drawing for want of a GPU.
    public var isSoftware: Bool { tailscode_colosseum_is_software(stage) != 0 }
    public var handle: OpaquePointer { stage }

    /// Draws a frame into a framebuffer, everything it needs readied first.
    public func draw(_ frame: ColosseumFrame, into framebuffer: UInt32) {
        for texture in frame.drops { tailscode_colosseum_drop(stage, texture.rawValue) }
        for picture in frame.pictures where picture.pixels.count >= picture.length {
            if let part = picture.part {
                _ = tailscode_colosseum_part(
                    stage, picture.texture.rawValue, Int32(picture.width), Int32(picture.height), Int32(part.column), Int32(picture.row), Int32(part.columns),
                    Int32(picture.rows), Int32(picture.depth), picture.pixels.base)
                continue
            }
            _ = tailscode_colosseum_picture(
                stage, picture.texture.rawValue, Int32(picture.width), Int32(picture.height), Int32(picture.row), Int32(picture.rows), picture.pixels.base,
                picture.ends ? 1 : 0)
        }
        for mold in frame.molds {
            tailscode_colosseum_mold(
                stage, Int32(mold.slot), mold.corners.base, Int32(mold.corners.count), mold.triangles.base, Int32(mold.triangles.count))
        }
        for target in frame.targets {
            _ = tailscode_colosseum_target(
                stage, target.texture.rawValue, Int32(target.width), Int32(target.height), target.isDeep ? 1 : 0, target.shrinks ? 1 : 0)
        }
        for patch in frame.patches {
            _ = patch.pixels.withUnsafeBytes {
                tailscode_colosseum_patch(
                    stage, ColosseumTexture.words.rawValue, Int32(patch.x), Int32(patch.y), Int32(patch.width), Int32(patch.height), $0.baseAddress)
            }
        }
        for upload in frame.uploads {
            upload.quads.withUnsafeBytes {
                tailscode_colosseum_buffer(
                    stage, upload.buffer.rawValue, $0.baseAddress?.assumingMemoryBound(to: Float.self), Int32(upload.quads.count))
            }
        }
        withUnsafeBytes(of: frame.uniforms) { uniforms in
            frame.quads.withUnsafeBytes { quads in
                frame.passes.withUnsafeBytes { passes in
                    frame.batches.withUnsafeBytes { batches in
                        frame.points.withUnsafeBytes { points in
                            frame.fills.withUnsafeBytes { fills in
                                frame.bones.withUnsafeBytes { bones in
                                    frame.draws.withUnsafeBytes { draws in
                                        var drawn = TailscodeColosseumFrame(
                                            uniforms: uniforms.baseAddress?.assumingMemoryBound(to: Float.self), uniform_count: Int32(uniforms.count / 4),
                                            quads: quads.baseAddress?.assumingMemoryBound(to: Float.self), quad_count: Int32(frame.quads.count),
                                            passes: passes.baseAddress?.assumingMemoryBound(to: TailscodeColosseumPass.self), pass_count: Int32(frame.passes.count),
                                            batches: batches.baseAddress?.assumingMemoryBound(to: TailscodeColosseumBatch.self), batch_count: Int32(frame.batches.count),
                                            points: points.baseAddress?.assumingMemoryBound(to: Float.self), point_count: Int32(frame.points.count),
                                            fills: fills.baseAddress?.assumingMemoryBound(to: TailscodeColosseumFill.self), fill_count: Int32(frame.fills.count),
                                            bones: bones.baseAddress?.assumingMemoryBound(to: Float.self), bone_rows: Int32(frame.bones.count),
                                            draws: draws.baseAddress?.assumingMemoryBound(to: TailscodeColosseumDraw.self), draw_count: Int32(frame.draws.count))
                                        tailscode_colosseum_draw(stage, &drawn, framebuffer, Int32(frame.width), Int32(frame.height))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    public func finish() { tailscode_colosseum_finish(stage) }

    /// Milliseconds the GPU spent on a frame, on average since the last ask.
    public func gpuTime() -> Double? {
        var frames: Int32 = 0
        let spent = tailscode_colosseum_gpu_time(stage, &frames)
        return frames > 0 ? Double(spent) / Double(frames) / 1_000_000 : nil
    }
}
