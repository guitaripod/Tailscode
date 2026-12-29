import CCastArt
import CPicture
import Foundation
import Testing

@testable import TailscodeCore

/// The files the app carries, given to Core as an app gives them.
enum CastArtForTests {
    static func register() {
        CastArt.register { name in
            var length = 0
            return tailscode_cast_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
        }
    }

    static var names: Set<String> {
        Set((0..<tailscode_cast_art_count()).compactMap { tailscode_cast_art_name($0).map { String(cString: $0) } })
    }
}

@Suite("Sculpted characters")
struct SculptTests {
    init() { CastArtForTests.register() }

    @Test("every character was sculpted, small and large, with the hunt's films and paintings beside them, and nothing else")
    func complete() {
        let wanted = BrandMark.allCases.flatMap { mark in
            ["small/\(mark.rawValue).cast"] + ["color", "alpha", "normal"].map { "large/\(mark.rawValue).\($0).jpg" }
        }
        let hunt = TigerClip.allCases.flatMap { ["tiger/\($0.rawValue).reel", "tiger/small/\($0.rawValue).reel"] } + [HuntLand.wide, .tall].map(\.name)
        #expect(Set(wanted + hunt) == CastArtForTests.names)
    }

    @Test("a sculpture is cut the way its drawing moves: every layer rides a run, every eye has its layer", arguments: BrandMark.allCases)
    func rides(_ mark: BrandMark) throws {
        let sculpt = try #require(CastSculpt.of(mark)), anatomy = MarkAnatomy.of(mark)
        #expect(sculpt.layers.allSatisfy { anatomy.parts.indices.contains($0.run) })
        for (kind, index) in zip([CastSculpt.Kind.left, .right], anatomy.eyes) {
            #expect(sculpt.layers.filter { $0.kind == kind }.map(\.run) == [index])
        }
        let isFaceless = BrandMark.faceless.contains(mark), moods = isFaceless ? 0 : 1
        #expect(sculpt.layers.count { $0.kind == .right } == max(0, anatomy.eyes.count - 1))
        for mood in [CastSculpt.Kind.glad, .crossed, .shut] { #expect(sculpt.layers.count { $0.kind == mood } == moods) }
        let bodies = sculpt.layers.filter { $0.kind == .body }, veins = sculpt.layers.filter { $0.kind == .vein }
        #expect(!bodies.isEmpty && (isFaceless ? veins.map(\.run) == bodies.map(\.run) : veins.isEmpty))
        #expect(isFaceless == (MarkCharacter.of(mark).light != nil) && isFaceless == anatomy.eyes.isEmpty)
        #expect(sculpt.corners.allSatisfy { (0...1).contains($0.u) && (0...1).contains($0.v) && (-2...26).contains($0.x) && (-2...26).contains($0.y) })
        #expect(sculpt.cells.count < 200)
    }

    @Test("its pages are what the file says they are", arguments: [BrandMark.claude, .xiaomi, .hunyuan])
    func pages(_ mark: BrandMark) throws {
        let sculpt = try #require(CastSculpt.of(mark))
        let small = try #require(sculpt.smallPage()), large = try #require(sculpt.largePage(halved: 0)), carving = try #require(sculpt.carving(halved: 0))
        #expect((small.width, small.height) == (CastSculpt.wide / CastSculpt.shrink, sculpt.height / CastSculpt.shrink))
        #expect((large.width, large.height) == (CastSculpt.wide, sculpt.height))
        #expect((carving.width, carving.height) == (CastSculpt.wide / 2, sculpt.height / 2))
    }

    @Test("a sculpture at rest fills the shape its drawing has", arguments: BrandMark.allCases)
    func fits(_ mark: BrandMark) throws {
        let side = 96, picture = try #require(SculptStudio.shared.icon(mark, side: Double(side)))
        var covered = Array(repeating: false, count: side * side)
        for y in 0..<picture.height {
            for x in 0..<picture.width where picture.pixels[(y * picture.width + x) * 4 + 3] > 40 {
                let at = (x + picture.x, y + picture.y)
                if (0..<side).contains(at.0), (0..<side).contains(at.1) { covered[at.1 * side + at.0] = true }
            }
        }
        let anatomy = MarkAnatomy.of(mark), unit = Double(side) / 24
        let xs = (0..<side * side).filter { covered[$0] }.map { $0 % side }, ys = (0..<side * side).filter { covered[$0] }.map { $0 / side }
        #expect(abs(Double(xs.min() ?? 0) / unit - anatomy.minX) < 1.6 && abs(Double(xs.max() ?? 0) / unit - anatomy.maxX) < 1.6)
        #expect(abs(Double(ys.min() ?? 0) / unit - anatomy.minY) < 1.6 && abs(Double(ys.max() ?? 0) / unit - anatomy.maxY) < 1.8)
    }

    @Test("a sculpture moves as its drawing does, in every pose", arguments: FacePose.allCases)
    func moves(_ pose: FacePose) throws {
        for mark in BrandMark.allCases {
            let sculpt = try #require(CastSculpt.of(mark))
            var motion = FaceMotion(seed: mark.rawValue, bare: true)
            let crest = AgentCrest(agent: nil, name: "", maker: mark, tier: .rest)
            for step in 0..<40 {
                let frame = motion.frame(at: Double(step) / 10, pose: pose, crest: crest, dark: true)
                let stands = try #require(frame.sculpt), net = stands.net(of: sculpt)
                #expect(net.points.allSatisfy { (-14...38).contains($0.x) && (-14...38).contains($0.y) }, "\(mark) \(pose)")
                #expect(net.cells.allSatisfy { Int(max($0.0, $0.1, $0.2, $0.3)) < net.points.count })
                let flat = frame.hero.flatMap { MarkAnatomy.flatten($0.outline.steps) }.map(\.0)
                let middle = net.points.map(\.x).reduce(0, +) / Float(net.points.count)
                #expect(Double(middle) > (flat.min() ?? 0) - 1 && Double(middle) < (flat.max() ?? 24) + 1)
            }
        }
    }

    @Test("a glad face wears arches and a failed one crosses, where its eyes were")
    func moods() throws {
        let sculpt = try #require(CastSculpt.of(.claude)), crest = AgentCrest(agent: nil, name: "", maker: .claude, tier: .rest)
        var motion = FaceMotion(seed: "a", bare: true)
        #expect(try #require(motion.frame(at: 0, pose: .idle, crest: crest, dark: true).sculpt).moods.isEmpty)
        for (pose, glad) in [(FacePose.done, true), (.error, false)] {
            var motion = FaceMotion(seed: "a", bare: true)
            let stands = try #require(motion.frame(at: 0, pose: pose, crest: crest, dark: true).sculpt)
            #expect(stands.moods.count == 2 && stands.mood == (glad ? .glad : .crossed))
            let unworn = sculpt.layers.filter { [.left, .right, .shut].contains($0.kind) }.map(\.cells.count).reduce(0, +)
            #expect(stands.net(of: sculpt).cells.count == sculpt.cells.count - unworn)
        }
    }

    /// How a character at `tier` stands after a while of doing `pose`, and how much light there is in its picture.
    private func burning(_ mark: BrandMark, _ tier: PowerTier, _ pose: FacePose, seconds: Double = 3, still: Bool = false, power: Power? = nil) throws -> (pose: SculptPose, light: SIMD3<Double>, top: Float) {
        var motion = FaceMotion(seed: "a", power: power, bare: true)
        let crest = AgentCrest(agent: nil, name: "", maker: mark, tier: tier)
        var stands: SculptPose?
        for step in 0...Int(seconds * 30) { stands = motion.frame(at: Double(step) / 30, pose: pose, crest: crest, dark: true, reduceMotion: still).sculpt }
        let pose = try #require(stands), picture = try #require(SculptStudio.shared.picture(pose, unit: 4, x: 0, y: 0)), sculpt = try #require(CastSculpt.of(mark))
        var light = SIMD3<Double>()
        for at in stride(from: 0, to: picture.pixels.count, by: 4) { light += SIMD3(Double(picture.pixels[at + 2]), Double(picture.pixels[at + 1]), Double(picture.pixels[at])) }
        return (pose, light / Double(255 * 96 * 96), pose.net(of: sculpt).points.map(\.y).min() ?? 0)
    }

    @Test("light climbs a faceless one with its level and lifts it apart, moving or held still", arguments: BrandMark.faceless.sorted { $0.rawValue < $1.rawValue })
    func climbs(_ mark: BrandMark) throws {
        for still in [false, true] {
            let steps = try PowerTier.allCases.map { try burning(mark, $0, .idle, still: still) }
            for (low, high) in zip(steps, steps.dropFirst()) {
                #expect(high.light.sum() > low.light.sum() + 0.004, "\(mark) \(high.pose.glow.level) still \(still)")
                #expect(still ? high.top == low.top : high.top < low.top)
            }
        }
        #expect(try burning(mark, .five, .idle, power: Power(PowerSetting(isOn: false))).pose.glow.level == 0)
    }

    @Test("a level's light stands lower than the next one's and burns no less, and every height of a character has some")
    func tide() {
        let heights = stride(from: Float(0.5), through: 23, by: 0.5)
        for level in stride(from: Float(0), to: 5, by: 0.25) {
            let low = SculptGlow(level: level), high = SculptGlow(level: level + 0.25)
            #expect(heights.allSatisfy { high.strength(at: $0) >= low.strength(at: $0) - 0.03 && (0.18...SculptGlow.most).contains(low.strength(at: $0)) })
        }
        #expect(SculptGlow(level: 1).strength(at: 21) > 0.85 && SculptGlow(level: 1).strength(at: 12) < 0.25 && SculptGlow(level: 5).strength(at: 1) > 1)
        let ramp = SculptGlow.rest.ramp(of: MarkLight(tint: FaceRGB(0.5, 0.25, 1)))
        let small = SculptGlow.rest.ramp(of: MarkLight(tint: FaceRGB(0.5, 0.25, 1)), pixels: 40)
        #expect(small[60] >> 24 > ramp[60] >> 24 && small[255] == ramp[255], "a small one is lit so that it can be made out")
        #expect(ramp.count == 256 && ramp[0] == 0 && ramp[255] >> 24 == 255)
        #expect(ramp.allSatisfy { pixel in [0, 8, 16].allSatisfy { (pixel >> $0) & 255 <= pixel >> 24 } })
    }

    @Test("a lantern's light spreads from its lamp, wherever that hangs, to the tips of it, and is a candle's where it is hottest")
    func spreads() throws {
        for mark in AvatarPack.lanterns.avatars {
            let light = try #require(MarkCharacter.of(mark).light), heart = try #require(light.heart), sculpt = try #require(CastSculpt.of(mark))
            let away = sculpt.corners.map { (corner: $0, far: (($0.x - heart.x) * ($0.x - heart.x) + ($0.y - heart.y) * ($0.y - heart.y)).squareRoot()) }.sorted { $0.far < $1.far }
            let near = try #require(away.first?.corner), tip = try #require(away.last?.corner)
            func burns(_ corner: CastSculpt.Corner, _ level: Float) -> Float { SculptGlow(level: level).strength(at: corner.x, corner.y, from: heart) }
            #expect(burns(near, 1) > 0.7 && burns(tip, 1) < 0.25 && burns(tip, 5) > 1, "\(mark)")
            #expect((0..<5).allSatisfy { burns(tip, Float($0) + 1) >= burns(tip, Float($0)) - 0.12 })
            #expect(light.core.colour.x > light.core.colour.z && SculptGlow.rest.ramp(of: light, pixels: 40) == SculptGlow.rest.ramp(of: light))
        }
        #expect(SculptGlow(level: 3).strength(at: 0, 7, from: nil) == SculptGlow(level: 3).strength(at: 7))
    }

    @Test("the light stands at the level it is given where the fire is drawn apart, as the Colosseum does")
    func lightApartFromFire() {
        let crest = AgentCrest(agent: .starBlackKing, name: "King", maker: nil, tier: .rest)
        func level(_ light: PowerTier?) -> Float? {
            var motion = FaceMotion(seed: "king", area: .arena, power: .standard, bare: true)
            return motion.frame(at: 0, pose: .working, crest: crest, dark: true, light: light).sculpt?.glow.level
        }
        #expect(level(nil) == 0)
        #expect(level(PowerTier.allCases.last) == Float(PowerTier.allCases.last?.rawValue ?? -1))
    }

    @Test("a faceless one says with its light what a face says: red on a failure, an ember asleep, a pulse at work")
    func says() throws {
        for mark in [BrandMark.starBlackQueen, .starWhiteKnight, .starGreenPawn, .snowCrane, .indigoWolf, .fernOwl] {
            let calm = try burning(mark, .three, .idle), failed = try burning(mark, .three, .error, seconds: 3.9), asleep = try burning(mark, .three, .asleep)
            #expect(failed.pose.glow.alarm > 0.98 && failed.light.x / failed.light.sum() > calm.light.x / calm.light.sum() + 0.05)
            #expect(asleep.light.sum() < calm.light.sum() * 0.93 && asleep.pose.glow.power < 0.45 && asleep.top > calm.top)
            #expect(try burning(mark, .three, .working).pose.glow.pulse > 0.3 && calm.pose.glow.pulse < 0.1)
            #expect(try burning(mark, .three, .working).pose.moods.isEmpty)
        }
        var motion = FaceMotion(seed: "a", bare: true)
        let crest = AgentCrest(agent: nil, name: "", maker: .starRedKing, tier: .two)
        let frames = (0..<60).map { motion.frame(at: Double($0) / 30, pose: .waiting, crest: crest, dark: true) }
        #expect(zip(frames, frames.dropFirst()).contains { !$0.looksLike($1, within: 100) })
    }

    @Test("a sleeper's lids are down, and its eyes are gone while they are")
    func lids() throws {
        let sculpt = try #require(CastSculpt.of(.gemini)), crest = AgentCrest(agent: nil, name: "", maker: .gemini, tier: .rest)
        var motion = FaceMotion(seed: "a", bare: true)
        let stands = try #require(motion.frame(at: 0, pose: .asleep, crest: crest, dark: true).sculpt)
        #expect(stands.moods.count == 2 && stands.mood == .shut)
        #expect(stands.net(of: sculpt).cells.count < sculpt.cells.count)
    }

    @Test("cells that share an edge meet without a seam and cover no pixel twice")
    func seams() {
        let page = [UInt8](repeating: 128, count: 8 * 8 * 4)
        var corners: [TailscodeSculptCorner] = [], cells: [(UInt16, UInt16, UInt16, UInt16)] = []
        for j in 0...6 {
            for i in 0...6 {
                let x = Float(i) * 9.37 + 4.1 + Float(j) * 1.3, y = Float(j) * 8.61 + 5.3 + sin(Float(i)) * 2
                corners.append(TailscodeSculptCorner(x: x, y: y, u: Float(i), v: Float(j), light: 0))
                if i < 6, j < 6 { cells.append((UInt16(j * 7 + i), UInt16(j * 7 + i + 1), UInt16(j * 7 + i + 7), UInt16(j * 7 + i + 8))) }
            }
        }
        var to = [UInt8](repeating: 0, count: 80 * 80 * 4)
        cells.withUnsafeBytes { tailscode_sculpt_lay(&to, 80, 80, page, 8, 8, corners, $0.bindMemory(to: (UInt16, UInt16, UInt16, UInt16).self).baseAddress, cells.count, nil) }
        let covers = stride(from: 3, to: to.count, by: 4).map { to[$0] }
        #expect(Set(covers) == [0, 128])
        let inside = (0..<80).flatMap { y in (0..<80).map { ($0, y) } }.filter { x, y in x > 16 && x < 56 && y > 14 && y < 52 }
        #expect(inside.allSatisfy { covers[$0.1 * 80 + $0.0] == 128 })
    }

    @Test("a small icon stays the flat drawing, and so does everything where no art was registered")
    func smallIsFlat() {
        #expect(!SculptStudio.shows(.claude, pixels: 15))
        #expect(SculptStudio.shows(.claude, pixels: 16))
        #expect(SculptStudio.shared.icon(.claude, side: 12) == nil)
    }

    @Test("art comes from a named folder first and the app's own after it, and a folder that is not there means none")
    func shelves() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data([7]).write(to: folder.appendingPathComponent("mine"))
        let own = UnsafeMutableRawBufferPointer.allocate(byteCount: 2, alignment: 1)
        own.initializeMemory(as: UInt8.self, repeating: 1)
        defer { own.deallocate() }
        nonisolated(unsafe) let carried = UnsafeRawBufferPointer(own)
        let named = ArtShelf(at: folder), bare = ArtShelf(at: folder.appendingPathComponent("gone")), plain = ArtShelf(at: nil)
        for shelf in [named, bare, plain] { shelf.lookup = { _ in carried } }
        #expect(named.bytes("mine")?.raw.count == 1 && named.bytes("other")?.raw.count == 2)
        #expect(plain.bytes("mine")?.raw.count == 2 && plain.isThere)
        #expect(bare.bytes("mine") == nil && !bare.isThere)
    }
}
