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

    @Test("every character was sculpted, small and large, and nobody else")
    func complete() {
        let wanted = BrandMark.allCases.flatMap { mark in
            ["small/\(mark.rawValue).cast"] + ["color", "alpha", "normal"].map { "large/\(mark.rawValue).\($0).jpg" }
        }
        #expect(Set(wanted) == CastArtForTests.names)
    }

    @Test("a sculpture is cut the way its drawing moves: every layer rides a run, every eye has its layer", arguments: BrandMark.allCases)
    func rides(_ mark: BrandMark) throws {
        let sculpt = try #require(CastSculpt.of(mark)), anatomy = MarkAnatomy.of(mark)
        #expect(sculpt.layers.allSatisfy { anatomy.parts.indices.contains($0.run) })
        for (kind, index) in zip([CastSculpt.Kind.left, .right], anatomy.eyes) {
            #expect(sculpt.layers.filter { $0.kind == kind }.map(\.run) == [index])
        }
        #expect(sculpt.layers.count { $0.kind == .right } == anatomy.eyes.count - 1)
        #expect(sculpt.layers.count { $0.kind == .glad } == 1)
        #expect(sculpt.layers.count { $0.kind == .crossed } == 1)
        #expect(sculpt.layers.count { $0.kind == .shut } == 1)
        let order = sculpt.layers.map { $0.kind == .body ? 0 : 1 }
        #expect(order.contains(0) && order.contains(1))
        #expect(sculpt.corners.allSatisfy { (0...1).contains($0.u) && (0...1).contains($0.v) && (-2...26).contains($0.x) && (-2...26).contains($0.y) })
        #expect(sculpt.cells.count < 160)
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
                corners.append(TailscodeSculptCorner(x: x, y: y, u: Float(i), v: Float(j)))
                if i < 6, j < 6 { cells.append((UInt16(j * 7 + i), UInt16(j * 7 + i + 1), UInt16(j * 7 + i + 7), UInt16(j * 7 + i + 8))) }
            }
        }
        var to = [UInt8](repeating: 0, count: 80 * 80 * 4)
        cells.withUnsafeBytes { tailscode_sculpt_lay(&to, 80, 80, page, 8, 8, corners, $0.bindMemory(to: (UInt16, UInt16, UInt16, UInt16).self).baseAddress, cells.count) }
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
