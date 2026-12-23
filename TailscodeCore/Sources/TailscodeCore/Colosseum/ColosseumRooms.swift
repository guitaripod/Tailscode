import Foundation

/// Which of the Colosseum's rooms is looked into.
public enum ColosseumRoom: String, Sendable, CaseIterable, Codable {
    /// An island for each agent.
    case board
    /// All of them at once against a boss.
    case raid

    /// The one that is next to this one.
    public var other: ColosseumRoom { self == .board ? .raid : .board }

    /// What it is called.
    public var title: String { self == .board ? Localized.text("Colosseum") : Localized.text("Raid") }

    /// What only this room is drawn from, which a renderer may let go of once nobody is in it.
    var own: [ColosseumTexture] {
        switch self {
        case .board: return [.dawn, .ground, .relief, .bank, .marks]
        case .raid: return [.boss, .ember, .haze, .shadow, .dusk, .pit, .coat, .carving, .stuff, .nextCoat, .nextCarving, .nextStuff, .troops, .fight]
        }
    }
}

/// Going from one room to the other: the one that is left goes dark, and the other comes up out of it.
struct ColosseumDoor: Sendable {
    private(set) var shown = ColosseumRoom.board
    /// How dark it is in between, `0...1`.
    private(set) var dark = 0.0
    private var at: Double?
    private var opened = -99.0
    /// How long going dark takes, and coming out of it, and how long it stays dark for what is painted first.
    private static let shuts = 0.20
    private static let opens = 0.34
    private static let rests = 0.16

    /// Goes on to `time`, toward `room`; true at the moment the rooms change places. A room nobody has seen yet
    /// is simply the one that is there.
    mutating func go(to room: ColosseumRoom, isReady: Bool, isSeen: Bool, at time: Double) -> Bool {
        let passed = ColosseumMath.clamp(time - (at ?? time), 0, 0.1)
        at = time
        guard room != shown else {
            if time - opened > Self.rests { dark = max(0, dark - passed / Self.opens) }
            return false
        }
        guard isSeen else {
            shown = room
            return true
        }
        dark = min(1, dark + passed / Self.shuts)
        guard dark >= 1, isReady else { return false }
        shown = room
        opened = time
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

    mutating func drop(_ textures: [ColosseumTexture]) { drops += textures }
}
