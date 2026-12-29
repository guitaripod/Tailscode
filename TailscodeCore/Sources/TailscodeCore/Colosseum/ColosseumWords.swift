import Foundation

/// A colour as words and fixtures wear it, eight bits a channel, straight.
public struct ColosseumInk: Sendable, Hashable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: UInt8

    public init(_ ink: WallInk, alpha: Double = 1) {
        func byte(_ x: Double) -> UInt8 { UInt8(min(255, max(0, (x * 255).rounded()))) }
        red = byte(ink.red)
        green = byte(ink.green)
        blue = byte(ink.blue)
        self.alpha = byte(alpha)
    }

    func faded(_ share: Double) -> ColosseumInk {
        var out = self
        out.alpha = UInt8(min(255, max(0, (Double(alpha) * share).rounded())))
        return out
    }

    /// The colour as a shader takes it, straight, `0...1`.
    var four: SIMD4<Float> { SIMD4(Float(red), Float(green), Float(blue), Float(alpha)) / 255 }
}

/// Words in one ink and one cut of a face.
public struct ColosseumRun: Sendable, Hashable {
    public enum Weight: UInt8, Sendable { case regular, medium, semibold, heavy }

    public var text: String
    public var ink: ColosseumInk
    public var weight: Weight
    public var mono: Bool

    public init(_ text: String, _ ink: ColosseumInk, _ weight: Weight = .regular, mono: Bool = false) {
        self.text = text
        self.ink = ink
        self.weight = weight
        self.mono = mono
    }
}

/// One inscription: runs set at a size in points and wrapped in a width, cut with an ellipsis past
/// its last line. Two that are equal are one picture, drawn once.
public struct ColosseumLine: Sendable, Hashable {
    public enum Alignment: UInt8, Sendable { case leading, center, trailing }

    public var runs: [ColosseumRun]
    public var size: Double
    public var width: Double
    public var lines: Int
    public var alignment: Alignment
    /// Extra room between letters, in points.
    public var tracking: Double
    /// A dark edge round every letter, for words that stand over the fight.
    public var edged: Bool

    public init(
        _ runs: [ColosseumRun], size: Double, width: Double, lines: Int = 1, alignment: Alignment = .leading,
        tracking: Double = 0, edged: Bool = false
    ) {
        self.runs = runs
        self.size = (size * 4).rounded() / 4
        self.width = width.rounded(.down)
        self.lines = lines
        self.alignment = alignment
        self.tracking = tracking
        self.edged = edged
    }

    public var text: String { runs.map(\.text).joined() }

    /// The line without the room it was given, which makes no difference to words that fit in one row.
    fileprivate var bare: ColosseumLine {
        var out = self
        out.width = 0
        out.lines = min(lines, 2)
        out.alignment = .leading
        return out
    }
}

/// What a line takes, in points.
public struct ColosseumMeasure: Sendable, Equatable {
    public var width: Double
    public var height: Double
    public var lines: Int
    /// Whether it had to be cut to fit.
    public var cut: Bool

    public init(width: Double, height: Double, lines: Int, cut: Bool) {
        self.width = width
        self.height = height
        self.lines = lines
        self.cut = cut
    }

    /// Whether the words stand whole in one row.
    fileprivate var isRow: Bool { lines == 1 && !cut }
}

/// Whoever sets type on a machine: Pango on Linux, Core Text on Apple's. Asked on one thread that is
/// neither the interface's nor the one that draws.
public protocol ColosseumScribe: AnyObject, Sendable {
    func measure(_ line: ColosseumLine) -> ColosseumMeasure
    /// The line as premultiplied RGBA, `width * height * 4` bytes, `scale` pixels a point, its top
    /// left corner at (`pad`, `pad`) pixels.
    func draw(_ line: ColosseumLine, width: Int, height: Int, scale: Double, pad: Int) -> [UInt8]
}

/// A patch of a texture to be replaced with new pixels.
public struct ColosseumPatch: Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var pixels: [UInt8]
}

/// Where a line's picture lies on the sheet, in pixels, and what the line measured.
public struct ColosseumRegion: Sendable, Equatable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int
    public var measure: ColosseumMeasure
}

/// Every line that is up, drawn once and packed on one sheet. When it is full the lines nobody has asked for the longest
/// go first, and one that has no room even then says so: a sheet begins half as high as it may ever have to be, since
/// few screens fill more, and gives way to a whole one the first time that is not enough.
final class ColosseumSheet {
    static let pad = 2

