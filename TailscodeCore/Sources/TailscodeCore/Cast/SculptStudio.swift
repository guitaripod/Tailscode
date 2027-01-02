import CPicture
import Foundation

/// A sculpted character drawn once: its pixels, blue first and each weighed by how much it covers, as Cairo and
/// Core Graphics lay them fastest, and where its upper left corner goes among the pixels of the place it was
/// drawn for.
public struct SculptPicture: Sendable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int
    public var pixels: Data
}

/// Draws sculpted characters without a GPU, for the faces in lists and chats and for icons: it keeps the pages
/// they are cut from at the sizes they are drawn, the ones looked at last, and reads the large ones behind
/// everybody's back. A character whose large page has not come yet is drawn from its small one, which is there
/// at once.
public final class SculptStudio: @unchecked Sendable {
    public static let shared = SculptStudio()

    /// Posted on a thread of its own when a large page has come: what was drawn from a small one can be drawn
    /// finer now.
    public static let didRead = Notification.Name("tailscode.sculpt.did-read")

    /// The least pixels a character's box is across for its sculpture to be drawn: below it a shape in one ink
    /// says more than a picture does.
    public static let leastPixels = 16.0

    /// Which page: whose, and how many times it is half the large one.
    private struct Key: Hashable {
        var mark: BrandMark
        var level: Int
    }

    private struct Kept {
        var page: CastPage
        var used: UInt64
    }

    private let lock = NSLock()
    private var pages: [Key: Kept] = [:]
    private var asked: Set<Key> = []
    private var clock: UInt64 = 0
    private var weight = 0
    private let queue = DispatchQueue(label: "sculpt.studio", qos: .utility)

    /// The most memory the pages may take together.
    private static let most = 24_000_000
    /// The level the small page is, below which every one is made from it.
    private static let small = CastSculpt.smallLevel
    private static let least = 5
    /// How much larger than it is a page may be drawn before a finer one is asked for.
    private static let stretch = 1.32

    /// Whether `mark` drawn in a box `pixels` across is drawn as a sculpture.
    public static func shows(_ mark: BrandMark, pixels: Double) -> Bool { pixels >= leastPixels && CastSculpt.of(mark) != nil }

    /// Lets go of every page, for a phone that is short of memory.
    public func clear() {
        lock.withLock {
            pages = [:]
            weight = 0
        }
    }

    /// `pose` drawn with a unit of the box `unit` pixels large and the box's corner at `x`, `y`, no more of it than
    /// stands within `room` units round the box, all of it turned toward `flash`; nil where the character is too
    /// small or was never sculpted, and the flat shapes are drawn.
    public func picture(_ pose: SculptPose, unit: Double, x: Double, y: Double, room: Double = 12, flash: FaceFlash? = nil) -> SculptPicture? {
        guard unit * 24 >= Self.leastPixels, let sculpt = CastSculpt.of(pose.mark), let page = page(of: sculpt, unit: unit)?.page else { return nil }
        let net = pose.net(of: sculpt)
        var low = SIMD2<Float>(repeating: .infinity), high = SIMD2<Float>(repeating: -.infinity)
        let wide = Float(page.width), tall = Float(page.height) * Float(CastSculpt.tall) / Float(sculpt.height)
        var corners = net.points.map { point in
            let at = SIMD2(point.x * Float(unit) + Float(x), point.y * Float(unit) + Float(y))
            low = SIMD2(min(low.x, at.x), min(low.y, at.y))
            high = SIMD2(max(high.x, at.x), max(high.y, at.y))
            return TailscodeSculptCorner(x: at.x, y: at.y, u: point.u * wide, v: point.v * tall, light: point.light / SculptGlow.most)
        }
        let around = Float(room * unit), box = Float(24 * unit)
        let left = Int(max(low.x, Float(x) - around).rounded(.down)), top = Int(max(low.y, Float(y) - around).rounded(.down))
        let right = Int(min(high.x, Float(x) + box + around).rounded(.up)), bottom = Int(min(high.y, Float(y) + box + around).rounded(.up))
        guard low.x.isFinite, right > left, bottom > top else { return nil }
        for index in corners.indices {
            corners[index].x -= Float(left)
            corners[index].y -= Float(top)
        }
        let width = right - left, height = bottom - top
        let ramp = MarkCharacter.of(pose.mark).light.map { pose.glow.ramp(of: $0, pixels: unit * 24) }
        var pixels = Data(count: width * height * 4)
        pixels.withUnsafeMutableBytes { raw in
            let to = raw.bindMemory(to: UInt8.self).baseAddress
            net.cells.withUnsafeBytes { bytes in
                guard let cells = bytes.bindMemory(to: (UInt16, UInt16, UInt16, UInt16).self).baseAddress else { return }
                for stretch in net.stretches where !stretch.shines || ramp != nil {
                    tailscode_sculpt_lay(
                        to, Int32(width), Int32(height), page.pixels, Int32(page.width), Int32(page.height), corners, cells + stretch.cells.lowerBound,
                        stretch.cells.count, stretch.shines ? ramp : nil)
                }
            }
            if let flash, flash.alpha > 0.005 {
                let byte = { (value: Double) in UInt8(max(0, min(255, (value * 255).rounded()))) }
                let color = [byte(flash.color.blue), byte(flash.color.green), byte(flash.color.red)]
                tailscode_sculpt_light(to, width * height, color, Int32((min(1, flash.alpha) * 256).rounded()))
            }
        }
        return SculptPicture(x: left, y: top, width: width, height: height, pixels: pixels)
    }

