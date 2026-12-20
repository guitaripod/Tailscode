import CoreText
import Metal
import UIKit

/// The device, the queue and the presenter the GPU writes text with, once for the whole app.
///
/// The device, the queue and the library are the process's one `NeuralMetalContext`, shared with
/// the presence orb and the head and warmed off the main thread at launch.
@MainActor
final class AuroraEngine {
    static let shared = AuroraEngine()

    let device: MTLDevice
    let presenter: AuroraPresenter

    private init?() {
        guard let context = NeuralMetalContext.shared,
            let ink = context.premultipliedPipeline(
                vertex: "aurora_ink_vertex", fragment: "aurora_ink_fragment", format: .bgra8Unorm),
            let pen = context.premultipliedPipeline(
                vertex: "aurora_pen_vertex", fragment: "aurora_pen_fragment", format: .bgra8Unorm)
        else { return nil }
        device = context.device
        let presenter = AuroraPresenter(queue: context.queue, ink: ink, pen: pen)
        self.presenter = presenter
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            presenter.goAway()
        }
        _ = center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            presenter.comeBack()
        }
    }
}

/// Every glyph the GPU has drawn, rasterised once by Core Text into one texture and kept.
///
/// A glyph is kept at four horizontal offsets, a quarter of a pixel apart, because the text system
/// places glyphs at fractions of a pixel and a bitmap drawn at the wrong fraction is a letter a
/// quarter pixel off its neighbours. Vertically a glyph rests on a whole pixel. Each bitmap carries
/// a blank pixel on every side, so sampling at a bitmap's edge never reads its neighbour.
///
/// Coverage glyphs go into a single-channel texture and are painted in the text's own colour by the
/// shader; colour glyphs, emoji above all, keep their own colours in a second texture. When the
/// texture is full everything in it is dropped and the scenes that used it read their glyphs again,
/// which `generation` tells them.
@MainActor
final class AuroraAtlas {
    static let shared: AuroraAtlas? = AuroraEngine.shared.flatMap { AuroraAtlas(device: $0.device) }

    struct Entry {
        let texel: SIMD2<Float>
        let size: SIMD2<Float>
        let left: Float
        let top: Float
        let colour: Bool

        var isBlank: Bool { size.x == 0 || size.y == 0 }
        static let blank = Entry(texel: .zero, size: .zero, left: 0, top: 0, colour: false)
    }

    private struct FontKey: Hashable {
        let name: String
        let size: CGFloat
        let skew: Int
        let scale: CGFloat
    }

    static let bins = 4
    private static let largestGlyph = 384

    private let device: MTLDevice
    private(set) var generation = 0
    private(set) var mono: MTLTexture
    private(set) var colour: MTLTexture
    private var monoShelves: AuroraShelves
    private var colourShelves: AuroraShelves
    private var fontIDs: [FontKey: UInt16] = [:]
    private var fonts: [(font: CTFont, skew: CGFloat, scale: CGFloat, colour: Bool)] = []
    private var entries: [UInt64: Entry] = [:]
    private var pictures: [String: Entry] = [:]
    private var monoScratch: CGContext?
    private var colourScratch: CGContext?

