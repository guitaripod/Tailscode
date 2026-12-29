import Foundation

/// The programs that draw the Colosseum, written once in the overlap of GLSL and the Metal shading
/// language and dressed for whichever a machine speaks. A program is a vertex and a fragment function
/// named after it; every one reads the same quad and the same uniforms, so a renderer holds no
/// knowledge of what any of them shows.
public enum ColosseumProgram: Int32, CaseIterable, Sendable {
    case sky, isle, relief, lamp, far, near, blade, leaf, block, cloth, flame, face, aura, gear, fx, puff
    case crystal, shade, plate, word, glyph, engine, veil, globe, bank, earth, glass, grit
    /// What a raid is drawn with: its arena, what lies on the ground of it and drifts through the air, the
    /// one that is fought and everything that is only its own.
    case vista, floor, pit, lie, mote, troop, stand, blur, gauge
    /// A fight that was drawn smaller, put on the whole screen.
    case lift
    /// The figure itself, only what glows of it, and the shadow it throws.
    case boss, ember, shadow
    /// The world in a pane that grows out of a window onto it.
    case pane
    /// The sculpted characters cut from their pages and posed: their colours, and the way their skin faces.
    case cast, carve
    /// What the hunt is drawn with: the steppe, the grass somebody stands in, and the tiger.
    case steppe, tuft, tiger, heaven

    public var vertex: String {
        switch self {
        case .blade: return "vs_blade"
        case .leaf: return "vs_leaf"
        case .cloth: return "vs_cloth"
        case .lie: return "vs_lie"
        case .mote: return "vs_mote"
        case .boss, .ember: return "vs_body"
        case .shadow: return "vs_shadow"
        case .cast: return "vs_cast"
        case .carve: return "vs_carve"
        default: return "vs_quad"
        }
    }

    /// Whether it draws figures, by bones, rather than quads.
    public var isFigure: Bool { self == .boss || self == .ember || self == .shadow }

    /// Whether only a raid is drawn with it.
    public var isRaid: Bool { (ColosseumProgram.vista.rawValue...ColosseumProgram.shadow.rawValue).contains(rawValue) }

    /// Whether only the hunt is drawn with it.
    public var isHunt: Bool { rawValue >= ColosseumProgram.steppe.rawValue }

    public var fragment: String { "fs_" + name }

    public var name: String {
        switch self {
        case .sky: return "sky"
        case .isle: return "isle"
        case .relief: return "relief"
        case .lamp: return "lamp"
        case .far: return "far"
        case .near: return "near"
        case .blade: return "blade"
        case .leaf: return "leaf"
        case .block: return "block"
        case .cloth: return "cloth"
        case .flame: return "flame"
        case .face: return "face"
        case .aura: return "aura"
        case .gear: return "gear"
        case .fx: return "fx"
        case .puff: return "puff"
        case .crystal: return "crystal"
        case .shade: return "shade"
        case .plate: return "plate"
        case .word: return "word"
        case .glyph: return "glyph"
        case .engine: return "engine"
        case .veil: return "veil"
        case .globe: return "globe"
        case .bank: return "bank"
        case .earth: return "earth"
        case .glass: return "glass"
        case .grit: return "grit"
        case .vista: return "vista"
        case .floor: return "floor"
        case .pit: return "pit"
        case .lie: return "lie"
        case .mote: return "mote"
        case .troop: return "troop"
        case .stand: return "stand"
        case .blur: return "blur"
        case .gauge: return "gauge"
        case .lift: return "lift"
        case .boss: return "boss"
        case .ember: return "ember"
        case .shadow: return "shadow"
        case .pane: return "pane"
        case .cast: return "cast"
        case .carve: return "carve"
        case .steppe: return "steppe"
        case .tuft: return "tuft"
        case .tiger: return "tiger"
        case .heaven: return "heaven"
        }
    }

    /// How many corners one instance takes, as a triangle strip.
    public var corners: Int32 {
        switch self {
        case .blade: return 9
        case .cloth: return 26
        case .mote: return 6 * 96
        default: return 4
        }
    }
}

