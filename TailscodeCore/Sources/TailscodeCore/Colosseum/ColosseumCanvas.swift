import Foundation

/// The shelves a frame's quads are laid on, in the order they are drawn, each one program, one way
/// of blending and one set of textures. Anybody may lay a quad on any shelf at any time; the order
/// of drawing is the shelves' and never the callers'.
enum ColosseumShelf: Int, CaseIterable {
    case far
    /// Behind the islands: what goes up from one row and comes down on another.
    case farLight, farAura, farGear, farFace
    case isle
    case grass
    /// The bank of earth against the front of the glass.
    case bank
    case backLight, shade, stone, engine, cloth, stem, leaf, flame
    case backGear, aura, face, gear
    case crystal, fringe, fore
    case light, smoke, fog
    /// The glass the words stand behind, over everything the fight throws about, and what is let
    /// into it: the middle of each plate, which nothing shows through, then what is round it.
    case glass, pane, plate, glyph, word
    case callout
    case overPlate, overGlyph, overWord
    case veil

    var program: ColosseumProgram {
        switch self {
        case .far: return .far
        case .farLight, .backLight, .light: return .fx
        case .farGear, .backGear, .gear: return .gear
        case .farFace, .face: return .face
        case .isle, .pane: return .near
        case .glass: return .glass
        case .plate, .overPlate: return .plate
        case .glyph, .overGlyph: return .glyph
        case .farAura, .aura, .word, .callout, .overWord: return .word
        case .grass, .stem, .fringe: return .blade
        case .shade: return .shade
        case .stone: return .block
        case .engine: return .engine
        case .cloth: return .cloth
        case .leaf, .fore: return .leaf
        case .bank: return .bank
        case .flame: return .flame
        case .crystal: return .crystal
        case .smoke: return .puff
        case .fog, .veil: return .veil
        }
    }

    var blend: ColosseumBatch.Blend {
        switch self {
        case .farLight, .backLight, .light: return .glow
        case .far, .glass: return .replace
        default: return .over
        }
    }

    var textures: (ColosseumTexture, ColosseumTexture, ColosseumTexture) {
        switch self {
        case .far: return (.sky, .light, .dawn)
        case .isle, .pane, .glass: return (.ground, .light, .relief)
        case .farFace, .face: return (.faces, .light, .casting)
        case .farAura, .aura: return (.fires, .frame, .frame)
        case .word, .callout, .overWord: return (.words, .frame, .frame)
        case .bank: return (.bank, .light, .frame)
        case .cloth: return (.marks, .light, .grit)
        case .farLight, .backLight, .light, .fog, .veil: return (.frame, .frame, .grit)
        case .plate, .overPlate, .glyph, .overGlyph, .shade: return (.frame, .frame, .frame)
        default: return (.frame, .light, .grit)
        }
    }

    /// The buffer whose quads are drawn before the frame's own.
    var buffer: ColosseumBuffer? {
        switch self {
        case .grass: return .grass
        case .stem: return .stems
        case .leaf: return .leaves
        case .fringe: return .fringe
        case .fore: return .fore
        default: return nil
        }
    }
}

/// Collects a frame's quads, in points, and lays them out for a renderer in pixels.
struct ColosseumCanvas {
    typealias Light = SIMD3<Float>
    typealias Four = SIMD4<Float>

    /// Pixels a point.
    var scale: Float = 1
    /// How far everything that is not read is shifted, in points, for a blow that shakes the ground.
    var shift = ColosseumPoint(x: 0, y: 0)
    private(set) var shelves: [[ColosseumQuad]] = Array(repeating: [], count: ColosseumShelf.allCases.count)
    private(set) var lamps: [ColosseumQuad] = []

    mutating func clear() {
        for index in shelves.indices { shelves[index].removeAll(keepingCapacity: true) }
        lamps.removeAll(keepingCapacity: true)
    }

    mutating func put(
        _ shelf: ColosseumShelf, _ x: Double, _ y: Double, _ width: Double, _ height: Double, turn: Double = 0, kind: Int = 0,
        seed: Double = 0, t: Double = 0, color: Four, a: Four = Four(), b: Four = Four()
    ) {
        shelves[shelf.rawValue].append(
            ColosseumQuad(
                rect: Four(Float(x + shift.x), Float(y + shift.y), Float(width), Float(height)) * scale,
                m: Four(Float(turn), Float(kind), Float(seed), Float(t)), color: color, a: a, b: b))
    }

