import Foundation

/// What grows on an island: a plant for every file the agent has changed, its kind the file's, its
/// height the lines the work put into it, and it puts on new growth as they are written. Beside
/// them stands the grass, which only bends. Both lie in buffers a GPU keeps, filled again only when
/// a file changes or the island moves.
struct ColosseumGarden: Sendable {
    enum Species: Sendable, CaseIterable { case fern, daisy, tulip, bell, mushroom, crystal, bush }

    struct Plant: Sendable {
        var name: String
        var species: Species
        var place: Int
        var lines: Int
        var since: Double
        /// How much of its height it already had when it last grew.
        var from: Double
        var height: Double
    }

    private(set) var plants: [Plant] = []
    /// How many plants there is room for.
    private(set) var room = 0

    /// Reads the files, newest last, and answers whether anything grew.
    mutating func read(_ files: [WallFile], room: Int, at time: Double, grown: Bool) -> Bool {
        var changed = room != self.room
        self.room = room
        let kept = files.suffix(room)
        let names = Set(kept.map(\.name))
        let before = plants.count
        plants.removeAll { !names.contains($0.name) || $0.place >= room }
        if plants.count != before { changed = true }
        for file in kept {
            let lines = file.added + file.removed
            let height = Self.height(lines: lines)
            if let index = plants.firstIndex(where: { $0.name == file.name }) {
                guard plants[index].lines != lines else { continue }
                let risen = plants[index].height * Self.growth(plants[index], at: time)
                plants[index].from = min(1, risen / max(0.01, height))
                plants[index].height = height
                plants[index].lines = lines
                plants[index].since = time
                changed = true
            } else {
                let taken = Set(plants.map(\.place))
                guard let place = (0..<room).first(where: { !taken.contains($0) }) else { continue }
                plants.append(
                    Plant(
                        name: file.name, species: Self.species(of: file.name), place: place, lines: lines,
                        since: grown ? -9 : time, from: grown ? 1 : 0, height: height))
                changed = true
            }
        }
        return changed
    }

    private static func growth(_ plant: Plant, at time: Double) -> Double {
        ColosseumMath.mix(plant.from, 1, ColosseumMath.easeOut((time - plant.since) / 1.5))
    }

    /// From a sprout for a line to full height at five hundred.
    static func height(lines: Int) -> Double {
        0.40 + 0.60 * min(1, log(1 + Double(max(0, lines))) / log(500))
    }

    static func species(of name: String) -> Species {
        let lower = name.lowercased()
        if lower.contains("test") || lower.contains("spec") { return .tulip }
        let kind = lower.split(separator: ".").last.map(String.init) ?? ""
        switch kind {
        case "md", "txt", "rst", "adoc", "tex", "pdf": return .mushroom
        case "json", "yml", "yaml", "toml", "plist", "lock", "ini", "conf", "env", "xml", "csv", "sql", "xcstrings": return .crystal
        case "css", "scss", "less", "html", "htm", "svg", "vue", "svelte", "tsx", "jsx": return .daisy
        case "png", "jpg", "jpeg", "gif", "webp", "mp4", "mov", "mp3", "wav", "ttf", "otf", "blend", "glsl", "metal": return .bell
        case "sh", "bash", "zsh", "fish", "ps1", "service", "dockerfile", "makefile", "mk", "cmake", "gradle": return .bush
        default: return kind == lower ? .bush : .fern
        }
    }

    /// How many plants stand comfortably on an island.
    static func room(on isle: ColosseumLayout.Isle) -> Int {
        let wide = isle.beds.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) } * isle.cell.width
        return max(2, min(18, Int(wide / (38 * isle.unit))))
    }
}

/// Lays plants and grass down as quads.
struct ColosseumGrower {
    private var stems: [ColosseumQuad] = []
    private var leaves: [ColosseumQuad] = []
    private let scale: Float
    private let isle: ColosseumLayout.Isle
    /// What the shaders' clock was set back by, and the time now.
    private let epoch: Double
    private let now: Double
    private var seed: UInt64 = 0
    private var draw: UInt64 = 0

    init(isle: ColosseumLayout.Isle, scale: Double, epoch: Double, now: Double) {
        self.isle = isle
        self.scale = Float(scale)
        self.epoch = epoch
        self.now = now
    }

    /// When a plant began to grow, as the shaders count; nothing for one that has long stood.
    private func birth(_ plant: ColosseumGarden.Plant) -> Double {
        now - plant.since > 2.5 ? 0 : max(0.001, plant.since - epoch)
    }

