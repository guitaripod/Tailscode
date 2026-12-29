import CodingAgentKit
import Foundation

/// The light a live 3D model stands in: what lit Blender's own picture of it, so the picture on a card
/// and the model it turns into are lit alike. The lamps stand still while a person walks round.
///
/// A server that says nothing of the light, having no Blender to ask, leaves the model in a
/// photographer's three lamps and a soft room, which are the ones `model-view.py` puts round a model
/// that brings no light of its own.
public struct Model3DStudio: Sendable, Equatable {
    public let lamps: [ModelView.Light.Lamp]
    public let room: SIMD3<Double>
    public let film: Model3DFilm
    /// What all the light is multiplied with before it is developed.
    public let gain: Double
    public let middle: SIMD3<Double>
    public let reach: Double

    /// The lamps a renderer has room for.
    public static let most = 6

    private static let stands: [(place: SIMD3<Double>, power: Double, width: Double)] = [
        (SIMD3(-1.6, 1.8, 1.6), 130, 1.1), (SIMD3(2.2, 0.3, 1.2), 14, 2.4), (SIMD3(0.9, 1.7, -2.0), 150, 1.0),
    ]

    public init(_ facts: Model3DShelf.Facts) {
        let home = facts.orbit
        let light = facts.light ?? Self.photographers(home: home, middle: facts.middle ?? home.target)
        lamps = Array(light.lamps.prefix(Self.most))
        room = light.room
        film = Model3DFilm(light.film)
        gain = pow(2, light.exposure)
        middle = facts.middle ?? home.target
        reach = home.reach
    }

    private static func photographers(home: Model3DOrbit, middle: SIMD3<Double>) -> ModelView.Light {
        let reach = home.reach
        let back = (home.eye - home.target) / home.distance
        let lamps = stands.enumerated().map { index, stand in
            let way = home.right * stand.place.x + home.up * stand.place.y + back * stand.place.z
            let power = stand.power * reach * reach / .pi
            return ModelView.Light.Lamp(
                place: middle + way * (reach * 1.5), light: SIMD3(repeating: power), width: stand.width * reach,
                facing: -way / Model3DOrbit.length(way), isShadowing: index == 0)
        }
        return ModelView.Light(lamps: lamps, room: SIMD3(0.8, 0.86, 1.0) * 0.16)
    }
}

/// One of Blender's films as a renderer runs it: the three colours are mixed, each is put on the curve
/// by how many stops it is, and they are mixed back.
///
/// The numbers are fitted to Blender's own colour engine over twenty thousand colours, AgX to within
/// 1.7 of 255 on average and Filmic to within 0.3. `standard` has no curve at all.
public struct Model3DFilm: Sendable, Equatable {
    /// Rows of the two mixes.
    public let into: [SIMD3<Double>]
    public let back: [SIMD3<Double>]
    /// The curve, its highest power first.
    public let curve: [Double]
    public var isPlain: Bool { curve.isEmpty }

    /// How many stops from the bottom of the curve to its top, and where the bottom lies.
    public static let stops = 16.5
    public static let floor = -12.47393

    public init(_ film: ModelView.Light.Film) {
        switch film {
        case .agx:
            into = Self.mix(0.3180366, 0.09665664, 0.1209112, 0.1206046, 0.09150618, 0.1913138)
            back = Self.mix(-0.628396, -0.1583571, -0.2197141, -0.05112656, -0.1725471, -0.2961202)
            curve = [40.92783, -94.03061, 48.79999, 30.99002, -36.25833, 11.92501, -1.275201]
        case .filmic:
            into = Self.mix(0, 0, 0, 0, 0, 0)
            back = into
            curve = [36.01799, -103.2619, 104.4851, -44.61774, 8.832597, -0.4472674, 0.01701227]
        case .standard:
            into = Self.mix(0, 0, 0, 0, 0, 0)
            back = into
            curve = []
        }
    }

    /// A mix that leaves grey as it is, from what each colour takes of the other two.
    private static func mix(
        _ rg: Double, _ rb: Double, _ gr: Double, _ gb: Double, _ br: Double, _ bg: Double
    ) -> [SIMD3<Double>] {
        [SIMD3(1 - rg - rb, rg, rb), SIMD3(gr, 1 - gr - gb, gb), SIMD3(br, bg, 1 - br - bg)]
    }

    /// The colour some light comes out as, from 0 to 1: what the shaders do, for a check to hold them to.
    public func developed(_ light: SIMD3<Double>) -> SIMD3<Double> {
        func screen(_ value: Double) -> Double {
            let value = min(max(value, 0), 1)
            return value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055
        }
        func mixed(_ rows: [SIMD3<Double>], _ colour: SIMD3<Double>) -> SIMD3<Double> {
            SIMD3((rows[0] * colour).sum(), (rows[1] * colour).sum(), (rows[2] * colour).sum())
        }
        func curved(_ value: Double) -> Double {
            let stop = min(max((log2(max(value, 1e-10)) - Self.floor) / Self.stops, 0), 1)
            return pow(max(curve.reduce(0) { $0 * stop + $1 }, 0), 2.2)
        }
        guard !isPlain else { return SIMD3(screen(light.x), screen(light.y), screen(light.z)) }
        let ready = mixed(into, light)
        let seen = mixed(back, SIMD3(curved(ready.x), curved(ready.y), curved(ready.z)))
        return SIMD3(screen(seen.x), screen(seen.y), screen(seen.z))
    }
}