public enum ColosseumShaders {
    /// The texts the programs are built from, by name and in order, so a tool can swap one for a
    /// file being worked on without building anything again.
    public static let parts: [(name: String, text: String)] = [
        ("common", common), ("corners", corners), ("sky", sky), ("isle", isle), ("living", living),
        ("folk", folk), ("magic", magic), ("print", print), ("ground", ground), ("arena", arena), ("bodies", bodies), ("skins", skins),
        ("hunt", hunt),
    ]

    /// The parts a program's own functions are found in, so none is built with what only others use.
    private static func needs(_ program: ColosseumProgram) -> (vertex: [String], fragment: [String]) {
        if program.isFigure { return (["bodies"], ["skins"]) }
        if program.isHunt { return (["corners"], ["hunt"]) }
        if program.isRaid { return (["corners", "ground"], ["arena"]) }
        return (["corners"], ["sky", "isle", "living", "folk", "magic", "print"])
    }

    /// One program's whole vertex and fragment sources for OpenGL 3.3.
    public static func glsl(_ program: ColosseumProgram, parts: [(name: String, text: String)] = parts) -> (
        vertex: String, fragment: String
    ) {
        func text(_ names: [String]) -> String { parts.filter { names.contains($0.name) }.map(\.text).joined() }
        let shared = glslShared + text(["common"]), needs = needs(program)
        return (
            shared + (program.isFigure ? glslFigure : glslVertex) + text(needs.vertex) + "void main() { \(program.vertex)(); }\n",
            shared + (program.isFigure ? glslSkin : glslFragment) + text(needs.fragment) + "void main() { ink = \(program.fragment)(); }\n"
        )
    }

    /// Every program in one Metal library, each function under its own name.
    public static func metal(parts: [(name: String, text: String)] = parts) -> String {
        metalShared + parts.map(\.text).joined()
    }

    private static let fields = """
          float4 screen; float4 camera; float4 wind; float4 mood;
          float4 sky0; float4 sky1; float4 sky2; float4 stone; float4 torch; float4 key; float4 ambient;
          float4 grass0; float4 grass1; float4 soil; float4 glass; float4 accent; float4 violet; float4 sand;
          float4 shock[4]; float4 iris; float4 bowl; float4 isle[8]; float4 lift[8];
          float4 eye; float4 view[4]; float4 ray[3]; float4 sun; float4 spot[4]; float4 tint[4]; float4 dusk; float4 pit[4];

        """

    private static let glslShared = """
        #version 330 core
        #define float2 vec2
        #define float3 vec3
        #define float4 vec4
        #define saturate(x) clamp(x, 0.0, 1.0)
        #define atan2(y, x) atan(y, x)
        #define SAMPLE(t, at) texture(t, at)
        #define FINE(t, at) texture(t, at)
        #define CRISP(t, at) texture(t, at, -0.5)
        #define SHEET sampler2D
        #define WITH
        #define KIT
        struct Quad { float4 rect; float4 m; float4 color; float4 a; float4 b; };
        layout(std140) uniform Uniforms {

        """ + fields + "} u;\n"

    private static let glslVertex = """
        layout(location = 0) in vec4 a0;
        layout(location = 1) in vec4 a1;
        layout(location = 2) in vec4 a2;
        layout(location = 3) in vec4 a3;
        layout(location = 4) in vec4 a4;
        out Varyings { vec2 uv; vec2 px; flat vec4 color; flat vec4 a; flat vec4 b; flat vec4 m; flat vec2 size; } v;
        #define VERT(name) void name() { Quad q = Quad(a0, a1, a2, a3, a4); int vid = gl_VertexID;
        #define DONE }
        #define PLACE(p, target) gl_Position = vec4((p) / (target) * 2.0 - 1.0, 0.0, 1.0)
        #define STAND(q) gl_Position = vec4((q).x, -(q).y, (q).z * 2.0 - (q).w, (q).w)

        """

    private static let glslFragment = """
        in Varyings { vec2 uv; vec2 px; flat vec4 color; flat vec4 a; flat vec4 b; flat vec4 m; flat vec2 size; } v;
        uniform sampler2D tex0;
        uniform sampler2D tex1;
        uniform sampler2D tex2;
        out vec4 ink;
        #define FRAG(name) vec4 name() {
        #define END }

        """

