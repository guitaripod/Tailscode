import Foundation

/// The order a raid is laid down in, from the farthest to what is read.
enum RaidLayer: Int, CaseIterable, Sendable {
    /// What is far and the floor.
    case back
    /// What lies on the floor, and what is behind the boss.
    case ground, behind
    case boss
    /// The army, the farthest first, and what flies over it.
    case army, over
    /// What drifts between the fight and the eye, and what lies over the whole of it.
    case air, veil
    /// What is read, and what may cover even that.
    case page, top

    /// What is seen of a raid, and what is read of it.
    static let seen = allCases.filter { $0.rawValue < page.rawValue }
    static let read = allCases.filter { $0.rawValue >= page.rawValue }
}

/// Collects a raid's quads and lays them out for a renderer: strictly in the order they were put, those
/// that follow one another and are drawn the same way together. Places are pixels already.
struct RaidCanvas {
    typealias Light = SIMD3<Float>
    typealias Four = SIMD4<Float>
    typealias Textures = (ColosseumTexture, ColosseumTexture, ColosseumTexture)

    private struct Run {
        var program: ColosseumProgram
        var blend: ColosseumBatch.Blend
        var textures: Textures
        var count: Int

        func isLike(_ other: Run) -> Bool {
            program == other.program && blend == other.blend && textures.0 == other.textures.0 && textures.1 == other.textures.1 && textures.2 == other.textures.2
        }
    }

    private struct Sheet {
        var quads: [ColosseumQuad] = []
        var runs: [Run] = []
    }

    private var sheets = [Sheet](repeating: Sheet(), count: RaidLayer.allCases.count)
    private(set) var lamps: [ColosseumQuad] = []
    /// How far everything that is not read is shaken, in pixels.
    var shift = SIMD2<Float>(0, 0)

    mutating func clear() {
        for index in sheets.indices {
            sheets[index].quads.removeAll(keepingCapacity: true)
            sheets[index].runs.removeAll(keepingCapacity: true)
        }
        lamps.removeAll(keepingCapacity: true)
    }

    mutating func put(
        _ layer: RaidLayer, _ program: ColosseumProgram, _ blend: ColosseumBatch.Blend = .over, textures: Textures = (.frame, .frame, .frame), _ quad: ColosseumQuad
    ) {
        sheets[layer.rawValue].quads.append(quad)
        count(Run(program: program, blend: blend, textures: textures, count: 1), on: layer.rawValue)
    }

    private mutating func count(_ run: Run, on index: Int) {
        let last = sheets[index].runs.count - 1
        if last >= 0, sheets[index].runs[last].isLike(run) { sheets[index].runs[last].count += run.count } else { sheets[index].runs.append(run) }
    }

    /// Something stood up on the screen, its middle at a pixel, shaken with the world.
    mutating func stand(
        _ layer: RaidLayer, _ program: ColosseumProgram, _ blend: ColosseumBatch.Blend = .over, textures: Textures = (.frame, .frame, .frame), _ x: Float, _ y: Float,
        _ width: Float, _ height: Float, turn: Float = 0, kind: Int = 0, seed: Float = 0, t: Float = 0, color: Four, a: Four = Four(), b: Four = Four()
    ) {
        put(
            layer, program, blend, textures: textures,
            ColosseumQuad(rect: Four(x + shift.x, y + shift.y, width, height), m: Four(turn, Float(kind), seed, t), color: color, a: a, b: b))
    }

    /// Light of `kind` added at a pixel.
    mutating func light(
        _ layer: RaidLayer, _ kind: ColosseumLightKind, _ x: Float, _ y: Float, _ width: Float, _ height: Float, turn: Float = 0, seed: Float = 0, t: Float = 0, tint: Light,
        alpha: Float, a: Four = Four()
    ) {
        guard alpha > 0.004, abs(width) > 0.5, abs(height) > 0.5 else { return }
        stand(
            layer, .fx, .glow, textures: (.frame, .frame, .grit), x, y, width, height, turn: turn, kind: kind.rawValue, seed: seed, t: t, color: Four(tint, alpha), a: a)
    }