    /// Light of `kind` added at a place.
    mutating func light(
        _ shelf: ColosseumShelf, _ kind: ColosseumLightKind, _ x: Double, _ y: Double, _ width: Double, _ height: Double,
        turn: Double = 0, seed: Double = 0, t: Double = 0, tint: Light, alpha: Double, a: Four = Four()
    ) {
        guard alpha > 0.004, abs(width) > 0.05, abs(height) > 0.05 else { return }
        put(shelf, x, y, width, height, turn: turn, kind: kind.rawValue, seed: seed, t: t, color: Four(tint, Float(alpha)), a: a)
    }

    /// A lamp, whose light falls on everything that stands near.
    mutating func lamp(_ x: Double, _ y: Double, _ width: Double, _ height: Double, tint: Light, gain: Double, falloff: Float = 3) {
        guard gain > 0.004 else { return }
        lamps.append(
            ColosseumQuad(
                rect: Four(Float(x), Float(y), Float(width), Float(height)) * scale, m: Four(), color: Four(tint, Float(gain)),
                a: Four(falloff, 0, 0, 0), b: Four()))
    }

    /// Writes the frame's own passes: the lamps' light, then every shelf into `target`. `counts` is
    /// how many quads each kept buffer holds; `shines` whether the light is worked out anew or the last one stays.
    func write(into frame: inout ColosseumFrame, target: ColosseumTexture, counts: [ColosseumBuffer: Int], shines: Bool = true) {
        if shines {
            let first = frame.batches.count
            Self.batch(lamps, program: .lamp, blend: .add, into: &frame)
            frame.passes.append(ColosseumPass(.light, clears: true, first: first, count: frame.batches.count - first))
        }
        let start = frame.batches.count
        for shelf in ColosseumShelf.allCases {
            if let buffer = shelf.buffer, let count = counts[buffer], count > 0 {
                frame.batches.append(
                    ColosseumBatch(shelf.program, shelf.blend, buffer: buffer, first: 0, count: count, textures: shelf.textures))
            }
            Self.batch(
                shelves[shelf.rawValue], program: shelf.program, blend: shelf.blend, textures: shelf.textures, into: &frame)
        }
        frame.passes.append(ColosseumPass(target, clears: true, first: start, count: frame.batches.count - start))
    }

    static func batch(
        _ quads: [ColosseumQuad], program: ColosseumProgram, blend: ColosseumBatch.Blend,
        textures: (ColosseumTexture, ColosseumTexture, ColosseumTexture) = (.frame, .frame, .frame), into frame: inout ColosseumFrame
    ) {
        guard !quads.isEmpty else { return }
        frame.batches.append(
            ColosseumBatch(program, blend, buffer: .frame, first: frame.quads.count, count: quads.count, textures: textures))
        frame.quads.append(contentsOf: quads)
    }
}

/// The shapes light is thrown in, numbered as their shader names them.
enum ColosseumLightKind: Int {
    case glow = 0, dot, ring, streak, slash, beam, shield, circle, bolt, cone, glint, shaft
    case portal = 13, comet
}

extension ColosseumBatch {
    init(
        _ program: ColosseumProgram, _ blend: Blend, buffer: ColosseumBuffer, first: Int, count: Int,
        textures: (ColosseumTexture, ColosseumTexture, ColosseumTexture)
    ) {
        self.init(
            program: program.rawValue, blend: blend.rawValue, buffer: buffer.rawValue, first: Int32(first), count: Int32(count),
            vertices: program.corners, texture0: textures.0.rawValue, texture1: textures.1.rawValue, texture2: textures.2.rawValue)
    }
}

extension ColosseumPass {
    /// Batches drawn into a texture.
    init(_ target: ColosseumTexture, clears: Bool, first: Int, count: Int, scissor: (Int32, Int32, Int32, Int32) = (0, 0, 0, 0)) {
        self.init(
            target: target.rawValue, kind: 0, clears: clears ? 1 : 0, first: Int32(first), count: Int32(count), color: (0, 0, 0, 0),
            scissor: scissor)
    }

    /// Outlines filled into a texture.
    init(filling target: ColosseumTexture, first: Int, count: Int) {
        self.init(
            target: target.rawValue, kind: 1, clears: 1, first: Int32(first), count: Int32(count), color: (0, 0, 0, 0),
            scissor: (0, 0, 0, 0))
    }
}
