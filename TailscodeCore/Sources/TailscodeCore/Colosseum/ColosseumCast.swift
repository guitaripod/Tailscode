import Foundation

/// Reads the pages characters are cut from on threads of its own, and keeps each only until whoever asked for it has
/// it: once a GPU holds them there is nothing left to keep them for.
final class CastReader: @unchecked Sendable {
    /// Whose page, and how many times it is half the large one.
    struct Key: Hashable, Sendable {
        var mark: BrandMark
        var level: Int
    }

    /// A page and the way every bit of it faces.
    struct Pages: Sendable {
        let colour: CastPage
        let facing: CastPage
    }

    private enum State {
        case asked, missing
        case read(Pages)
    }

    private let lock = NSLock()
    private var states: [Key: State] = [:]
    private let queue = DispatchQueue(label: "colosseum.cast", qos: .utility, attributes: .concurrent)
    /// Whether one that is asked for is read at once by whoever asks, for a picture made with nobody waiting.
    let isPatient: Bool

    init(isPatient: Bool) { self.isPatient = isPatient }

    /// The pages of `key` if they have been read, which are then the asker's alone, and their being read if they have
    /// not, at once where somebody `hurries`.
    func take(_ key: Key, hurries: Bool) -> Pages? {
        let isNew = lock.withLock { () -> Bool in
            guard states[key] == nil else { return false }
            states[key] = .asked
            return true
        }
        if isNew {
            if isPatient { read(key) } else { queue.async(qos: hurries ? .userInitiated : .utility, flags: .enforceQoS) { [weak self] in self?.read(key) } }
        }
        return lock.withLock {
            guard case .read(let pages) = states[key] else { return nil }
            states[key] = nil
            return pages
        }
    }

    /// Whether there is nothing to be read for `key` at all.
    func isMissing(_ key: Key) -> Bool { lock.withLock { if case .missing = states[key] { true } else { false } } }

    /// Lets go of what was read for anybody but these.
    func keep(_ keys: Set<Key>) {
        lock.withLock {
            states = states.filter { key, state in
                if case .read = state { return keys.contains(key) }
                return true
            }
        }
    }

    private func read(_ key: Key) {
        let sculpt = CastSculpt.of(key.mark)
        let colour = key.level >= CastSculpt.smallLevel ? sculpt?.smallPage()?.halved(key.level - CastSculpt.smallLevel) : sculpt?.largePage(halved: key.level)
        let facing = sculpt?.carving(halved: key.level)
        lock.withLock {
            guard case .asked = states[key] else { return }
            if let colour, let facing { states[key] = .read(Pages(colour: colour, facing: facing)) } else { states[key] = .missing }
        }
    }
}

/// The sculpted characters of both rooms as far as they are on the GPU. Everybody who is to be seen has a page there,
/// as fine as they are drawn, read behind everybody's back and sent over a little a frame; until it is whole they are
/// drawn from the one they had, or flat. It belongs to whoever draws.
final class ColosseumCast {
    /// One character as it can be drawn now.
    struct Page {
        let slot: Int
        let sculpt: CastSculpt
        var textures: (ColosseumTexture, ColosseumTexture, ColosseumTexture) { (.page(slot), .facing(slot), .frame) }
    }

    /// Who is to be seen, and how many pixels a unit of their box is.
    typealias Call = (mark: BrandMark, unit: Double)

    private struct Slot {
        let key: CastReader.Key
        let sculpt: CastSculpt
        /// What is still to be sent, each let go of with its last row.
        var waiting: [(texture: ColosseumTexture, page: CastPage)]
        var row = 0
        var used: Double
        var isWhole: Bool { waiting.isEmpty }
    }

    private let reader: CastReader
    private var slots: [Slot?] = Array(repeating: nil, count: ColosseumTexture.pages)
    private var called: [CastReader.Key] = []

    /// How much larger than it is a page may be drawn before a finer one is asked for.
    private static let stretch = 1.32
    /// How many times the coarsest page is half the large one: half the small one, for a window a button is as tall as.
    private static let coarsest = CastSculpt.smallLevel + 1
    /// How many bytes of picture go over in one frame, and in one with somebody waiting to see anything at all.
    private static let load = 1_600_000, rush = 8_000_000
    /// How long a page nobody is drawn from is kept, in seconds.
    private static let patience = 20.0

    init(isPatient: Bool = false) { reader = CastReader(isPatient: isPatient) }

    /// Whoever wears `crests` on `sheet`, the one at a shoulder as large as they are there.
    static func calls(_ crests: [AgentCrest?], on sheet: ColosseumFaceSheet) -> [Call] {
        let unit = Double(sheet.big) / ColosseumFaceSheet.room * ColosseumFaceSheet.hero / 24
        return crests.flatMap { crest -> [Call] in
            let hero = crest?.hero.map { ($0, unit) }, corner = crest?.corner.map { ($0, unit * ColosseumCasting.shoulder) }
            return [hero, corner].compactMap { $0 }
        }
    }