    /// Something that lies on the floor, its middle at a place of it and its size in units; `part` is how much of the
    /// shadow's picture it shows.
    mutating func lie(
        _ layer: RaidLayer, _ kind: RaidGroundKind, at place: RaidPlace, _ width: Float, _ depth: Float, turn: Float = 0, seed: Float = 0, t: Float = 0, tint: Light, alpha: Float,
        dark: Float = 0, covers: Float = 0, part: Four = Four()
    ) {
        guard alpha > 0.004 || dark > 0.004 else { return }
        put(
            layer, .lie, .over, textures: (kind == .shadow ? .shadow : .frame, .frame, .grit),
            ColosseumQuad(
                rect: Four(place.x, place.z, width, depth), m: Four(turn, Float(kind.rawValue), seed, t), color: Four(tint, alpha), a: part, b: Four(dark, covers, 0, 0)))
    }

    /// A lamp whose light falls on everything near it, its middle at a pixel.
    mutating func lamp(_ x: Float, _ y: Float, _ width: Float, _ height: Float, tint: Light, gain: Float, falloff: Float = 3) {
        guard gain > 0.004 else { return }
        lamps.append(ColosseumQuad(rect: Four(x, y, width, height), m: Four(), color: Four(tint, gain), a: Four(falloff, 0, 0, 0), b: Four()))
    }

    /// Takes what a board's canvas has of `shelves` as it is.
    mutating func take(_ canvas: ColosseumCanvas, _ shelves: [ColosseumShelf], on layer: RaidLayer) {
        for shelf in shelves where !canvas.shelves[shelf.rawValue].isEmpty {
            sheets[layer.rawValue].quads.append(contentsOf: canvas.shelves[shelf.rawValue])
            count(Run(program: shelf.program, blend: shelf.blend, textures: shelf.textures, count: canvas.shelves[shelf.rawValue].count), on: layer.rawValue)
        }
    }

    /// Writes the lamps' light, unless the last one `shines` no less, and then all of the layers into `target`.
    func write(into frame: inout ColosseumFrame, target: ColosseumTexture, shines: Bool = true) {
        if shines { shine(into: &frame) }
        let start = frame.batches.count
        lay(RaidLayer.allCases, into: &frame)
        frame.passes.append(ColosseumPass(target, clears: true, first: start, count: frame.batches.count - start))
    }

    /// Writes what is seen into `.fight`, which is smaller than the screen, and that and what is read on the screen.
    func write(into frame: inout ColosseumFrame, lifted by: ColosseumQuad) {
        shine(into: &frame)
        let start = frame.batches.count
        lay(RaidLayer.seen, into: &frame)
        frame.passes.append(ColosseumPass(.fight, clears: true, first: start, count: frame.batches.count - start))
        let last = frame.batches.count
        ColosseumCanvas.batch([by], program: .lift, blend: .replace, textures: (.fight, .frame, .frame), into: &frame)
        lay(RaidLayer.read, into: &frame)
        frame.passes.append(ColosseumPass(.frame, clears: true, first: last, count: frame.batches.count - last))
    }

    private func shine(into frame: inout ColosseumFrame) {
        let first = frame.batches.count
        ColosseumCanvas.batch(lamps, program: .lamp, blend: .add, into: &frame)
        frame.passes.append(ColosseumPass(.light, clears: true, first: first, count: frame.batches.count - first))
    }

    private func lay(_ layers: [RaidLayer], into frame: inout ColosseumFrame) {
        for layer in layers {
            let sheet = sheets[layer.rawValue]
            var at = frame.quads.count
            frame.quads.append(contentsOf: sheet.quads)
            for run in sheet.runs {
                frame.batches.append(ColosseumBatch(run.program, run.blend, buffer: .frame, first: at, count: run.count, textures: run.textures))
                at += run.count
            }
        }
    }
}

/// The things that lie on the floor, numbered as their shader names them.
enum RaidGroundKind: Int, Sendable {
    /// A soft dark spot under a foot.
    case shade = 0
    /// A circle of signs, drawn as `t` goes to one.
    case circle
    /// A wave going out.
    case wave
    /// Where something will come down, filling as `t` goes to one.
    case mark
    /// Broken stone, glowing and then not.
    case crater
    /// A pool.
    case pool
    /// A round light.
    case glow
    /// A ring round one that is chosen.
    case ring
    /// A lane where something will come down.
    case lane
    /// The boss's own shadow.
    case shadow
}
