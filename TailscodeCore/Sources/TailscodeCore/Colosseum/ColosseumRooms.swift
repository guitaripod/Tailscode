import Foundation

/// Which of the Colosseum's rooms is looked into.
public enum ColosseumRoom: String, Sendable, CaseIterable, Codable {
    /// All of them loose on a steppe with a tiger cub after them.
    case hunt
    /// An island for each agent.
    case board
    /// All of them at once against a boss.
    case raid

    /// The one that is after this one, and the one before it: they go round.
    public var next: ColosseumRoom { self == .hunt ? .raid : self == .raid ? .board : .hunt }
    public var previous: ColosseumRoom { next.next }

    /// What it is called.
    public var title: String {
        switch self {
        case .hunt: return Localized.text("Hunt")
        case .board: return Localized.text("Colosseum")
        case .raid: return Localized.text("Raid")
        }
    }

    /// What only this room is drawn from, which a renderer may let go of once nobody is in it.
    var own: [ColosseumTexture] {
        switch self {
        case .hunt: return [.steppe, .tiger, .pelt]
        case .board: return [.dawn, .ground, .relief, .bank, .marks]
        case .raid: return [.boss, .ember, .haze, .shadow, .dusk, .pit, .coat, .carving, .stuff, .troops, .fight]
        }
    }
}

/// Going from one room to the other: the one that is left goes on under a lower light until all the other needs is
/// there, goes dark, and the other comes up out of it as soon as it is painted.
struct ColosseumDoor: Sendable {
    private(set) var shown = ColosseumRoom.board
    /// How dark it is in between, `0...1`.
    private(set) var dark = 0.0
    private var at: Double?
    /// How long going dark takes, and coming out of it.
    private static let shuts = 0.20
    private static let opens = 0.34
    /// How dark the room that is left becomes while the other is not ready, so that whoever asked sees they were heard.
    static let waits = 0.42

    /// Goes on to `time`, toward `room`; true at the moment the rooms change places. A room nobody has seen yet
    /// is simply the one that is there. It `dims` while it waits, and is dark for as long as the room it opens on is
    /// not painted.
    mutating func go(to room: ColosseumRoom, isReady: Bool, isPainted: Bool, dims: Bool, isSeen: Bool, at time: Double) -> Bool {
        let passed = ColosseumMath.clamp(time - (at ?? time), 0, 0.1)
        at = time
        guard room != shown else {
            if isPainted { dark = max(0, dark - passed / Self.opens) }
            return false
        }
        guard isSeen else {
            shown = room
            return true
        }
        let goal = isReady ? 1 : (dims ? Self.waits : 0)
        dark = dark < goal ? min(goal, dark + passed / Self.shuts) : max(goal, dark - passed / Self.opens)
        guard dark >= 1, isReady else { return false }
        shown = room
        return true
    }

    var moves: Bool { dark > 0 }
}

extension ColosseumFrame {
    /// Lays the dark over everything the last pass draws.
    mutating func darken(_ share: Double) {
        guard share > 0.002, !passes.isEmpty else { return }
        let wide = Float(width), tall = Float(height)
        let quad = ColosseumQuad(
            rect: SIMD4(wide / 2, tall / 2, wide, tall), m: SIMD4(), color: SIMD4(0, 0, 0, Float(ColosseumMath.smooth(share))), a: SIMD4(), b: SIMD4())
        let first = batches.count
        ColosseumCanvas.batch([quad], program: .veil, blend: .over, textures: (.frame, .frame, .grit), into: &self)
        passes[passes.count - 1].count += Int32(batches.count - first)
    }

    /// Leaves the view clear: what a frame shows while the world is only being made ready.
    mutating func rest() { passes.append(ColosseumPass(.frame, clears: true, first: batches.count, count: 0)) }

    /// Cuts the corners of the whole frame to `round` pixels, leaving nothing at all beyond them, and has the last `melt`
    /// pixels of its foot fade to nothing.
    mutating func cut(_ round: Double, melt: Double = 0) {
        guard round > 0.5 || melt > 0.5, isWhole, !passes.isEmpty else { return }
        let wide = Double(width), tall = Double(height), side = min(round, min(wide, tall) / 2)
        var quads = round <= 0.5 ? [] : [(0.0, 0.0), (1, 0), (0, 1), (1, 1)].map { x, y in
            ColosseumQuad(
                rect: SIMD4(Float(side / 2 + x * (wide - side)), Float(side / 2 + y * (tall - side)), Float(side), Float(side)),
                m: SIMD4(0, 4, 0, 0), color: SIMD4(0, 0, 0, 1), a: SIMD4(Float(1 - 2 * x), Float(1 - 2 * y), 0, 0), b: SIMD4())
        }
        if melt > 0.5 {
            let deep = min(melt, tall)
            quads.append(
                ColosseumQuad(
                    rect: SIMD4(Float(wide / 2), Float(tall - deep / 2), Float(wide), Float(deep)), m: SIMD4(0, 3, 0, 0), color: SIMD4(0, 0, 0, 1), a: SIMD4(), b: SIMD4()))
        }
        let first = batches.count
        ColosseumCanvas.batch(quads, program: .veil, blend: .cut, textures: (.frame, .frame, .grit), into: &self)
        passes[passes.count - 1].count += Int32(batches.count - first)
    }

    mutating func drop(_ textures: [ColosseumTexture]) { drops += textures }

    /// Takes in what `other` has to have made and painted, before anything of its own is drawn.
    mutating func begin(with other: ColosseumFrame) {
        let quad = Int32(quads.count), batch = Int32(batches.count)
        targets += other.targets
        molds += other.molds
        pictures += other.pictures
        quads += other.quads
        batches += other.batches.map { one in
            var one = one
            one.first += quad
            return one
        }
        passes.insert(
            contentsOf: other.passes.map { one in
                var one = one
                one.first += batch
                return one
            }, at: 0)
    }
}
