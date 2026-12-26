import Foundation

/// How a character comes alive, read off its own drawing: which limbs it has and what they do,
/// which of its pieces move and how, what part of it bends, and what it does that no other does.
/// Its eyes are always the last runs of its outline. Every character has an entry, so one added to
/// the outlines refuses to build until someone decides what it does.
struct MarkCharacter: Sendable {
    /// One part that moves about a joint of its own.
    struct Limb: Sendable {
        enum Kind: Sendable {
            /// A hand or a flipper: raised to think, waved while it waits, thrown up when it is
            /// done, swung as it marches and hung on a failure.
            case arm
            /// A foot that lifts as it marches: the left one when `order` is 0, or the right.
            case foot
            /// A wing or a fin that folds toward its joint and opens again.
            case wing
            /// A tail, a plume or a ribbon that sways from its joint, `order` behind the rest.
            case sway
            /// A lid or a hat that jumps off its seat and lands.
            case lid
            /// A clapper, a bell or a flag that swings from its joint.
            case swing
            /// A part that hangs in the air off the one it belongs on, `way` from it: hardly at rest, the further the
            /// higher the power, drifting there, down again asleep and knocked askew about its joint on a failure.
            case hover
            /// A wing, an ear or a tail of a folded one that opens about its joint by `lean`, the further the higher the
            /// power, beating a little there and more at work, and shut again asleep and on a failure.
            case unfold
        }

        var kind: Kind
        var runs: [Int]
        var x: Double
        var y: Double
        var order = 0.0
        /// How far it goes, against the usual way of its kind.
        var reach = 1.0
        /// Which way a hovering one goes and how far at the top of the ladder, and how far askew it is knocked. How far
        /// one that unfolds is turned there.
        var way = SIMD2<Double>()
        var lean = 0.0
    }

    /// How its other pieces move, each in its turn; `nil` lists every piece that stands alone.
    enum Pieces: Sendable {
        case none
        /// Hop one after another, a wave running through them.
        case hop([Int]?)
        /// Rise and fall from their feet like a meter's bars.
        case levels([Int])
        /// Swell outward from the middle in rings.
        case ripple([Int]?)
        /// Breathe, each on its own breath.
        case breathe([Int]?)
        /// Spread from the middle and gather back.
        case spread([Int]?)
    }

    /// How the whole drawing bends.
    enum Warp: Sendable {
        case none
        /// Points far from the middle reach out and in, a swell running round `count` times.
        case rays(Int)
        /// Everything beyond `pivot` toward `toward` swings about it, the further the more.
        case tail(pivot: (Double, Double), toward: (Double, Double), span: Double, reach: Double)
        /// A wave runs along it side to side.
        case flow(Double)
        /// Its height swells and shrinks in a wave running across it.
        case wave(Double)
        /// It wobbles like a jelly, `count` lobes round.
        case jelly(Int)
        /// What stands above `above` twitches about two pivots, left and right, like ears.
        case ears(left: (Double, Double), right: (Double, Double), above: Double)
        /// What lies past `from` sways, downward like a beard or upward like hair.
        case sway(from: Double, down: Bool)
    }

    /// What it puffs out while it works, when it is done and now and then at rest: steam, bubbles
    /// or embers, thrown up from a point of its own.
    struct Spout: Sendable {
        var x: Double
        var y: Double
        var ink: FaceInk
    }

    var limbs: [Limb] = []
    /// How far the eyes glance.
    var reach = 0.42
    var pieces: Pieces = .none
    var warp: Warp = .none
    var spout: Spout?
    /// Whether little stars twinkle round it.
    var twinkle = false
    /// What the light in it looks like, for one with no face, which says everything with that light (`SculptGlow`).
    var light: MarkLight?
    /// How much of a crouch and a stretch goes into its hops: metal has none of it.
    var give = 1.0

    static func of(_ mark: BrandMark) -> MarkCharacter { table[mark] ?? MarkCharacter() }

    private static let table: [BrandMark: MarkCharacter] = Dictionary(
        uniqueKeysWithValues: BrandMark.allCases.map { ($0, made($0)) })

