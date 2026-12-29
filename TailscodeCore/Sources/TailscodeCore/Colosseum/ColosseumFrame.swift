import Foundation

/// One instance of a program: where it goes and how it is turned, its colour, and eight numbers
/// that mean what the program says they do. Twenty floats, laid out as every renderer reads them.
public struct ColosseumQuad: Sendable, Equatable {
    public var rect: SIMD4<Float>
    public var m: SIMD4<Float>
    public var color: SIMD4<Float>
    public var a: SIMD4<Float>
    public var b: SIMD4<Float>

    public init(rect: SIMD4<Float>, m: SIMD4<Float>, color: SIMD4<Float>, a: SIMD4<Float>, b: SIMD4<Float>) {
        self.rect = rect
        self.m = m
        self.color = color
        self.a = a
        self.b = b
    }
}

/// One instanced draw, laid out as `TailscodeColosseumBatch`.
public struct ColosseumBatch: Sendable, Equatable {
    /// How a batch meets what is under it.
    public enum Blend: Int32, Sendable {
        case replace = 0, over, add
        /// Added to what is dark and less and less to what is bright, so light heaped on light keeps
        /// its colour.
        case glow
        /// Takes away what is under it, all of its colour and all that hides what lies behind.
        case cut
    }

    public var program: Int32
    public var blend: Int32
    /// The buffer its quads lie in; `0` is the frame's own.
    public var buffer: Int32
    public var first: Int32
    public var count: Int32
    public var vertices: Int32
    public var texture0: Int32
    public var texture1: Int32
    public var texture2: Int32
}

/// One pass, laid out as `TailscodeColosseumPass`: batches drawn into a texture (`0` is the frame
/// itself), or, by `kind`, outlines filled at four samples a pixel (1), figures with the near ones hiding
/// the far ones (2), figures laid flat (3), or a texture's smaller copies made anew (4).
public struct ColosseumPass: Sendable, Equatable {
    public var target: Int32
    public var kind: Int32
    public var clears: Int32
    public var first: Int32
    public var count: Int32
    public var color: (Float, Float, Float, Float)
    /// The pixels it may touch: x, y, width, height; all of them when the width is nothing.
    public var scissor: (Int32, Int32, Int32, Int32)

    public static func == (lhs: ColosseumPass, rhs: ColosseumPass) -> Bool {
        lhs.target == rhs.target && lhs.kind == rhs.kind && lhs.clears == rhs.clears && lhs.first == rhs.first
            && lhs.count == rhs.count && lhs.color == rhs.color && lhs.scissor == rhs.scissor
    }
}

/// One step of filling an outline, laid out as `TailscodeColosseumFill`.
public struct ColosseumFill: Sendable, Equatable {
    public enum Step: Int32, Sendable {
        /// Triangles counted by the way they turn, or only as odd and even.
        case wind = 0, flip
        /// What was counted added to the shape, or cut out of it.
        case add, cut
        /// The shape painted, as marked or as counted.
        case paintMarked, paintCounted
        /// Triangles that never lie on one another painted as they are.
        case paint
    }

    public var step: Int32
    public var start: Int32
    public var count: Int32
    public var color: (Float, Float, Float, Float)

    public static func == (lhs: ColosseumFill, rhs: ColosseumFill) -> Bool {
        lhs.step == rhs.step && lhs.start == rhs.start && lhs.count == rhs.count && lhs.color == rhs.color
    }
}

/// The textures the Colosseum is drawn from and through.
public enum ColosseumTexture: Int32, CaseIterable, Sendable {
    case frame = 0
    /// The bowl and its sky, and the one an hour later that it gives way to.
    case sky, dawn
    /// The islands as painted, and which way their stone faces.
    case ground, relief
    case light
    case faces
    case marks
    case words
    /// The whole world, for the globe to show it in.
    case world
    /// The bank of earth at the front, as painted.
    case bank
    /// A number for each place of a lattice, which everything torn or cloudy is torn by.
    case grit
    /// The agents' fires, as painted.
    case fires
    /// The one that is fought, as seen now, and only what glows of it, small and then smoothed.
    case boss, ember, haze
    /// The shadow it throws on the ground, and the same smoothed.
    case shadow, dusk
    /// The floor of the pit, as painted.
    case pit
    /// A figure's colours, the way its skin faces, and what it is made of.
    case coat, carving, stuff
    /// The soldiers.
    case troops
    /// A raid but for what is read of it, where it is drawn smaller than the screen.
    case fight
    /// What the small window the world came out of showed last.
    case glance
    /// Everybody who is sculpted as they stand now, in the cells of the faces' sheet: their colours in the left two
    /// thirds, and in the right one, half as large, the way their skin faces.
    case casting
    /// The pages the characters are cut from, one for each of them, and the way every bit of those faces.
    case page0, page1, page2, page3, page4, page5, page6, page7, page8, page9, page10, page11, page12, page13, page14, page15
    case facing0, facing1, facing2, facing3, facing4, facing5, facing6, facing7, facing8, facing9, facing10, facing11, facing12, facing13, facing14, facing15

    /// The steppe the hunt is on, as painted, and every picture of the tiger that was seen of late: how bright it is and how
    /// much it covers, and on a sheet half as wide the way its fur faces with its colour, each at the same place, and under
    /// all of those, a quarter as large, where it goes next.
    case steppe, tiger, pelt

    /// How many characters can have a page at once.
    static let pages = 16

