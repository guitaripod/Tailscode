import Foundation

/// The programs that draw the Colosseum, written once in the overlap of GLSL and the Metal shading
/// language and dressed for whichever a machine speaks. A program is a vertex and a fragment function
/// named after it; every one reads the same quad and the same uniforms, so a renderer holds no
/// knowledge of what any of them shows.
public enum ColosseumProgram: Int32, CaseIterable, Sendable {
    case sky, isle, relief, lamp, far, near, blade, leaf, block, cloth, flame, face, aura, gear, fx, puff
    case crystal, shade, plate, word, glyph, engine, veil, globe, bank, earth, glass, grit

    public var vertex: String {
        switch self {
        case .blade: return "vs_blade"
        case .leaf: return "vs_leaf"
        case .cloth: return "vs_cloth"
        default: return "vs_quad"
        }
    }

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
        }
    }

    /// How many corners one instance takes, as a triangle strip.
    public var corners: Int32 {
        switch self {
        case .blade: return 9
        case .cloth: return 26
        default: return 4
        }
    }
}

public enum ColosseumShaders {
    /// The texts the programs are built from, by name and in order, so a tool can swap one for a
    /// file being worked on without building anything again.
    public static let parts: [(name: String, text: String)] = [
        ("common", common), ("corners", corners), ("sky", sky), ("isle", isle), ("living", living),
        ("folk", folk), ("magic", magic), ("print", print),
    ]

    /// One program's whole vertex and fragment sources for OpenGL 3.3.
    public static func glsl(_ program: ColosseumProgram, parts: [(name: String, text: String)] = parts) -> (
        vertex: String, fragment: String
    ) {
        func text(_ name: String) -> String { parts.first { $0.name == name }?.text ?? "" }
        let shared = glslShared + text("common")
        let drawn = parts.filter { $0.name != "common" && $0.name != "corners" }.map(\.text).joined()
        return (
            shared + glslVertex + text("corners") + "void main() { \(program.vertex)(); }\n",
            shared + glslFragment + drawn + "void main() { ink = \(program.fragment)(); }\n"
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

        """

    private static let glslShared = """
        #version 330 core
        #define float2 vec2
        #define float3 vec3
        #define float4 vec4
        #define saturate(x) clamp(x, 0.0, 1.0)
        #define atan2(y, x) atan(y, x)
        #define SAMPLE(t, at) texture(t, at)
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
        constexpr sampler smooth_(filter::linear, address::clamp_to_edge);
        #define SAMPLE(t, at) t.sample(smooth_, at)
        #define SHEET texture2d<float>
        #define WITH constant Uniforms &u,
        #define KIT u,
        #define VERT(name) vertex Varyings name(uint vertex_ [[vertex_id]], uint one_ [[instance_id]], const device Quad *quads [[buffer(0)]], constant Uniforms &u [[buffer(1)]]) { Quad q = quads[one_]; int vid = int(vertex_); Varyings v;
        #define DONE return v; }
        #define PLACE(p, target) v.position = float4((p).x / (target).x * 2.0 - 1.0, 1.0 - (p).y / (target).y * 2.0, 0.0, 1.0)
        #define FRAG(name) fragment float4 name(Varyings v [[stage_in]], constant Uniforms &u [[buffer(1)]], texture2d<float> tex0 [[texture(0)]], texture2d<float> tex1 [[texture(1)]], texture2d<float> tex2 [[texture(2)]]) {
        #define END }

        """
}

/// What every program reads beside its quads, in the order the shaders name it: pixels, seconds and
/// light. Forty groups of four floats.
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
