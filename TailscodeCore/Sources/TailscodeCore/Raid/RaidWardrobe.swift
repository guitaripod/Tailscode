import Foundation

/// Reads bosses and the army off the shelf on a thread of its own, and keeps each only until whoever asked for it
/// has it: once a GPU holds them there is nothing left to keep them for.
final class RaidWardrobe: @unchecked Sendable {
    private struct Box {
        var models: [RaidBoss: RaidModel] = [:]
        var asked: Set<RaidBoss> = []
        /// The ones that cannot be read, which nobody asks for again.
        var missing: Set<RaidBoss> = []
        var army = Army.unread
    }

    private enum Army {
        case unread, asked, missing
        case read(RaidPictures.Sheet)
    }

    private let lock = NSLock()
    private var box = Box()
    private let queue = DispatchQueue(label: "raid.wardrobe", qos: .utility, attributes: .concurrent)
    /// Whether one that is asked for is read at once by whoever asks, for a picture made with nobody waiting.
    let isPatient: Bool
    private let shelf: @Sendable (RaidBoss, _ isSmall: Bool) -> RaidModel?

    init(isPatient: Bool = false, shelf: @escaping @Sendable (RaidBoss, _ isSmall: Bool) -> RaidModel? = { RaidModel.read($0.rawValue, isSmall: $1) }) {
        self.isPatient = isPatient
        self.shelf = shelf
    }

    /// The bosses whose art is there to be read at all.
    static func present() -> [RaidBoss] { RaidBoss.allCases.filter { RaidArt.bytes("boss/\($0.rawValue).rbm") != nil } }

    /// `boss` if it has been read, and its being read if it has not, smaller where nobody would see the difference and
    /// at once where somebody `hurries`: the next one is read while the last still falls, the first with a person waiting.
    func model(_ boss: RaidBoss, isSmall: Bool = false, hurries: Bool = false) -> RaidModel? {
        let (known, asks) = lock.withLock { () -> (RaidModel?, Bool) in
            if let model = box.models[boss] { return (model, false) }
            guard !box.missing.contains(boss) else { return (nil, false) }
            return (nil, box.asked.insert(boss).inserted)
        }
        guard known == nil, asks else { return known }
        guard isPatient else {
            queue.async(qos: hurries ? .userInitiated : .utility, flags: .enforceQoS) { [weak self] in self?.read(boss, isSmall) }
            return nil
        }
        read(boss, isSmall)
        return lock.withLock { box.models[boss] }
    }

    func isMissing(_ boss: RaidBoss) -> Bool { lock.withLock { box.missing.contains(boss) } }

    /// The soldiers' pictures if they have been read, which are then the asker's alone, and their being read if they
    /// have not.
    func army() -> RaidPictures.Sheet? {
        let (known, asks) = lock.withLock { () -> (RaidPictures.Sheet?, Bool) in
            switch box.army {
            case .read(let sheet):
                box.army = .unread
                return (sheet, false)
            case .unread:
                box.army = .asked
                return (nil, true)
            case .asked, .missing: return (nil, false)
            }
        }
        guard asks else { return known }
        guard isPatient else {
            queue.async(qos: .userInitiated, flags: .enforceQoS) { [weak self] in self?.muster() }
            return nil
        }
        muster()
        return army()
    }

    /// Whether there is no army to be read at all.
    var hasNoArmy: Bool { lock.withLock { if case .missing = box.army { true } else { false } } }

    private func muster() {
        let sheet = RaidPictures.read("army/troops.jpg", alpha: "army/troops.alpha.jpg")
        lock.withLock {
            guard case .asked = box.army else { return }
            box.army = sheet.map { .read($0) } ?? .missing
        }
    }

    private func read(_ boss: RaidBoss, _ isSmall: Bool) {
        let model = shelf(boss, isSmall)
        lock.withLock {
            guard box.asked.remove(boss) != nil else { return }
            if let model { box.models[boss] = model } else { box.missing.insert(boss) }
        }
    }

    /// Lets go of every one but these.
    func keep(_ bosses: Set<RaidBoss>) {
        lock.withLock { box.models = box.models.filter { bosses.contains($0.key) } }
    }

    /// Nobody looks into the raid any more: lets go of everything, and of what is still being read when it comes.
    func clear() {
        lock.withLock {
            box.models = [:]
            box.asked = []
            if case .missing = box.army { return }
            box.army = .unread
        }
    }
}

/// One boss on its way to the GPU and there: its skin at once, its pictures a few rows a frame.
struct RaidDressing: Sendable {
    let boss: RaidBoss
    let rig: RaidRig
    private let sheets: [(texture: ColosseumTexture, width: Int, height: Int)]
    /// What is still to be sent of its pictures; each is let go of with its last row.
    private var pixels: [ColosseumBytes]
    private var sheet = 0
    private var row = 0
    private var hasMold = false

    /// How many bytes of picture go over in one frame.
    static let load = 1_600_000

    init(_ model: RaidModel, boss: RaidBoss) {
        self.boss = boss
        rig = RaidRig(model.figure)
        let to: [ColosseumTexture] = [.coat, .carving, .stuff], all = [model.coat, model.carving, model.stuff]
        sheets = zip(to, all).map { ($0, $1.width, $1.height) }
        pixels = all.map(\.pixels)
    }

    var isWhole: Bool { hasMold && sheet >= sheets.count }
    var textures: (ColosseumTexture, ColosseumTexture, ColosseumTexture) { (sheets[0].texture, sheets[1].texture, sheets[2].texture) }

    /// How large each of its pictures is.
    var sizes: [(ColosseumTexture, (Int, Int))] { sheets.map { ($0.texture, ($0.width, $0.height)) } }

    /// Sends the next of it, as much as a frame has time for and twice that while there is no fight to disturb; all of it
    /// when nobody waits.
    mutating func send(into frame: inout ColosseumFrame, all: Bool, hurries: Bool) {
        if !hasMold {
            frame.molds.append(ColosseumMold(slot: 0, corners: rig.figure.corners, triangles: rig.figure.triangles))
            hasMold = true
        }
        var left = all ? Int.max : Self.load * (hurries ? 2 : 1)
        while sheet < sheets.count, left > 0 {
            let one = sheets[sheet], stride = one.width * 4
            let rows = min(one.height - row, all ? one.height : max(1, left / stride))
            let ends = row + rows >= one.height
            frame.pictures.append(
                ColosseumPicture(
                    texture: one.texture, width: one.width, height: one.height, row: row, rows: rows, pixels: pixels[0].part(row * stride, rows * stride), ends: ends))
            left -= rows * stride
            row = ends ? 0 : row + rows
            guard ends else { continue }
            sheet += 1
            pixels.removeFirst()
        }
    }
}