    static func page(_ slot: Int) -> ColosseumTexture { ColosseumTexture(rawValue: page0.rawValue + Int32(slot)) ?? .page0 }
    static func facing(_ slot: Int) -> ColosseumTexture { ColosseumTexture(rawValue: facing0.rawValue + Int32(slot)) ?? .facing0 }

    /// Whether it is painted once, looked at for long and never read a word from, so that a renderer may keep it
    /// in half the memory at a loss too small to be seen.
    public var isPainted: Bool {
        switch self {
        case .sky, .dawn, .ground, .bank, .pit, .coat, .carving, .stuff, .troops, .steppe: return true
        default: return (ColosseumTexture.page0.rawValue...ColosseumTexture.facing15.rawValue).contains(rawValue)
        }
    }
}

/// The quads that outlive a frame.
public enum ColosseumBuffer: Int32, CaseIterable, Sendable {
    case frame = 0
    case grass, stems, leaves, fringe, fore
}

/// Everything one frame draws, and everything that has to be ready before it: which textures exist
/// and at what size, the buffers that changed, and the words that are new. A renderer does what it
/// says in the order it says it and knows nothing else.
public struct ColosseumFrame: Sendable {
    public struct Target: Sendable, Equatable {
        public var texture: ColosseumTexture
        public var width: Int
        public var height: Int
        /// Half floats rather than eight bits, for light.
        public var isDeep: Bool
        /// Whether it has smaller copies of itself, for what is seen from afar and at a slant.
        public var shrinks = false
    }

    public struct Upload: Sendable {
        public var buffer: ColosseumBuffer
        public var quads: [ColosseumQuad]
    }

    public internal(set) var targets: [Target] = []
    public internal(set) var uploads: [Upload] = []
    /// New pixels for the sheet of words.
    public internal(set) var patches: [ColosseumPatch] = []
    public internal(set) var uniforms = ColosseumUniforms()
    public internal(set) var quads: [ColosseumQuad] = []
    public internal(set) var passes: [ColosseumPass] = []
    public internal(set) var batches: [ColosseumBatch] = []
    public internal(set) var points: [SIMD2<Float>] = []
    public internal(set) var fills: [ColosseumFill] = []
    /// Textures nothing will be read from again.
    public internal(set) var drops: [ColosseumTexture] = []
    public internal(set) var pictures: [ColosseumPicture] = []
    public internal(set) var molds: [ColosseumMold] = []
    /// Where every bone of every figure is, three rows each.
    public internal(set) var bones: [SIMD4<Float>] = []
    public internal(set) var draws: [ColosseumDraw] = []
    public internal(set) var width = 1
    public internal(set) var height = 1
    /// Whether the world is all there is of it, with nothing behind it showing through.
    public internal(set) var isWhole = true

    /// Every program in each way a frame can ask for it, for a renderer that builds them beforehand.
    public static let recipes: [(program: ColosseumProgram, blend: ColosseumBatch.Blend, isDeep: Bool)] = {
        var out: [(program: ColosseumProgram, blend: ColosseumBatch.Blend, isDeep: Bool)] = [
            (.lamp, .add, true), (.sky, .replace, false), (.isle, .over, false), (.relief, .replace, false), (.veil, .replace, false),
            (.word, .replace, false), (.globe, .over, false), (.pane, .over, false), (.earth, .replace, false), (.grit, .replace, false),
            (.aura, .replace, false), (.vista, .replace, false), (.floor, .replace, false), (.pit, .over, false), (.lie, .over, false), (.stand, .over, false),
            (.troop, .over, false), (.mote, .glow, false), (.mote, .over, false), (.gauge, .over, false), (.blur, .replace, true), (.blur, .replace, false),
            (.lift, .replace, false), (.veil, .cut, false), (.cast, .over, false), (.carve, .over, false), (.cast, .cut, false), (.carve, .cut, false),
            (.steppe, .replace, false), (.heaven, .replace, false), (.tuft, .over, false), (.tiger, .over, false),
        ]
        for shelf in ColosseumShelf.allCases where !out.contains(where: { $0.program == shelf.program && $0.blend == shelf.blend }) {
            out.append((shelf.program, shelf.blend, false))
        }
        return out
    }()

    /// The same for figures.
    public static let figures: [(program: ColosseumProgram, isDeep: Bool, isFlat: Bool)] = [
        (.boss, false, false), (.ember, true, false), (.shadow, false, true),
    ]

    /// The same frame with everything one program draws left out, for weighing what it costs.
    public func leaving(out program: ColosseumProgram) -> ColosseumFrame {
        var frame = self
        for index in frame.batches.indices where frame.batches[index].program == program.rawValue { frame.batches[index].count = 0 }
        for index in frame.draws.indices where frame.draws[index].program == program.rawValue { frame.draws[index].count = 0 }
        return frame
    }

    mutating func clear() {
        targets.removeAll(keepingCapacity: true)
        uploads.removeAll(keepingCapacity: true)
        patches.removeAll(keepingCapacity: true)
        quads.removeAll(keepingCapacity: true)
        passes.removeAll(keepingCapacity: true)
        batches.removeAll(keepingCapacity: true)
        points.removeAll(keepingCapacity: true)
        fills.removeAll(keepingCapacity: true)
        drops.removeAll(keepingCapacity: true)
        pictures.removeAll(keepingCapacity: true)
        molds.removeAll(keepingCapacity: true)
        bones.removeAll(keepingCapacity: true)
        draws.removeAll(keepingCapacity: true)
    }
}