    /// The GPU lost everything.
    func lose() { slots = Array(repeating: nil, count: slots.count) }

    /// Whether there is a page of `mark` to stand it up from.
    func has(_ mark: BrandMark) -> Bool { slots.contains { $0.map { $0.isWhole && $0.key.mark == mark } ?? false } }

    /// The page `mark` is drawn from now, the finest there is; nil while there is none.
    func page(of mark: BrandMark) -> Page? {
        var best: Page?, level = Int.max
        for index in slots.indices {
            guard let slot = slots[index], slot.isWhole, slot.key.mark == mark, slot.key.level < level else { continue }
            best = Page(slot: index, sculpt: slot.sculpt)
            level = slot.key.level
        }
        return best
    }

    /// Whether everybody who was called for last has a page, or never will.
    var isReady: Bool { called.allSatisfy { key in reader.isMissing(key) || page(of: key.mark) != nil } }

    /// Whether nothing more is on its way.
    var isSettled: Bool { called.allSatisfy { key in reader.isMissing(key) || slots.contains { $0?.key.mark == key.mark && $0?.isWhole == true && ($0?.key.level ?? .max) <= key.level } } }

    /// How many pages have come so far, which is another as soon as somebody can be drawn finer.
    private(set) var turn = 0

    /// Sees to it that everybody in `calls` has a page as fine as they are drawn, and sends what is missing of them;
    /// a good deal at once where somebody `hurries`.
    func send(_ calls: [Call], into frame: inout ColosseumFrame, hurries: Bool, at time: Double) {
        called.removeAll(keepingCapacity: true)
        for call in calls where !calls.contains(where: { $0.mark == call.mark && $0.unit > call.unit }) {
            guard let sculpt = CastSculpt.of(call.mark) else { continue }
            let key = CastReader.Key(mark: call.mark, level: Self.level(unit: call.unit))
            called.append(key)
            if hold(key, at: time) { continue }
            guard let pages = reader.take(key, hurries: hurries), let free = room(at: time, into: &frame) else { continue }
            slots[free] = Slot(key: key, sculpt: sculpt, waiting: [(.page(free), pages.colour), (.facing(free), pages.facing)], used: time)
        }
        reader.keep(Set(called))
        send(into: &frame, most: reader.isPatient ? .max : (hurries ? Self.rush : Self.load))
        settle(at: time, into: &frame)
    }

    /// Whether a page that does for `key` is there or on its way: that one, or one a little finer.
    private func hold(_ key: CastReader.Key, at time: Double) -> Bool {
        var isHeld = false
        for index in slots.indices where slots[index]?.key.mark == key.mark {
            guard let level = slots[index]?.key.level else { continue }
            if level == key.level || level == key.level - 1 { isHeld = true }
            slots[index]?.used = time
        }
        return isHeld
    }

    /// A free place for a page: an empty one, or that of whoever has not been seen for longest.
    private func room(at time: Double, into frame: inout ColosseumFrame) -> Int? {
        if let empty = slots.firstIndex(where: { $0 == nil }) { return empty }
        let oldest = slots.indices.min { (slots[$0]?.used ?? 0) < (slots[$1]?.used ?? 0) }
        guard let oldest, let used = slots[oldest]?.used, used < time else { return nil }
        empty(oldest, into: &frame)
        return oldest
    }

    private func empty(_ index: Int, into frame: inout ColosseumFrame) {
        slots[index] = nil
        frame.drop([.page(index), .facing(index)])
    }

    private func send(into frame: inout ColosseumFrame, most: Int) {
        var left = most
        for index in slots.indices {
            while left > 0, let next = slots[index]?.waiting.first {
                let page = next.page, row = slots[index]?.row ?? 0, wide = page.width * 4
                let rows = min(page.height - row, max(1, left / wide)), ends = row + rows == page.height
                let all = ColosseumBytes(base: UnsafeRawPointer(page.pixels), count: page.count, keeper: page)
                frame.pictures.append(
                    ColosseumPicture(texture: next.texture, width: page.width, height: page.height, row: row, rows: rows, pixels: all.part(row * wide, rows * wide), ends: ends))
                slots[index]?.row = ends ? 0 : row + rows
                if ends { slots[index]?.waiting.removeFirst() }
                if slots[index]?.isWhole == true { turn += 1 }
                left -= rows * wide
            }
        }
    }