    private static func made(_ mark: BrandMark) -> MarkCharacter {
        if let program = worker(mark) { return program }
        if let service = place(mark) { return service }
        if let chess = mark.chess { return chess.army.light.map { starman(chess.piece, light: MarkLight(tint: $0)) } ?? chessman(chess.piece) }
        if let lantern = mark.lantern { return folded(lantern.animal, light: lantern.paper.light) }
        return creature(mark)
    }

    private static func ears(_ gap: Double, _ y: Double) -> Warp {
        .ears(left: (12 - gap, y), right: (12 + gap, y), above: y)
    }

    private static func arms(_ left: Int, _ right: Int, gap: Double, y: Double, reach: Double = 1) -> [Limb] {
        [
            Limb(kind: .arm, runs: [left], x: 12 - gap, y: y, reach: reach),
            Limb(kind: .arm, runs: [right], x: 12 + gap, y: y, reach: reach),
        ]
    }

    private static func feet(_ left: Int, _ right: Int) -> [Limb] {
        [Limb(kind: .foot, runs: [left], x: 12, y: 22), Limb(kind: .foot, runs: [right], x: 12, y: 22, order: 1)]
    }

    /// The makers of models: creatures.
    private static func creature(_ mark: BrandMark) -> MarkCharacter {
        var c = MarkCharacter()
        switch mark {
        case .claude:
            c.limbs = [
                Limb(kind: .wing, runs: [1, 2], x: 9.6, y: 11), Limb(kind: .wing, runs: [3, 4], x: 14.4, y: 11),
            ]
            c.reach = 0.25
        case .anthropic: c.warp = ears(5, 7)
        case .openAI: c.warp = ears(3, 10)
        case .gemini: c.warp = ears(5, 9)
        case .gemma:
            c.warp = .ears(left: (8, 11), right: (16, 11), above: 11)
            c.limbs = [
                Limb(kind: .sway, runs: [4, 6], x: 8, y: 17.5, reach: 0.7),
                Limb(kind: .sway, runs: [3, 5], x: 16, y: 17.5, order: .pi, reach: 0.7),
            ]
        case .grok: c.warp = .sway(from: 6, down: false)
        case .xAI:
            c.limbs = [Limb(kind: .wing, runs: [1], x: 10, y: 11), Limb(kind: .wing, runs: [2], x: 14, y: 11)]
            c.reach = 0.25
        case .deepSeek:
            c.limbs = [Limb(kind: .lid, runs: [1], x: 14.5, y: 18, reach: 0.5)]
            c.warp = .sway(from: 10, down: false)
            c.reach = 0.25
        case .qwen:
            c.warp = .rays(6)
            c.reach = 0.2
        case .kimi: c.warp = .jelly(2)
        case .moonshot: c.warp = .rays(7)
        case .zai: c.warp = .jelly(3)
        case .meta: c.limbs = [Limb(kind: .lid, runs: [2, 3], x: 12, y: 10, reach: 0.4)]
        case .mistral:
            c.limbs = [
                Limb(kind: .sway, runs: [1], x: 8, y: 6, reach: 0.4),
                Limb(kind: .sway, runs: [2], x: 16, y: 6, order: .pi, reach: 0.4),
            ]
        case .cohere:
            c.limbs = [Limb(kind: .lid, runs: [1], x: 12, y: 11, reach: 0.7)]
            c.warp = ears(4.5, 5.5)
        case .microsoft: c.warp = ears(6, 7)
        case .nova:
            c.warp = .tail(pivot: (12, 14), toward: (0, 1), span: 7, reach: 0.22)
            c.limbs = [Limb(kind: .wing, runs: [1], x: 10.4, y: 12), Limb(kind: .wing, runs: [2], x: 13.6, y: 12)]
            c.reach = 0.25
        case .miniMax: c.pieces = .hop([3, 2, 1, 0])
        case .hunyuan: c.warp = .rays(8)
        case .nvidia: c.warp = ears(4, 8)
        case .perplexity: c.warp = ears(6, 7)
        case .liquid:
            c.limbs = (0..<4).map { rank in
                Limb(
                    kind: .sway, runs: [2 + rank], x: [6, 10.2, 13.8, 18][rank], y: 14, order: Double(rank) * 0.5,
                    reach: 0.6)
            }
            c.warp = .jelly(2)
        case .xiaomi: c.warp = ears(5, 8)
        case .aionLabs: c.warp = .tail(pivot: (12, 21), toward: (0, -1), span: 18, reach: 0.12)
        case .sakana: c.limbs = [Limb(kind: .swing, runs: [1, 2], x: 12.6, y: 7, reach: 0.5)]
        case .stepFun: c.limbs = [Limb(kind: .sway, runs: [1, 3], x: 16.5, y: 21.5, reach: 0.35)]
        case .upstage: c.warp = ears(3.6, 9)
        case .baidu: c.warp = .tail(pivot: (12, 16.5), toward: (0, 1), span: 5, reach: 0.4)
        case .byteDance: c.limbs = [Limb(kind: .lid, runs: [0, 1], x: 12, y: 14, reach: 1.1)]
        case .morph: c.warp = .sway(from: 16, down: true)
        case .relace: c.warp = .rays(8)
        case .ibm:
            c.limbs = [
                Limb(kind: .sway, runs: [3], x: 6, y: 11, reach: 0.35),
                Limb(kind: .sway, runs: [4], x: 18, y: 11, order: .pi, reach: 0.35),
            ]
        case .nous:
            c.warp = ears(3, 10)
            c.limbs = [Limb(kind: .swing, runs: [3], x: 12, y: 18.8, reach: 0.9)]
        case .inception:
            c.warp = .rays(8)
            c.limbs = [Limb(kind: .wing, runs: [4], x: 3.4, y: 12), Limb(kind: .wing, runs: [5], x: 20.6, y: 12)]
        case .ai21: c.warp = ears(2.5, 6.5)
        case .reka: c.limbs = [Limb(kind: .swing, runs: [1], x: 6.4, y: 3.6, reach: 0.8)]
        case .perceptron: c.warp = ears(3.5, 7)
        case .reflection: c.limbs = arms(3, 4, gap: 6.4, y: 14, reach: 0.75)
        case .ling: c.limbs = [Limb(kind: .lid, runs: [0], x: 12, y: 6.6, reach: 0.5)]
        case .appleIntelligence:
            c.limbs = [Limb(kind: .lid, runs: [0, 1, 2, 3], x: 12, y: 15, reach: 0.8)]
            c.warp = ears(4.4, 6.4)
        default: break
        }
        return c
    }