    private init?(device: MTLDevice) {
        self.device = device
        guard let mono = Self.texture(device, format: .r8Unorm, side: 2048),
            let colour = Self.texture(device, format: .bgra8Unorm, side: 1024)
        else { return nil }
        self.mono = mono
        self.colour = colour
        monoShelves = AuroraShelves(width: 2048, height: 2048)
        colourShelves = AuroraShelves(width: 1024, height: 1024)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.relieve() }
        }
    }

    private static func texture(_ device: MTLDevice, format: MTLPixelFormat, side: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: side, height: side, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        return device.makeTexture(descriptor: descriptor)
    }

    /// The small number a font is known by in this atlas, for one size, slant and screen scale.
    func fontID(_ font: CTFont, skew: CGFloat, scale: CGFloat) -> UInt16 {
        let key = FontKey(
            name: CTFontCopyPostScriptName(font) as String, size: CTFontGetSize(font),
            skew: Int((skew * 1000).rounded()), scale: scale)
        if let known = fontIDs[key] { return known }
        let id = UInt16(truncatingIfNeeded: fonts.count)
        let colour = CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs)
        fonts.append((font, skew, scale, colour))
        fontIDs[key] = id
        return id
    }

    /// The bitmap for a glyph at a quarter-pixel offset, rasterised the first time it is asked for.
    /// Nil only when the texture is full, which the caller answers by starting again.
    func entry(font: UInt16, glyph: CGGlyph, bin: Int) -> Entry? {
        let made = fonts[Int(font)]
        let offset = made.colour ? 0 : bin
        let key = UInt64(font) << 24 | UInt64(glyph) << 8 | UInt64(offset)
        if let known = entries[key] { return known }
        guard let drawn = rasterise(made, glyph: glyph, bin: offset) else { return nil }
        entries[key] = drawn
        return drawn
    }

    /// Drops every bitmap. A scene that finds the generation moved reads its glyphs again; the mono
    /// texture grows once, the first time it fills, because a phone that filled it once is reading
    /// a script with more glyphs than a page of Latin.
    func reset(growing: Bool) {
        entries.removeAll()
        pictures.removeAll()
        generation += 1
        if growing, mono.width < 4096, let bigger = Self.texture(device, format: .r8Unorm, side: 4096) {
            mono = bigger
            monoShelves = AuroraShelves(width: 4096, height: 4096)
        } else {
            monoShelves = AuroraShelves(width: mono.width, height: mono.height)
        }
        colourShelves = AuroraShelves(width: colour.width, height: colour.height)
    }

    private func relieve() {
        guard !entries.isEmpty || !pictures.isEmpty else { return }
        if mono.width > 2048, let smaller = Self.texture(device, format: .r8Unorm, side: 2048) {
            mono = smaller
        }
        monoScratch = nil
        colourScratch = nil
        reset(growing: false)
    }

    private func rasterise(
        _ made: (font: CTFont, skew: CGFloat, scale: CGFloat, colour: Bool), glyph: CGGlyph, bin: Int
    ) -> Entry? {
        var glyph = glyph
        var bounds = CGRect.zero
        let matrix = CGAffineTransform(a: 1, b: 0, c: made.skew, d: 1, tx: 0, ty: 0)
        CTFontGetBoundingRectsForGlyphs(made.font, .horizontal, &glyph, &bounds, 1)
        bounds = bounds.applying(matrix)
        guard bounds.width > 0, bounds.height > 0 else { return .blank }
        let scale = made.scale
        let offset = CGFloat(bin) / CGFloat(Self.bins)
        let left = Int((bounds.minX * scale + offset).rounded(.down)) - 1
        let right = Int((bounds.maxX * scale + offset).rounded(.up)) + 1
        let bottom = Int((bounds.minY * scale).rounded(.down)) - 1
        let top = Int((bounds.maxY * scale).rounded(.up)) + 1
        let width = right - left
        let height = top - bottom
        guard width <= Self.largestGlyph, height <= Self.largestGlyph else { return .blank }
        guard let context = scratch(colour: made.colour) else { return .blank }
        let side = CGFloat(Self.largestGlyph)
        context.clear(CGRect(x: 0, y: side - CGFloat(height), width: CGFloat(width), height: CGFloat(height)))
        context.saveGState()
        context.translateBy(x: offset - CGFloat(left), y: side - CGFloat(height) - CGFloat(bottom))
        context.scaleBy(x: scale, y: scale)
        context.textMatrix = matrix
        var origin = CGPoint.zero
        CTFontDrawGlyphs(made.font, &glyph, &origin, 1, context)
        context.restoreGState()

        var shelves = made.colour ? colourShelves : monoShelves
        guard let spot = shelves.place(width: width, height: height) else { return nil }
        if made.colour { colourShelves = shelves } else { monoShelves = shelves }
        guard let data = context.data else { return .blank }
        let texture = made.colour ? colour : mono
        texture.replace(
            region: MTLRegionMake2D(spot.x, spot.y, width, height), mipmapLevel: 0, withBytes: data,
            bytesPerRow: context.bytesPerRow)
        return Entry(
            texel: SIMD2(Float(spot.x), Float(spot.y)), size: SIMD2(Float(width), Float(height)),
            left: Float(left), top: Float(top), colour: made.colour)
    }

    /// The bitmap for a picture at the size it is shown, drawn into the colour texture the first time
    /// it is asked for with a blank pixel on every side, like a glyph's. Nil only when the texture is
    /// full, which the caller answers by starting again.
    func picture(_ picture: AuroraPicture) -> Entry? {
        if let known = pictures[picture.key] { return known }
        let width = picture.width + 2
        let height = picture.height + 2
        guard width <= Self.largestGlyph, height <= Self.largestGlyph, let context = scratch(colour: true) else {
            return .blank
        }
        let side = CGFloat(Self.largestGlyph)
        context.clear(CGRect(x: 0, y: side - CGFloat(height), width: CGFloat(width), height: CGFloat(height)))
        context.saveGState()
        context.translateBy(x: 1, y: side - 1)
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        picture.traits.performAsCurrent {
            picture.image.draw(in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        }
        UIGraphicsPopContext()
        context.restoreGState()
        guard let spot = colourShelves.place(width: width, height: height) else { return nil }
        guard let data = context.data else { return .blank }
        colour.replace(
            region: MTLRegionMake2D(spot.x, spot.y, width, height), mipmapLevel: 0, withBytes: data,
            bytesPerRow: context.bytesPerRow)
        let entry = Entry(
            texel: SIMD2(Float(spot.x), Float(spot.y)), size: SIMD2(Float(width), Float(height)), left: 0, top: 0,
            colour: true)
        pictures[picture.key] = entry
        return entry
    }

    /// One bitmap context the size of the largest glyph, kept and drawn into at its top-left corner
    /// for every glyph, so a glyph costs a clear and a draw rather than a context of its own.
    private func scratch(colour: Bool) -> CGContext? {
        if colour, let colourScratch { return colourScratch }
        if !colour, let monoScratch { return monoScratch }
        let side = Self.largestGlyph
        let made: CGContext?
        if colour {
            made = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        } else {
            made = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            made?.setFillColor(gray: 1, alpha: 1)
        }
        made?.setShouldAntialias(true)
        made?.setAllowsAntialiasing(true)
        made?.setShouldSmoothFonts(false)
        made?.setAllowsFontSubpixelPositioning(true)
        made?.setShouldSubpixelPositionFonts(true)
        made?.setShouldSubpixelQuantizeFonts(false)
        if colour { colourScratch = made } else { monoScratch = made }
        return made
    }
}

/// Rows of bitmaps of one height bucket each, filled left to right: the simplest packing that
/// wastes little on text, whose glyphs come in a handful of heights.
struct AuroraShelves {
    let width: Int
    let height: Int
    private var shelves: [(y: Int, height: Int, x: Int)] = []
    private var top = 0

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    mutating func place(width wanted: Int, height tall: Int) -> (x: Int, y: Int)? {
        let bucket = (tall + 3) & ~3
        for index in shelves.indices
        where shelves[index].height == bucket && shelves[index].x + wanted <= width {
            let x = shelves[index].x
            shelves[index].x += wanted + 1
            return (x, shelves[index].y)
        }
        guard wanted <= width, top + bucket <= height else { return nil }
        shelves.append((top, bucket, wanted + 1))
        defer { top += bucket + 1 }
        return (0, top)
    }
}