    /// Lets go of the page somebody had before the one that is whole now, and of those nobody has been drawn from for
    /// a while.
    private func settle(at time: Double, into frame: inout ColosseumFrame) {
        for index in slots.indices {
            guard let slot = slots[index] else { continue }
            let isPast = called.contains { key in
                key.mark == slot.key.mark && slot.key.level != key.level && slots.contains { $0?.key == key && $0?.isWhole == true }
            }
            if isPast || time - slot.used > Self.patience { empty(index, into: &frame) }
        }
    }

    /// The coarsest page that is not stretched when a unit of the box is `unit` pixels.
    private static func level(unit: Double) -> Int {
        max(0, min(coarsest, Int(log2(CastSculpt.fineness * stretch / max(0.01, unit)).rounded(.down))))
    }
}

/// Everybody who is sculpted as they stand at one instant, each in their cell of the faces' sheet: laid out for the GPU
/// to draw their colours in the left two thirds of a sheet, and the way their skin faces, half as large, in the right one.
struct ColosseumCasting {
    typealias Cell = (x: Int, y: Int, side: Int)

    /// The quads of the main characters and of the ones at their shoulders, by the page they are cut from.
    private var heroes: [[ColosseumQuad]] = Array(repeating: [], count: ColosseumTexture.pages)
    private var corners: [[ColosseumQuad]] = Array(repeating: [], count: ColosseumTexture.pages)
    /// What is cut out round everybody at a shoulder.
    private var holes: [ColosseumQuad] = []
    /// What flies round everybody.
    private var motes = ColosseumMotes()
    /// How much there is of everybody, by where their cell begins.
    private var shares: [SIMD2<Int32>: Float] = [:]
    private var net = SculptNet()
    private var size = SIMD2<Float>(1, 1)

    /// How much of the round cut out for it the character at a shoulder takes, as in every other face.
    private static let corner = 0.84
    /// How large the character at a shoulder is beside the one it stands by.
    static let shoulder = ColosseumOutliner.Corner.round * 2 * corner / 24

    /// How a program tells a layer of light from what a character is made of: what is under it is how bright its first
    /// corner is.
    private static let ember: Float = -1

    var isEmpty: Bool { shares.isEmpty }

    /// How wide the sheet for `sheet`'s cells is: their colours, and beside them the way they face in half the size.
    static func width(on sheet: ColosseumFaceSheet) -> Int { sheet.width / 2 * 3 }

    mutating func begin(on sheet: ColosseumFaceSheet) {
        for index in heroes.indices {
            heroes[index].removeAll(keepingCapacity: true)
            corners[index].removeAll(keepingCapacity: true)
        }
        holes.removeAll(keepingCapacity: true)
        motes.clear()
        shares.removeAll(keepingCapacity: true)
        size = SIMD2(Float(Self.width(on: sheet)), Float(sheet.height))
    }

    /// How much there is of whoever is sculpted in `cell`; nil where they are drawn flat.
    func share(in cell: Cell) -> Float? { shares[SIMD2(Int32(cell.x), Int32(cell.y))] }

    /// Stands a face in its cell, and answers which of its two characters it stood there.
    mutating func add(_ face: FaceFrame, in cell: Cell, map: ColosseumOutliner.Map, from cast: ColosseumCast) -> (hero: Bool, corner: Bool) {
        guard let pose = face.sculpt, let page = cast.page(of: pose.mark) else { return (false, false) }
        shares[SIMD2(Int32(cell.x), Int32(cell.y))] = Float(face.opacity * face.heroAlpha)
        Self.lay(pose, of: page, map: map, on: size, by: &net, into: &heroes[page.slot])
        guard face.cornerSculpt != nil else { return (true, false) }
        typealias Corner = ColosseumOutliner.Corner
        let round = Corner.round * map.sx, x = map.x + Corner.x * map.sx, y = map.y + Corner.y * map.sy
        holes.append(hole(x: x, y: y, round: round))
        guard let small = face.cornerSculpt, let other = cast.page(of: small.mark) else { return (true, false) }
        let unit = map.sx * Self.shoulder
        Self.lay(small, of: other, map: ColosseumOutliner.Map(sx: unit, sy: unit, x: x - 12 * unit, y: y - 12 * unit), on: size, by: &net, into: &corners[other.slot])
        return (true, true)
    }

    /// Has `spark` fly round somebody who was stood here; false for one that has to be drawn as an outline.
    mutating func add(_ spark: FaceSpark, map: ColosseumOutliner.Map, color: SIMD3<Float>, alpha: Float) -> Bool {
        if let round = spark.round { return motes.take(round, map: map, color: color, alpha: alpha, on: size) }
        return motes.take(spark.outline, map: map, color: color, alpha: alpha, on: size)
    }

