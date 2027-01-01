import Foundation
@preconcurrency import Metal

/// The program every terminal is drawn with, built once for the life of the app. It is compiled from its
/// source, which takes an older phone long enough to be felt, so a screen that is a swipe away from a
/// terminal has it built beforehand, off the main thread.
public enum TerminalPipeline {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var states: [MTLPixelFormat: MTLRenderPipelineState] = [:]

    /// Builds it now, if it is not built yet, for the format a terminal’s view draws in.
    public static func warm() async {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        await Task.detached(priority: .utility) { _ = state(on: device, drawing: .bgra8Unorm) }.value
    }

    static func state(on device: MTLDevice, drawing format: MTLPixelFormat) -> MTLRenderPipelineState? {
        lock.withLock {
            if let state = states[format], state.device === device { return state }
            guard let library = TerminalShaders.library(for: device) else { return nil }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "terminal_vertex")
            descriptor.fragmentFunction = library.makeFunction(name: "terminal_fragment")
            descriptor.colorAttachments[0].pixelFormat = format
            descriptor.colorAttachments[0].isBlendingEnabled = true
            descriptor.colorAttachments[0].sourceRGBBlendFactor = .one
            descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
            descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            let state = try? device.makeRenderPipelineState(descriptor: descriptor)
            states[format] = state
            return state
        }
    }
}