    /// Where each place in the garden is, the ones nearest the fighter's back first.
    static func spots(_ isle: ColosseumLayout.Isle, room: Int) -> [ColosseumPoint] {
        let beds = isle.beds
        let total = beds.reduce(0) { $0 + ($1.upperBound - $1.lowerBound) }
        guard total > 0, room > 0 else { return [] }
        let step = total / Double(room)
        var shares: [Double] = []
        for bed in beds {
            let wide = bed.upperBound - bed.lowerBound
            let count = max(wide > step * 0.6 ? 1 : 0, Int((wide / step).rounded()))
            for index in 0..<count { shares.append(bed.lowerBound + wide * (Double(index) + 0.5) / Double(count)) }
        }
        while shares.count < room, let bed = beds.max(by: { $0.upperBound - $0.lowerBound < $1.upperBound - $1.lowerBound }) {
            shares.append(bed.lowerBound + (bed.upperBound - bed.lowerBound) * ColosseumMath.chance(UInt64(shares.count), 5))
        }
        let spread = shares.enumerated().sorted {
            ColosseumMath.chance(UInt64($0.offset), 71) < ColosseumMath.chance(UInt64($1.offset), 71)
        }
        return spread.prefix(room).map { entry in
            let depth = 0.40 + 0.38 * ColosseumMath.chance(UInt64(entry.offset), 13)
            return ColosseumPoint(x: isle.across(entry.element), y: isle.back(depth))
        }
    }

    /// The plants of a garden, back to front. An island too small for a bed, in a window squeezed on
    /// its way to another size, has no spots, and nothing grows on it until there is room again.
    mutating func quads(_ garden: ColosseumGarden) -> (stems: [ColosseumQuad], leaves: [ColosseumQuad]) {
        let spots = Self.spots(isle, room: garden.room)
        let tall = min(isle.stage.height * 0.40, 96 * isle.unit)
        let standing = garden.plants.filter { spots.indices.contains($0.place) }
        for plant in standing.sorted(by: { spots[$0.place].y < spots[$1.place].y }) {
            let spot = spots[plant.place]
            seed = ColosseumMath.seed(plant.name)
            draw = 0
            grow(plant, at: spot, height: tall * plant.height)
        }
        return (stems, leaves)
    }

    private mutating func chance() -> Double {
        draw += 1
        return ColosseumMath.chance(seed, draw)
    }

    private typealias Light = SIMD3<Float>
    private static let deep = Light(0.03, 0.10, 0.04)

    private mutating func grow(_ plant: ColosseumGarden.Plant, at spot: ColosseumPoint, height: Double) {
        let phase = chance() * 6
        let bend = (chance() - 0.5) * 0.44
        let k = isle.unit
        let birth = birth(plant)
        let from = plant.from
        let slot = Float(isle.slot)
        let scale = scale

        func leaf(_ up: Double, _ angle: Double, _ long: Double, _ wide: Double, _ kind: Float, _ color: Light, _ second: Light, x: Double = 0, y: Double = 0, stem: Bool = true) {
            leaves.append(
                ColosseumQuad(
                    rect: SIMD4(Float(spot.x + x), Float(spot.y + y), Float(long), Float(wide)) * scale,
                    m: SIMD4(Float(angle), kind, Float(phase), Float(up) * scale), color: SIMD4(color, 1),
                    a: SIMD4(stem ? Float(bend) : 0, stem ? Float(height) * scale : 0, Float(birth), slot), b: SIMD4(second, Float(from))))
        }
        func stalk(_ wide: Double, _ color: Light) {
            stems.append(
                ColosseumQuad(
                    rect: SIMD4(Float(spot.x), Float(spot.y), Float(height), Float(wide * k)) * scale,
                    m: SIMD4(Float(bend), 0, Float(phase), 0.7), color: SIMD4(color, 1), a: SIMD4(0, 0, Float(birth), 0),
                    b: SIMD4(slot, 0, 0, Float(from))))
        }
        let green = Light(0.15, 0.45, 0.14)
        switch plant.species {
        case .fern:
            stalk(1.6, Light(0.10, 0.28, 0.09))
            let pairs = 8
            for index in 0..<pairs {
                let up = (Double(index) + 1.2) / (Double(pairs) + 0.6)
                let long = height * 0.60 * (1 - up * 0.62)
                for side in [-1.0, 1.0] {
                    leaf(height * up * 0.96, side * (1.18 - 0.45 * up), long, long * 0.27, 0,
                        Light(0.16 + 0.06 * Float(chance()), 0.48, 0.15), Self.deep)
                }
            }
            leaf(height * 0.94, 0.05, height * 0.30, height * 0.09, 0, Light(0.30, 0.62, 0.20), Self.deep)
        case .daisy, .tulip, .bell:
            stalk(1.6, Light(0.10, 0.28, 0.09))
            for index in 0..<3 {
                let side: Double = index % 2 == 0 ? 1 : -1
                leaf(height * (0.08 + 0.14 * Double(index)), side * (0.75 - 0.1 * Double(index)), height * (0.42 - 0.05 * Double(index)), height * 0.13, 0, green, Self.deep)
            }
            bloom(plant.species, height: height, leaf: leaf)
        case .mushroom:
            leaf(0, -0.12, height * 0.66, height * 0.64, 3, Light(0.62, 0.07, 0.06), Light(0.86, 0.78, 0.66), stem: false)
            leaf(0, 0.16, height * 0.42, height * 0.40, 3, Light(0.62, 0.10, 0.06), Light(0.86, 0.78, 0.66), x: height * 0.36, y: 2 * k, stem: false)
        case .crystal:
            for (angle, long) in [(-0.55, 0.52), (0.5, 0.6), (-0.2, 0.86), (0.16, 1.0)] {
                leaf(0, angle * 0.7, height * long * 0.9, height * 0.25, 4, Light(0.14, 0.50, 0.80), Light(0.03, 0.10, 0.40), x: angle * height * 0.22, y: 2 * k, stem: false)
            }
        case .bush:
            for _ in 0..<16 {
                let turn = (chance() - 0.5) * 2.4
                let reach = (0.15 + 0.85 * chance()) * height * 0.42
                leaf(0, (chance() - 0.5) * 0.6, height * 0.34, height * 0.34, 1,
                    Light(0.07 + 0.07 * Float(chance()), 0.28 + 0.10 * Float(chance()), 0.10), Light(0.02, 0.09, 0.04),
                    x: sin(turn) * reach, y: -height * 0.02 - abs(cos(turn)) * reach, stem: false)
            }
            for _ in 0..<5 {
                let turn = (chance() - 0.5) * 2
                leaf(0, 0, height * 0.10, height * 0.10, 5, Light(0.80, 0.16, 0.08), Light(1.0, 0.45, 0.20),
                    x: sin(turn) * height * 0.4, y: -height * 0.18 - chance() * height * 0.3, stem: false)
            }
        }
    }