    /// The programs that run them: workers.
    private static func worker(_ mark: BrandMark) -> MarkCharacter? {
        var c = MarkCharacter()
        switch mark {
        case .claudeCode:
            c.limbs = arms(7, 8, gap: 7.6, y: 14.2) + feet(9, 10)
                + [Limb(kind: .lid, runs: [1, 4, 5], x: 12, y: 8.8, reach: 0.4)]
        case .codex:
            c.limbs = [Limb(kind: .sway, runs: [1], x: 11.2, y: 3.6, reach: 0.7)]
            c.reach = 0.3
        case .openCode:
            c.spout = Spout(x: 12, y: 0.4, ink: .info)
            c.reach = 0.9
        case .ohMyPi: c.warp = .sway(from: 17.5, down: true)
        case .hermes:
            c.limbs = [Limb(kind: .lid, runs: [0, 1], x: 12, y: 13.1, reach: 0.7)]
            c.warp = .sway(from: 19.5, down: true)
            c.twinkle = true
        case .goose: c.limbs = [Limb(kind: .lid, runs: [0, 1, 2], x: 12, y: 10.8, reach: 0.7)]
        case .copilot:
            c.limbs = [
                Limb(kind: .sway, runs: [3], x: 18.6, y: 5.6), Limb(kind: .sway, runs: [4], x: 19.4, y: 7.8, order: 1),
            ]
            c.reach = 0.7
        case .antigravity: c.limbs = [Limb(kind: .lid, runs: [0, 2], x: 12, y: 12.8, reach: 0.7)]
        case .cursor: c.pieces = .levels([3, 1, 2])
        case .kiro:
            c.limbs = [
                Limb(kind: .swing, runs: [3], x: 2.6, y: 11.6), Limb(kind: .swing, runs: [4], x: 21.4, y: 11.6),
                Limb(kind: .swing, runs: [5], x: 12, y: 4.2, reach: 0.7),
            ]
        default: return nil
        }
        return c
    }