    private static let glslFigure = """
        layout(location = 0) in vec3 c0;
        layout(location = 1) in vec3 c1;
        layout(location = 2) in vec2 c2;
        layout(location = 3) in uvec4 c3;
        layout(location = 4) in vec4 c4;
        layout(std140) uniform Bones { vec4 bones[768]; };
        struct Draw { vec4 color; vec4 m; vec4 a; vec4 b; };
        uniform Draw d;
        out Figure { vec2 uv; vec3 at; vec3 r0; vec3 r1; vec3 r2; } v;
        #define BODY(name) void name() { vec3 p = c0; vec3 n = c1; vec2 uv = c2; ivec4 id = ivec4(c3); vec4 w = c4;
        #define DONE }
        #define STAND(q) gl_Position = vec4((q).x, -(q).y, (q).z * 2.0 - (q).w, (q).w)
        #define LAY(p) gl_Position = vec4((p).x, (p).y, 0.0, 1.0)

        """

    private static let glslSkin = """
        in Figure { vec2 uv; vec3 at; vec3 r0; vec3 r1; vec3 r2; } v;
        struct Draw { vec4 color; vec4 m; vec4 a; vec4 b; };
        uniform Draw d;
        uniform sampler2D tex0;
        uniform sampler2D tex1;
        uniform sampler2D tex2;
        out vec4 ink;
        #define SKIN(name) vec4 name() {
        #define END }

        """

    private static let metalShared = """
        #include <metal_stdlib>
        using namespace metal;
        struct Quad { float4 rect; float4 m; float4 color; float4 a; float4 b; };
        struct Uniforms {

        """ + fields + """
        };
        struct Varyings {
          float4 position [[position]];
          float2 uv; float2 px;
          float4 color [[flat]]; float4 a [[flat]]; float4 b [[flat]]; float4 m [[flat]]; float2 size [[flat]];
        };
        struct Corner { short4 p; char4 n; ushort2 uv; uchar4 bones; uchar4 weights; };
        struct Draw { float4 color; float4 m; float4 a; float4 b; };
        struct Figure { float4 position [[position]]; float2 uv; float3 at; float3 r0; float3 r1; float3 r2; };
        constexpr sampler smooth_(filter::linear, address::clamp_to_edge);
        constexpr sampler fine_(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));
        #define SAMPLE(t, at) t.sample(smooth_, at)
        #define FINE(t, at) t.sample(fine_, at)
        #define CRISP(t, at) t.sample(fine_, at, bias(-0.5))
        #define SHEET texture2d<float>
        #define WITH constant Uniforms &u,
        #define KIT u,
        #define VERT(name) vertex Varyings name(uint vertex_ [[vertex_id]], uint one_ [[instance_id]], const device Quad *quads [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) { Quad q = quads[one_]; int vid = int(vertex_); Varyings v;
        #define DONE return v; }
        #define PLACE(p, target) v.position = float4((p).x / (target).x * 2.0 - 1.0, 1.0 - (p).y / (target).y * 2.0, 0.0, 1.0)
        #define FRAG(name) fragment float4 name(Varyings v [[stage_in]], constant Uniforms &u [[buffer(1)]], texture2d<float> tex0 [[texture(0)]], texture2d<float> tex1 [[texture(1)]], texture2d<float> tex2 [[texture(2)]]) {
        #define END }
        #define STAND(q) v.position = q
        #define LAY(p) v.position = float4((p).x, -(p).y, 0.0, 1.0)
        #define dFdx(x) dfdx(x)
        #define dFdy(x) dfdy(x)
        #define BODY(name) vertex Figure name(uint vertex_ [[vertex_id]], const device Corner *corners [[buffer(0)]], constant Uniforms &u [[buffer(1)]], constant Draw &d [[buffer(2)]], constant float4 *bones [[buffer(3)]]) { Corner c_ = corners[vertex_]; float3 p = float3(c_.p.xyz) / 32767.0; float3 n = float3(c_.n.xyz) / 127.0; float2 uv = float2(c_.uv) / 65535.0; int4 id = int4(c_.bones); float4 w = float4(c_.weights) / 255.0; Figure v;
        #define SKIN(name) fragment float4 name(Figure v [[stage_in]], constant Uniforms &u [[buffer(1)]], constant Draw &d [[buffer(2)]], texture2d<float> tex0 [[texture(0)]], texture2d<float> tex1 [[texture(1)]], texture2d<float> tex2 [[texture(2)]]) {

        """
}