    private func bloom(
        _ species: ColosseumGarden.Species, height: Double,
        leaf: (Double, Double, Double, Double, Float, SIMD3<Float>, SIMD3<Float>, Double, Double, Bool) -> Void
    ) {
        switch species {
        case .daisy:
            leaf(height * 0.93, 0, height * 0.36, height * 0.36, 2, Light(0.92, 0.34, 0.08), Light(0.95, 0.72, 0.22), 0, 0, true)
        case .tulip:
            for angle in [-0.34, 0.34, 0] {
                leaf(height * 0.95, angle, height * 0.33, height * 0.17, 0, Light(0.86, 0.12, 0.30), Light(0.46, 0.04, 0.15), 0, 0, true)
            }
        default:
            for index in 0..<4 {
                let side: Double = index % 2 == 0 ? 1 : -1
                leaf(height * (0.62 + 0.11 * Double(index)), side * (0.9 - 0.18 * Double(index)), height * 0.21, height * 0.21, 2,
                    Light(0.26, 0.36, 0.95), Light(0.85, 0.90, 1.0), 0, 0, true)
            }
        }
    }

    /// The island the front of the glass counts as, for whatever sways there.
    static let front = 7

    /// What grows on the bank at the front of the glass: grass all along it and a few great fronds at
    /// its ends, dark because the light is behind them.
    static func front(_ layout: ColosseumLayout, epoch: Double) -> (blades: [ColosseumQuad], leaves: [ColosseumQuad]) {
        let k = layout.frontUnit, scale = layout.screen.scale, width = layout.screen.width
        var draw: UInt64 = 0
        func chance() -> Double {
            draw += 1
            return ColosseumMath.chance(4_211, draw)
        }
        var blades: [ColosseumQuad] = []
        for _ in 0..<Int(width / (4.6 * k)) {
            let x = chance() * width, end = pow(abs(x / width * 2 - 1), 3)
            let tall = (8 + 13 * chance() + 16 * end * chance()) * k
            blades.append(
                ColosseumQuad(
                    rect: SIMD4(Float(x), Float(layout.bank(at: x) + (6 + 5 * chance()) * k), Float(tall), Float((1.7 + 1.5 * chance()) * k)) * Float(scale),
                    m: SIMD4(Float((chance() - 0.5) * 0.9), Float(chance()), Float(chance() * 6), 0.2), color: SIMD4(0.05, 0.13, 0.05, 0.55),
                    a: SIMD4(repeating: 0), b: SIMD4(Float(front), 0, 0, 0)))
        }
        var leaves: [ColosseumQuad] = []
        let tall = min(190 * k, layout.screen.height * 0.20)
        for (n, x) in [0.006, 0.030, 0.972, 0.996].enumerated() {
            let side: Double = x < 0.5 ? 1 : -1
            let high = tall * [1.0, 0.62, 0.70, 0.92][n]
            let at = ColosseumPoint(x: x * width, y: layout.bank(at: x * width) + 8 * k)
            let bend = side * [0.20, 0.52, 0.46, 0.16][n], phase = Double(n) * 1.7
            blades.append(
                ColosseumQuad(
                    rect: SIMD4(Float(at.x), Float(at.y), Float(high), Float(2.6 * k)) * Float(scale), m: SIMD4(Float(bend), 0, Float(phase), 0.5),
                    color: SIMD4(0.03, 0.07, 0.03, 1), a: SIMD4(repeating: 0), b: SIMD4(Float(front), 0, 0, 0)))
            let pairs = 11
            for index in 0...pairs {
                let up = (Double(index) + 1.0) / (Double(pairs) + 1.2)
                let long = high * 0.46 * sin(.pi * min(1, 0.30 + up * 0.72)) + high * 0.05
                for turn in index == pairs ? [0.0] : [-1.0, 1.0] {
                    leaves.append(
                        ColosseumQuad(
                            rect: SIMD4(Float(at.x), Float(at.y), Float(long), Float(long * 0.24)) * Float(scale),
                            m: SIMD4(Float(turn * (1.22 - 0.42 * up)), 0, Float(phase), Float(high * up * 0.97 * scale)),
                            color: SIMD4(0.045 + 0.02 * Float(chance()), 0.13, 0.055, 1), a: SIMD4(Float(bend), Float(high * scale), -9, Float(front)),
                            b: SIMD4(0.012, 0.035, 0.018, 1)))
                }
            }
        }
        return (blades, leaves)
    }