    /// The services a request goes through: places and things that stand by the road.
    private static func place(_ mark: BrandMark) -> MarkCharacter? {
        var c = MarkCharacter()
        switch mark {
        case .openRouter:
            c.limbs = [Limb(kind: .wing, runs: [7], x: 7.4, y: 6.3), Limb(kind: .wing, runs: [8], x: 16.6, y: 6.3)]
        case .ollama:
            c.limbs = [Limb(kind: .lid, runs: [1, 2], x: 12, y: 10, reach: 0.6)]
            c.spout = Spout(x: 2, y: 6.6, ink: .textDim)
        case .groq:
            c.pieces = .breathe([1, 2, 3])
            c.spout = Spout(x: 12, y: 9.6, ink: .warn)
        case .cerebras: c.pieces = .hop([2, 0, 3])
        case .together: c.warp = .jelly(2)
        case .deepInfra:
            c.limbs = [Limb(kind: .wing, runs: [2], x: 20.6, y: 14.5)]
            c.spout = Spout(x: 14.6, y: 1.6, ink: .info)
        case .huggingFace: c.limbs = [Limb(kind: .swing, runs: [2], x: 21.9, y: 12.4, reach: 0.45)]
        case .github: c.limbs = [Limb(kind: .lid, runs: [0, 1, 2], x: 12, y: 10, reach: 1.1)]
        case .cloudflare: c.warp = .flow(0.25)
        case .vercel:
            c.limbs = feet(4, 5) + [Limb(kind: .lid, runs: [6], x: 12, y: 4, reach: 0.4)]
            c.pieces = .spread([2, 3])
        case .bedrock: c.limbs = [Limb(kind: .lid, runs: [8], x: 12, y: 15.4, reach: 0.9)]
        case .vertexAI: c.limbs = [Limb(kind: .sway, runs: [3, 4], x: 12, y: 17, reach: 0.4)]
        case .novita: c.pieces = .breathe([3, 4])
        case .nebius: c.pieces = .hop([1, 0, 2])
        case .fireworks:
            c.limbs = [Limb(kind: .swing, runs: [2], x: 12, y: 16)]
            c.pieces = .spread([3, 4])
        default: return nil
        }
        return c
    }

    /// The pieces forged of star metal: what stands on the foot floats off it, and the parts of that off one another.
    private static func starman(_ piece: ChessPiece, light: MarkLight) -> MarkCharacter {
        func floating(_ runs: [Int], _ y: Double, up: Double, order: Double = 0) -> Limb {
            Limb(kind: .hover, runs: runs, x: 12, y: y, order: order, way: SIMD2(0, -up), lean: 0.17)
        }
        var c = MarkCharacter()
        c.reach = 0.3
        c.give = 0.25
        c.light = light
        switch piece {
        case .king, .queen:
            c.limbs = [floating([1], 11.4, up: 1.1), floating([0], 11.4, up: 2.0, order: 0.7)]
            c.twinkle = true
        case .rook: c.limbs = [floating([1], 16.9, up: 0.7), floating([0], 16.9, up: 1.7, order: 0.7)]
        case .bishop: c.limbs = [floating([1], 12.2, up: 1.1), floating([0], 12.2, up: 2.0, order: 0.7)]
        case .knight:
            c.limbs = [floating([0, 1, 2, 3, 4, 5], 16.6, up: 0.9)]
            c.limbs += (0..<5).map { blade in
                let turn = Double.pi * (0.32 - 0.155 * Double(blade))
                return Limb(kind: .hover, runs: [blade + 1], x: 12, y: 10, order: 0.6 + Double(blade) * 0.8, way: SIMD2(cos(turn), -sin(turn)) * 1.1)
            }
        case .pawn: c.limbs = [floating([0], 13.6, up: 1.4)]
        }
        return c
    }