    /// `mark` at rest in a square `side` pixels across, for an icon.
    public func icon(_ mark: BrandMark, side: Double) -> SculptPicture? {
        picture(.rest(mark), unit: side / 24, x: 0, y: 0, room: 1.5)
    }

    /// Whether an icon drawn `side` pixels across now is as fine as it gets, so that it may be kept.
    public func isFine(_ mark: BrandMark, side: Double) -> Bool {
        let level = Self.level(unit: side / 24)
        return level >= Self.small || lock.withLock { pages[Key(mark: mark, level: level)] != nil }
    }

    /// Reads what an icon `side` pixels across needs and waits for it, so that one drawn right after is as fine as it
    /// gets: for a picture painted once, away from the main thread.
    public func prepare(_ mark: BrandMark, side: Double) {
        guard !isFine(mark, side: side), let sculpt = CastSculpt.of(mark) else { return }
        fetch(sculpt, Key(mark: mark, level: Self.level(unit: side / 24)))
    }

    /// The coarsest page that is not stretched when a unit of the box is `unit` pixels.
    private static func level(unit: Double) -> Int {
        max(0, min(least, Int(log2(CastSculpt.fineness * stretch / max(0.01, unit)).rounded(.down))))
    }

    /// The page a GPU cuts `sculpt` from with a unit of the box `unit` pixels large, as fine as there is one by now.
    func sheetPage(of sculpt: CastSculpt, unit: Double) -> FaceSheetPage? {
        page(of: sculpt, unit: unit).map { FaceSheetPage(key: .init(mark: sculpt.mark, level: $0.level), page: $0.page) }
    }

    /// The page to draw from, and the asking for a finer one where this is not it.
    private func page(of sculpt: CastSculpt, unit: Double) -> (page: CastPage, level: Int)? {
        let level = Self.level(unit: unit), key = Key(mark: sculpt.mark, level: level)
        if let page = known(key) { return (page, level) }
        if level < Self.small {
            if lock.withLock({ asked.insert(key).inserted }) { queue.async { [weak self] in self?.fetch(sculpt, key) } }
            return (known(Key(mark: sculpt.mark, level: Self.small)) ?? made(sculpt, level: Self.small)).map { ($0, Self.small) }
        }
        return made(sculpt, level: level).map { ($0, level) }
    }

    private func known(_ key: Key) -> CastPage? {
        lock.withLock {
            guard let page = pages[key]?.page else { return nil }
            clock += 1
            pages[key]?.used = clock
            return page
        }
    }

    private func made(_ sculpt: CastSculpt, level: Int) -> CastPage? {
        guard let page = sculpt.smallPage()?.weighed().halved(level - Self.small) else { return nil }
        keep(page, for: Key(mark: sculpt.mark, level: level))
        return page
    }

    private func fetch(_ sculpt: CastSculpt, _ key: Key) {
        guard let page = sculpt.largePage(halved: key.level)?.weighed() else { return }
        keep(page, for: key)
        lock.withLock { _ = asked.remove(key) }
        NotificationCenter.default.post(name: Self.didRead, object: nil)
    }

    /// Keeps a page and lets go of the ones looked at longest ago past what may be kept.
    private func keep(_ page: CastPage, for key: Key) {
        lock.withLock {
            clock += 1
            if let old = pages.updateValue(Kept(page: page, used: clock), forKey: key) { weight -= old.page.count }
            weight += page.count
            while weight > Self.most, pages.count > 1, let oldest = pages.min(by: { $0.value.used < $1.value.used }) {
                pages[oldest.key] = nil
                weight -= oldest.value.page.count
            }
        }
    }
}