    /// The grass of an island: what stands behind everything on it, back to front, and the fringe
    /// that hangs over its edge before it. The ring where the fighter stands is worn short.
    static func grass(_ isle: ColosseumLayout.Isle, scale: Double) -> (back: [ColosseumQuad], front: [ColosseumQuad]) {
        let k = isle.unit
        let width = isle.cell.width
        let slot = Float(isle.slot)
        let seed = UInt64(isle.slot) &* 7919 &+ 17
        let count = Int(width / (4.4 * k))
        let ring = isle.home.x - isle.cell.x
        var draw: UInt64 = 0
        func chance() -> Double {
            draw += 1
            return ColosseumMath.chance(seed, draw)
        }
        func back(_ x: Double) -> Double { -isle.lawn * pow(max(0, 1 - pow(abs(2 * x / width - 1), 7)), 0.42) }
        func blade(_ x: Double, _ y: Double, _ tall: Double, _ wide: Double, _ lean: Double, _ depth: Double) -> ColosseumQuad {
            ColosseumQuad(
                rect: SIMD4(Float(isle.cell.x + x), Float(isle.ground + y), Float(tall), Float(wide)) * Float(scale),
                m: SIMD4(Float(lean), Float(chance()), Float(chance() * 6), Float(depth)), color: SIMD4(repeating: 0),
                a: SIMD4(repeating: 0), b: SIMD4(slot, 0, 0, 0))
        }
        var behind: [(y: Double, quad: ColosseumQuad)] = []
        for _ in 0..<count {
            let x = (0.012 + 0.976 * chance()) * width, depth = chance()
            let y = back(x) * (1 - depth * 0.5)
            let tall = (9 + 12 * chance()) * k * (chance() < 0.1 ? 1.35 : 1)
            let near = abs(x - ring) < 62 * k && depth > 0.15
            let quad = blade(x, y + 1.5 * k, tall, (1.5 + 1.1 * chance()) * k, (chance() - 0.5) * 0.7, depth * 0.5)
            if !near { behind.append((y, quad)) }
        }
        var before: [ColosseumQuad] = []
        for _ in 0..<Int(Double(count) * 1.2) {
            let x = (0.006 + 0.988 * chance()) * width
            let short = abs(x - ring) < 54 * k ? 0.5 : 1
            before.append(
                blade(x, (1 + 4 * chance()) * k, (9 + 11 * chance()) * k * short, (1.6 + 1.2 * chance()) * k, (chance() - 0.5) * 0.9, 1))
        }
        return (behind.sorted { $0.y < $1.y }.map(\.quad), before)
    }
}
