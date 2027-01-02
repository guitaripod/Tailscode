import CoreGraphics
import Foundation
import IOSurface
@preconcurrency import Metal

/// One picture of a face in memory the GPU draws into and the screen shows from, so nobody ever copies it.
public final class FacePlate: @unchecked Sendable {
    public let surface: IOSurface
    let texture: MTLTexture
    public var width: Int { surface.width }
    public var height: Int { surface.height }

    init?(device: MTLDevice, width: Int, height: Int) {
        let row = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * 4)
        guard
            let surface = IOSurface(properties: [
                .width: width, .height: height, .bytesPerElement: 4, .bytesPerRow: row, .pixelFormat: 0x4247_5241 as UInt32,
            ])
        else { return nil }
        if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, space) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0) else { return nil }
        self.surface = surface
        self.texture = texture
    }
}

/// The pictures one face takes turns with: the one on the screen, the one that was there a moment ago and may still be
/// on the glass, and the one being drawn. A face that stands still keeps only what is on the screen.
public final class FacePlates: @unchecked Sendable {
    private struct Turn {
        let plate: FacePlate
        /// When it was taken down, or none while it is on the screen or being drawn.
        var freed: DispatchTime?
    }

    private let lock = NSLock()
    private var turns: [Turn] = []
    private var hung: ObjectIdentifier?

    /// The most pictures one face may have at once, and how long the glass may still show one that was taken down.
    private static let most = 4, glance = DispatchTimeInterval.milliseconds(25)

    public init() {}

    /// A picture nobody sees to draw the next one into, or nil where the screen still has every one of them.
    func take(device: MTLDevice, width: Int, height: Int) -> FacePlate? {
        lock.withLock {
            let past = DispatchTime.now()
            turns.removeAll { $0.freed != nil && ($0.plate.width != width || $0.plate.height != height) }
            if let index = turns.firstIndex(where: { turn in turn.freed.map { $0 + Self.glance <= past } == true && !turn.plate.surface.isInUse }) {
                turns[index].freed = nil
                return turns[index].plate
            }
            guard turns.count < Self.most, let plate = FacePlate(device: device, width: width, height: height) else { return nil }
            turns.append(Turn(plate: plate, freed: nil))
            return plate
        }
    }

    /// `plate` is on the screen from now on, and what was there before it is free.
    public func hang(_ plate: FacePlate) {
        lock.withLock {
            free { ObjectIdentifier($0) == hung }
            hung = ObjectIdentifier(plate)
        }
    }

    /// `plate` was drawn for nobody.
    public func drop(_ plate: FacePlate) { lock.withLock { free { $0 === plate } } }

    /// Nothing of the face is on the screen: all of it goes, but for what is being drawn.
    public func clear() {
        lock.withLock {
            free { ObjectIdentifier($0) == hung }
            hung = nil
            turns.removeAll { $0.freed != nil }
        }
    }

    /// Lets go of every picture but the one on the screen.
    public func rest() { lock.withLock { turns.removeAll { $0.freed != nil } } }

    private func free(_ isIt: (FacePlate) -> Bool) {
        for index in turns.indices where turns[index].freed == nil && isIt(turns[index].plate) { turns[index].freed = .now() }
    }
}