    /// The origami lanterns, the lamp hanging in the chest of each (`LAMPS` in `lantern_plan.py`). All of one rises on
    /// its own warmth, and what it can open it opens: wings, ears, a tail.
    private static func folded(_ animal: LanternAnimal, light: FaceRGB) -> MarkCharacter {
        func rising(_ runs: ClosedRange<Int>, _ up: Double) -> Limb {
            Limb(kind: .hover, runs: Array(runs), x: 12, y: 20, way: SIMD2(0, -up), lean: 0.12)
        }
        func opening(_ run: Int, _ x: Double, _ y: Double, by lean: Double, order: Double = 0) -> Limb {
            Limb(kind: .unfold, runs: [run], x: x, y: y, order: order, lean: lean)
        }
        func lit(_ x: Float, _ y: Float) -> MarkLight { MarkLight(tint: light, heart: SIMD2(x, y)) }
        var c = MarkCharacter()
        c.reach = 0.3
        c.give = 0.5
        switch animal {
        case .dragon:
            c.light = lit(8.1, 13.6)
            c.limbs = [opening(0, 11.3, 12.5, by: -0.13), opening(2, 9.8, 12, by: -0.24, order: 0.5), rising(0...2, 1.2)]
        case .crane:
            c.light = lit(12.6, 19.1)
            c.limbs = [opening(0, 13.1, 18.3, by: 0.07), opening(2, 12.4, 17.7, by: -0.15, order: 0.3), rising(0...2, 1.6)]
        case .hare:
            c.light = lit(12.1, 16.6)
            c.limbs = [opening(0, 9.1, 9.6, by: 0.20), opening(2, 8.1, 9.3, by: -0.16, order: 1.2), rising(0...2, 1.2)]
        case .owl:
            c.light = lit(12, 14.2)
            c.limbs = [
                opening(0, 7.7, 10.1, by: 0.42), opening(1, 17.1, 9.8, by: -0.42, order: 0.2),
                Limb(kind: .sway, runs: [2], x: 12.2, y: 10.2, reach: 0.22), rising(0...3, 1.3),
            ]
        case .wolf:
            c.light = lit(8.5, 12.9)
            c.limbs = [opening(1, 16.2, 20, by: 0.26), Limb(kind: .sway, runs: [1], x: 16.2, y: 20, reach: 0.4), rising(0...1, 1.2)]
        case .koi:
            c.light = lit(8.2, 12.2)
            c.limbs = [
                Limb(kind: .sway, runs: [2], x: 16.5, y: 11.2, reach: 0.9), opening(0, 8.7, 14.5, by: -0.30), opening(3, 6.7, 13.8, by: 0.26, order: 0.8),
                rising(0...3, 2.0),
            ]
        }
        return c
    }

    /// The pieces of the chess set, who stand on a foot that never moves.
    private static func chessman(_ piece: ChessPiece) -> MarkCharacter {
        var c = MarkCharacter()
        c.reach = 0.34
        switch piece {
        case .king:
            c.limbs = [
                Limb(kind: .lid, runs: [0, 1], x: 12, y: 10.2, reach: 0.5),
                Limb(kind: .sway, runs: [3], x: 12, y: 16, reach: 0.3),
                Limb(kind: .sway, runs: [4], x: 12, y: 16.4, order: 0.8, reach: 0.25),
            ]
        case .queen:
            c.limbs = [Limb(kind: .lid, runs: [0], x: 12, y: 10.7, reach: 0.5)]
            c.twinkle = true
        case .rook: c.limbs = [Limb(kind: .lid, runs: [0], x: 12, y: 8, reach: 0.6)]
        case .bishop: c.limbs = [Limb(kind: .lid, runs: [0], x: 12, y: 3.8, reach: 0.9)]
        case .knight:
            c.limbs = [
                Limb(kind: .swing, runs: [0], x: 14, y: 19, reach: 0.25),
                Limb(kind: .sway, runs: [2], x: 17, y: 17, order: 0.6, reach: 0.3),
            ]
        case .pawn: c.limbs = [Limb(kind: .lid, runs: [0], x: 12, y: 16.4, reach: 0.6)]
        }
        return c
    }
}