    private static func lay(
        _ pose: SculptPose, of page: ColosseumCast.Page, map: ColosseumOutliner.Map, on size: SIMD2<Float>, by net: inout SculptNet, into quads: inout [ColosseumQuad]
    ) {
        pose.lay(page.sculpt, into: &net)
        let tall = Float(CastSculpt.tall) / Float(page.sculpt.height)
        let scale = SIMD2(Float(map.sx), Float(map.sy)) / size, shift = SIMD2(Float(map.x), Float(map.y)) / size
        for index in net.points.indices {
            net.points[index].x = net.points[index].x * scale.x + shift.x
            net.points[index].y = net.points[index].y * scale.y + shift.y
        }
        let light = MarkCharacter.of(pose.mark).light, tint = light.map { pose.glow.colour(of: $0.tint) }, burns: Float = light?.heart == nil ? 1 : 2
        for stretch in net.stretches {
            let ink = stretch.shines ? tint : SIMD3()
            guard let ink else { continue }
            for cell in net.cells[stretch.cells] {
                let a = net.points[Int(cell.0)], b = net.points[Int(cell.1)], c = net.points[Int(cell.2)], d = net.points[Int(cell.3)]
                quads.append(
                    ColosseumQuad(
                        rect: SIMD4(a.u, a.v * tall, d.u, d.v * tall), m: SIMD4(a.x, a.y, b.x, b.y), color: SIMD4(ink, stretch.shines ? burns : 0), a: SIMD4(c.x, c.y, d.x, d.y),
                        b: stretch.shines ? SIMD4(ember - a.light, b.light, c.light, d.light) : SIMD4()))
            }
        }
    }

    private func hole(x: Double, y: Double, round: Double) -> ColosseumQuad {
        let reach = round + 1
        let left = Float(x - reach) / size.x, right = Float(x + reach) / size.x, top = Float(y - reach) / size.y, foot = Float(y + reach) / size.y
        return ColosseumQuad(
            rect: SIMD4(0, 0, 1, 1), m: SIMD4(left, top, right, top), color: SIMD4(), a: SIMD4(left, foot, right, foot), b: SIMD4(1, Float((round - 0.5) / reach), 0, 0))
    }

    /// Writes the pass that draws them all.
    func write(into frame: inout ColosseumFrame) {
        let start = frame.batches.count
        for index in heroes.indices { put(heroes[index], .over, page: index, into: &frame) }
        put(holes, .cut, page: nil, into: &frame)
        for index in corners.indices { put(corners[index], .over, page: index, into: &frame) }
        put(motes.quads, .over, page: nil, into: &frame)
        frame.passes.append(ColosseumPass(.casting, clears: true, first: start, count: frame.batches.count - start))
    }

    /// Lays the same quads twice: for their colours, and for the way they face.
    private func put(_ quads: [ColosseumQuad], _ blend: ColosseumBatch.Blend, page: Int?, into frame: inout ColosseumFrame) {
        guard !quads.isEmpty else { return }
        let first = frame.quads.count
        frame.quads.append(contentsOf: quads)
        for program in [ColosseumProgram.cast, .carve] {
            frame.batches.append(
                ColosseumBatch(
                    program, blend, buffer: .frame, first: first, count: quads.count, textures: (page.map(ColosseumTexture.page) ?? .frame, page.map(ColosseumTexture.facing) ?? .frame, .frame)))
        }
    }
}

/// Draws the faces' two sheets, the sculpted and the flat, and leaves the flat one alone while there is nothing on it.
struct ColosseumStageHand {
    /// How many pages had come when the faces were drawn last.
    private(set) var turn = 0
    /// The size of the flat sheet while it holds nothing.
    private var bare: SIMD2<Int32>?

    mutating func draw(_ outliner: ColosseumOutliner, _ casting: ColosseumCasting, on sheet: ColosseumFaceSheet, turn: Int, into frame: inout ColosseumFrame) {
        self.turn = turn
        let size = SIMD2(Int32(sheet.width), Int32(sheet.height)), isBare = outliner.fills.isEmpty
        if !isBare || bare != size { outliner.write(into: &frame, filling: .faces) }
        bare = isBare ? size : nil
        if !casting.isEmpty { casting.write(into: &frame) }
    }
}

extension ColosseumOutliner {
    /// Writes the pass that fills what was outlined into `texture`.
    func write(into frame: inout ColosseumFrame, filling texture: ColosseumTexture) {
        let first = frame.fills.count, offset = Int32(frame.points.count)
        frame.points.append(contentsOf: points)
        frame.fills.append(contentsOf: fills)
        if offset > 0 { for index in first..<frame.fills.count { frame.fills[index].start += offset } }
        frame.passes.append(ColosseumPass(filling: texture, first: first, count: frame.fills.count - first))
    }
}