    let width: Int
    let height: Int
    private let scribe: any ColosseumScribe
    private let scale: Double
    private var shelves: ColosseumShelves
    private var regions: [ColosseumLine: (region: ColosseumRegion, used: Double)] = [:]
    /// What each line takes; one that fits in a row is known by itself, whatever room it was given.
    private var measures: [ColosseumLine: (measure: ColosseumMeasure, used: Double)] = [:]
    private(set) var patches: [ColosseumPatch] = []
    /// How long a line stays on the sheet after it was last asked for, so one still fading out is
    /// never drawn over.
    static let keeps = 3.0
    private static let measuresKept = 1200

    /// Whether a line went without a place on it that it would have had on a whole one.
    private(set) var isShort = false

    init(scribe: any ColosseumScribe, screen: ColosseumScreen, isWhole: Bool = false) {
        self.scribe = scribe
        scale = screen.scale
        let size = Self.size(for: screen)
        width = size.width
        height = isWhole ? size.height : Self.half(size.height)
        shelves = ColosseumShelves(width: width, height: height)
    }

    /// A small window writes next to nothing, and a strip nothing at all.
    private static func size(for screen: ColosseumScreen) -> (width: Int, height: Int) {
        guard !screen.isGlimpse else { return screen.isStrip ? (32, 32) : (768, 512) }
        let pixels = Double(screen.pixelWidth) * Double(screen.pixelHeight)
        return (pixels > 1_600_000 ? 2048 : 1536, pixels > 6_500_000 ? 4096 : (pixels > 3_000_000 ? 3072 : 2048))
    }

    /// How high a sheet begins that may have to be `height` high. A small window's is never larger than it has to be.
    private static func half(_ height: Int) -> Int { height > 1024 ? height / 2 : height }

    /// Whether it is as large as `screen` needs one to be, and drawn for its pixels.
    func suits(_ screen: ColosseumScreen) -> Bool {
        let size = Self.size(for: screen)
        return scale == screen.scale && size.width == width && (height == size.height || height == Self.half(size.height))
    }

    /// Nothing that was up is up any longer: any line not asked for again may give way at once.
    func wipe() {
        for line in regions.keys { regions[line]?.used -= Self.keeps }
    }

    func measure(_ line: ColosseumLine, at time: Double) -> ColosseumMeasure {
        let bare = line.bare
        if let kept = measures[bare], kept.measure.width <= line.width {
            measures[bare]?.used = time
            return kept.measure
        }
        if let kept = measures[line] {
            measures[line]?.used = time
            return kept.measure
        }
        let made = scribe.measure(line)
        if measures.count >= Self.measuresKept {
            let old = measures.sorted { $0.value.used < $1.value.used }.prefix(measures.count / 3)
            for entry in old { measures[entry.key] = nil }
        }
        measures[made.isRow ? bare : line] = (made, time)
        return made
    }

    /// The line's place on the sheet, drawing it there first when it is new; nil when even an empty
    /// sheet has no room for it.
    func region(_ line: ColosseumLine, at time: Double) -> ColosseumRegion? {
        let measure = measure(line, at: time), key = measure.isRow ? line.bare : line
        if let kept = regions[key] {
            regions[key]?.used = time
            return kept.region
        }
        let wide = Int((measure.width * scale).rounded(.up)) + Self.pad * 2
        let high = Int((measure.height * scale).rounded(.up)) + Self.pad * 2
        guard wide > Self.pad * 2, high > Self.pad * 2, wide <= width else { return nil }
        guard high <= height, let spot = shelves.spot(wide, high) ?? cleared(wide, high, at: time) else {
            isShort = true
            return nil
        }
        let pixels = scribe.draw(line, width: wide, height: high, scale: scale, pad: Self.pad)
        guard pixels.count == wide * high * 4 else { return nil }
        patches.append(ColosseumPatch(x: spot.x, y: spot.y, width: wide, height: high, pixels: pixels))
        let region = ColosseumRegion(x: spot.x, y: spot.y, width: wide, height: high, measure: measure)
        regions[key] = (region, time)
        return region
    }

    func takePatches() -> [ColosseumPatch] {
        defer { patches = [] }
        return patches
    }

    /// Room made by dropping what has gone unasked for, the longest first.
    private func cleared(_ wide: Int, _ high: Int, at time: Double) -> (x: Int, y: Int)? {
        let old = regions.filter { time - $0.value.used > Self.keeps }.sorted { $0.value.used < $1.value.used }
        for (line, kept) in old {
            regions[line] = nil
            shelves.release(x: kept.region.x, y: kept.region.y)
            if let spot = shelves.spot(wide, high) { return spot }
        }
        return nil
    }
}