/// What every program reads beside its quads, in the order the shaders name it: pixels, seconds and
/// light. Sixty-two groups of four floats.
public struct ColosseumUniforms: Sendable, Equatable {
    public typealias Four = SIMD4<Float>

    public var screen = Four(1, 1, 1, 0)
    public var camera = Four()
    public var wind = Four(0, 1, 0, 1)
    public var mood = Four(0, 0, 0, 1)
    public var sky0 = Four()
    public var sky1 = Four()
    public var sky2 = Four()
    public var stone = Four()
    public var torch = Four()
    public var key = Four()
    public var ambient = Four()
    public var grass0 = Four()
    public var grass1 = Four()
    public var soil = Four()
    public var glass = Four()
    public var accent = Four()
    public var violet = Four()
    public var sand = Four()
    public var shock = (Four(), Four(), Four(), Four())
    public var iris = Four()
    public var bowl = Four()
    /// The colour each island's turf is turned, and how far.
    public var isle = (Four(), Four(), Four(), Four(), Four(), Four(), Four(), Four())
    /// How far each island stands from its place, in pixels, and how much of it is there.
    public var lift = (Four(), Four(), Four(), Four(), Four(), Four(), Four(), Four())
    /// Where a raid is seen from.
    public var eye = Four()
    /// What takes a place in a raid's world to the screen, by rows.
    public var view = (Four(1, 0, 0, 0), Four(0, 1, 0, 0), Four(0, 0, 1, 0), Four(0, 0, 0, 1))
    /// The way the eye looks through the screen's first corner, and how that turns with every pixel across
    /// and down.
    public var ray = (Four(), Four(), Four())
    /// Where a raid's light comes from, and how strong it is.
    public var sun = Four(0, 1, 0, 1)
    /// The spells that light the one that is fought: where each is and how fast it fades, and its colour.
    public var spot = (Four(), Four(), Four(), Four())
    public var tint = (Four(), Four(), Four(), Four())
    /// The middle of what the shadow's texture covers of the ground, and what turns its width to one.
    public var dusk = Four(0, 0, 1, 1)
    /// A raid's own colours: its stone and how far it is tinted, what glows in its floor and how bright, the
    /// light from behind and how strong, and the crowd's cheer, the fog and two to spare.
    public var pit = (Four(), Four(), Four(), Four())

    public init() {}

    public static func == (lhs: ColosseumUniforms, rhs: ColosseumUniforms) -> Bool {
        lhs.floats == rhs.floats
    }

    public var floats: [Float] {
        withUnsafeBytes(of: self) { Array($0.bindMemory(to: Float.self)) }
    }

    mutating func setShock(_ index: Int, _ value: Four) {
        switch index {
        case 0: shock.0 = value
        case 1: shock.1 = value
        case 2: shock.2 = value
        default: shock.3 = value
        }
    }

    mutating func setIsle(_ index: Int, _ value: Four) {
        switch index {
        case 0: isle.0 = value
        case 1: isle.1 = value
        case 2: isle.2 = value
        case 3: isle.3 = value
        case 4: isle.4 = value
        case 5: isle.5 = value
        case 6: isle.6 = value
        default: isle.7 = value
        }
    }

    mutating func setLift(_ index: Int, _ value: Four) {
        switch index {
        case 0: lift.0 = value
        case 1: lift.1 = value
        case 2: lift.2 = value
        case 3: lift.3 = value
        case 4: lift.4 = value
        case 5: lift.5 = value
        case 6: lift.6 = value
        default: lift.7 = value
        }
    }
}
