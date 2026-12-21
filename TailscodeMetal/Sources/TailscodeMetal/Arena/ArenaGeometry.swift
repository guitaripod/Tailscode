import Foundation
@preconcurrency import Metal
import TailscodeCore

/// Writes a scene's triangles and sprites into a frame's buffers: every layer as triangle fans from
/// its outlines' first points, one bounds quad a shape, and twelve floats a sprite. Buffers that
/// are too small are replaced with ones half as big again before anything is written.
enum ArenaGeometry {
    struct Range {
        var start: Int
        var count: Int
    }

    struct Layout {
        var layers: [Range]
        var quads: [Int]
    }

    static func write(_ scene: ArenaScene, into slot: ArenaRenderer.Slot, device: MTLDevice) -> Layout {
        var vertices = 0
        var fills = 0
        for contour in scene.contours where contour.count >= 3 { vertices += Int(contour.count - 2) * 3 }
        for item in scene.items { if case .fill = item { fills += 1 } }
        vertices += fills * 6
        let pointStride = MemoryLayout<SIMD2<Float>>.stride
        ensure(&slot.vertices, bytes: vertices * pointStride, device: device)
        ensure(&slot.sprites, bytes: scene.sprites.count * ArenaRenderer.spriteFloats * MemoryLayout<Float>.stride, device: device)
        var layout = Layout(layers: [], quads: [])
        layout.layers.reserveCapacity(scene.layers.count)
        layout.quads.reserveCapacity(fills)
        let out = slot.vertices.contents().bindMemory(to: SIMD2<Float>.self, capacity: max(1, vertices))
        var written = 0
        scene.points.withUnsafeBufferPointer { points in
            func point(_ index: Int32) -> SIMD2<Float> {
                SIMD2(points[Int(index) * 2], points[Int(index) * 2 + 1])
            }
            for layer in scene.layers {
                let start = written
                for index in Int(layer.contourStart)..<Int(layer.contourStart + layer.contourCount) {
                    let contour = scene.contours[index]
                    guard contour.count >= 3 else { continue }
                    let first = point(contour.start)
                    var previous = point(contour.start + 1)
                    for n in 2..<contour.count {
                        let next = point(contour.start + n)
                        out[written] = first
                        out[written + 1] = previous
                        out[written + 2] = next
                        written += 3
                        previous = next
                    }
                }
                layout.layers.append(Range(start: start, count: written - start))
            }
        }
        for item in scene.items {
            guard case .fill(let fill) = item else { continue }
            layout.quads.append(written)
            let a = SIMD2(fill.minX, fill.minY), b = SIMD2(fill.maxX, fill.minY)
            let c = SIMD2(fill.maxX, fill.maxY), d = SIMD2(fill.minX, fill.maxY)
            out[written] = a
            out[written + 1] = b
            out[written + 2] = c
            out[written + 3] = a
            out[written + 4] = c
            out[written + 5] = d
            written += 6
        }
        let sprites = slot.sprites.contents().bindMemory(
            to: Float.self, capacity: max(1, scene.sprites.count * ArenaRenderer.spriteFloats))
        for (n, sprite) in scene.sprites.enumerated() {
            let base = n * ArenaRenderer.spriteFloats
            sprites[base] = sprite.x
            sprites[base + 1] = sprite.y
            sprites[base + 2] = sprite.radius
            sprites[base + 3] = sprite.width
            sprites[base + 4] = sprite.red
            sprites[base + 5] = sprite.green
            sprites[base + 6] = sprite.blue
            sprites[base + 7] = sprite.alpha
            sprites[base + 8] = Float(sprite.kind.rawValue)
            sprites[base + 9] = 0
            sprites[base + 10] = 0
            sprites[base + 11] = 0
        }
        return layout
    }

    private static func ensure(_ buffer: inout MTLBuffer, bytes: Int, device: MTLDevice) {
        guard bytes > buffer.length else { return }
        if let grown = device.makeBuffer(length: max(bytes, buffer.length * 3 / 2), options: .storageModeShared) {
            buffer = grown
        }
    }
}
