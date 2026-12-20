import CoreText
import UIKit

/// One glyph as the text system placed it: its pen position and baseline in the canvas's pixels,
/// how far its pen moves, how tall its line is, which character it draws and in what colour.
struct AuroraRecord {
    var pen: Float
    var baseline: Float
    var advance: Float
    var ascent: Float
    var descent: Float
    var index: Int32
    var font: UInt16
    var glyph: CGGlyph
    var colour: UInt32
}

/// A glyph or a fill as the shader reads it. The layout matches `AuroraInkGlyph`.
struct AuroraInstance {
    var origin: SIMD2<Float>
    var size: SIMD2<Float>
    var texel: SIMD2<Float>
    var index: Float
    var line: Float
    var colour: UInt32
    var flags: UInt32

    static let colourGlyph: UInt32 = 1
    static let solidFill: UInt32 = 2
}

/// A picture that sits in a line of text, a Clean mark above all: where it is on the canvas in whole
/// pixels, which character it is, and the name of everything that changes how it looks.
struct AuroraPicture {
    let key: String
    let image: UIImage
    let traits: UITraitCollection
    let origin: SIMD2<Float>
    let width: Int
    let height: Int
    let index: Int32
    let line: Float
}

/// What the layout manager hands over while a text view's glyphs are read rather than drawn.
///
/// It is the text system's own drawing, intercepted: `NSLayoutManager.drawGlyphs` runs exactly as it
/// would to paint the view, and every run of glyphs it would have shown arrives here with the
/// positions, font, matrix and attributes it was going to use. So the GPU puts every glyph where the
/// text system would have, kerning, ligatures and baseline offsets included, without a second
/// layout that could disagree with the first.
///
/// The one thing drawing does not say is which character a glyph belongs to, and the wave is
/// measured in characters. Left-to-right text is drawn in the order it is stored, so each drawn
/// glyph is matched against the layout's own glyph list in order, skipping what is never drawn.
final class AuroraCapture {
    private struct HeldFill {
        let minX: Float
        let maxX: Float
        let minY: Float
        let maxY: Float
        let characters: Range<Int32>
        let colour: UInt32
        let line: Float
        let onOneLine: Bool
    }

    private let expected: [CGGlyph]
    private let properties: [NSLayoutManager.GlyphProperty]
    private let characters: [Int]
    private let scale: CGFloat
    private let traits: UITraitCollection
    private let linkColour: UIColor?
    private var cursor = 0
    private var lastIndex: Int32 = 0
    private var colourCache: (colour: UIColor, packed: UInt32)?
    private let fontID: (CTFont, CGFloat) -> UInt16
    private(set) var records: [AuroraRecord] = []
    private(set) var fills: [AuroraInstance] = []
    private(set) var pictures: [AuroraPicture] = []
    private var held: [HeldFill] = []
    unowned let manager: NSLayoutManager
    let container: NSTextContainer

    init(
        manager: NSLayoutManager, container: NSTextContainer, expected: [CGGlyph],
        properties: [NSLayoutManager.GlyphProperty], characters: [Int], scale: CGFloat,
        traits: UITraitCollection, linkColour: UIColor?, fontID: @escaping (CTFont, CGFloat) -> UInt16
    ) {
        self.manager = manager
        self.container = container
        self.expected = expected
        self.properties = properties
        self.characters = characters
        self.scale = scale
        self.traits = traits
        self.linkColour = linkColour
        self.fontID = fontID
        records.reserveCapacity(expected.count)
        lastIndex = Int32(characters.first ?? 0)
    }

    func glyphs(
        _ glyphs: UnsafePointer<CGGlyph>, positions: UnsafePointer<CGPoint>, count: Int, font: UIFont,
        textMatrix: CGAffineTransform, attributes: [NSAttributedString.Key: Any]
    ) {
        guard count > 0 else { return }
        let ctFont = font as CTFont
        let skew = textMatrix.d != 0 ? -textMatrix.c / textMatrix.d : 0
        let id = fontID(ctFont, abs(skew) < 0.001 ? 0 : skew)
        let colour = packed(attributes)
        let ascent = Float(CTFontGetAscent(ctFont) * scale)
        let descent = Float(CTFontGetDescent(ctFont) * scale)
        var advances = [CGSize](repeating: .zero, count: count)
        CTFontGetAdvancesForGlyphs(ctFont, .horizontal, glyphs, &advances, count)
        for offset in 0..<count {
            let glyph = glyphs[offset]
            let point = positions[offset]
            records.append(
                AuroraRecord(
                    pen: Float(point.x * scale), baseline: Float(point.y * scale),
                    advance: Float(advances[offset].width * scale), ascent: ascent, descent: descent,
                    index: match(glyph), font: id, glyph: glyph, colour: colour))
        }
    }

    func fill(_ rects: UnsafePointer<CGRect>, count: Int, characters range: NSRange, colour: UIColor) {
        let packed = Self.pack(colour, traits: traits)
        for offset in 0..<count {
            hold(rects[offset], characters: range, colour: packed, line: rects[offset].height, onOneLine: false)
        }
    }

    /// An underline where the text system draws one: under the glyphs of the range, at the font's
    /// own underline position below the line's baseline, its own thickness thick.
    func underline(
        glyphs range: NSRange, line: CGRect, origin: CGPoint,
        attributes: [NSAttributedString.Key: Any]
    ) {
        guard range.length > 0 else { return }
        let characters = manager.characterRange(forGlyphRange: range, actualGlyphRange: nil)
        let font = attributes[.font] as? UIFont ?? UIFont.preferredFont(forTextStyle: .body)
        let box = manager.boundingRect(forGlyphRange: range, in: container)
        let baseline = line.minY + manager.location(forGlyphAt: range.location).y
        let thickness = max(CTFontGetUnderlineThickness(font as CTFont), 1 / scale)
        let y = origin.y + baseline - CTFontGetUnderlinePosition(font as CTFont) - thickness / 2
        let colour = (attributes[.underlineColor] as? UIColor) ?? colourOf(attributes)
        hold(
            CGRect(x: origin.x + box.minX, y: y, width: box.width, height: thickness), characters: characters,
            colour: Self.pack(colour, traits: traits), line: line.height, onOneLine: true)
    }

    /// The fills, each cut where its characters' glyphs begin so every piece arrives with its own
    /// character rather than the whole box arriving with the first: a code span's box and a link's
    /// underline grow beside their words as the wave writes them. Asked once, after the glyphs.
    func finishFills() {
        for piece in held { cut(piece) }
        held.removeAll()
    }

    private func hold(_ rect: CGRect, characters: NSRange, colour: UInt32, line: CGFloat, onOneLine: Bool) {
        let minX = (rect.minX * scale).rounded()
        let maxX = (rect.maxX * scale).rounded()
        let minY = (rect.minY * scale).rounded()
        let maxY = max((rect.maxY * scale).rounded(), minY + 1)
        guard maxX > minX else { return }
        held.append(
            HeldFill(
                minX: Float(minX), maxX: Float(maxX), minY: Float(minY), maxY: Float(maxY),
                characters: Int32(characters.location)..<Int32(NSMaxRange(characters)), colour: colour,
                line: Float(line * scale), onOneLine: onOneLine))
    }

    /// One fill in pieces, a piece from each of its glyphs' pen to the next one's, and no further
    /// than its glyphs reach. A background that runs over several lines arrives as one rectangle
    /// a line, so a glyph belongs to a piece only when its baseline is inside it; an underline is
    /// one line's already. The text system runs a wrapped span's box out to the edges of its line
    /// fragments, past the last glyph on the first line and back under the list's indent on the
    /// next; cut to its glyphs, the box sits under its words on both.
    private func cut(_ piece: HeldFill) {
        var pens: [(x: Float, end: Float, index: Int32)] = []
        var at = Self.firstAtOrAfter(records, piece.characters.lowerBound)
        while at < records.count, records[at].index < piece.characters.upperBound {
            let record = records[at]
            at += 1
            guard record.index >= piece.characters.lowerBound,
                piece.onOneLine || (record.baseline >= piece.minY && record.baseline <= piece.maxY)
            else { continue }
            if let last = pens.last, last.index == record.index { continue }
            pens.append((record.pen.rounded(), (record.pen + record.advance).rounded(), record.index))
        }
        pens.sort { $0.x < $1.x }
        guard !pens.isEmpty else {
            emit(piece, from: piece.minX, to: piece.maxX, index: piece.characters.lowerBound)
            return
        }
        for (offset, pen) in pens.enumerated() {
            let reach = offset == pens.count - 1 ? pen.end : pens[offset + 1].x
            emit(piece, from: max(piece.minX, pen.x), to: min(piece.maxX, reach), index: pen.index)
        }
    }

    private func emit(_ piece: HeldFill, from: Float, to: Float, index: Int32) {
        guard to > from else { return }
        fills.append(
            AuroraInstance(
                origin: SIMD2(from, piece.minY), size: SIMD2(to - from, piece.maxY - piece.minY), texel: .zero,
                index: Float(index), line: piece.line, colour: piece.colour, flags: AuroraInstance.solidFill))
    }

    private static func firstAtOrAfter(_ records: [AuroraRecord], _ index: Int32) -> Int {
        var low = 0
        var high = records.count
        while low < high {
            let middle = (low + high) / 2
            if records[middle].index < index { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// A rule where the text system would draw it: the attachment's own bounds on its line, in the
    /// colour its template image is tinted with.
    func rule(_ rect: CGRect, index: Int, attributes: [NSAttributedString.Key: Any], line: CGFloat) {
        add(rect, index: index, colour: Self.pack(colourOf(attributes), traits: traits), line: line)
    }

    /// A Clean mark where the text system would draw it, kept under its symbol, tint and size so
    /// every answer wearing the same mark shares one bitmap.
    func picture(_ rect: CGRect, index: Int, attachment: CleanMarkAttachment, line: CGFloat) {
        guard let image = attachment.image else { return }
        let minX = (rect.minX * scale).rounded()
        let minY = (rect.minY * scale).rounded()
        let width = Int((rect.width * scale).rounded())
        let height = Int((rect.height * scale).rounded())
        guard width > 0, height > 0 else { return }
        let tint = Self.pack(attachment.tint, traits: traits)
        pictures.append(
            AuroraPicture(
                key: "\(attachment.symbol)|\(tint)|\(width)x\(height)", image: image, traits: traits,
                origin: SIMD2(Float(minX), Float(minY)), width: width, height: height, index: Int32(index),
                line: Float(line * scale)))
    }

    private func add(_ rect: CGRect, index: Int, colour: UInt32, line: CGFloat) {
        let minX = (rect.minX * scale).rounded()
        let maxX = (rect.maxX * scale).rounded()
        let minY = (rect.minY * scale).rounded()
        let maxY = max((rect.maxY * scale).rounded(), minY + 1)
        guard maxX > minX else { return }
        fills.append(
            AuroraInstance(
                origin: SIMD2(Float(minX), Float(minY)), size: SIMD2(Float(maxX - minX), Float(maxY - minY)),
                texel: .zero, index: Float(index), line: Float(line * scale), colour: colour,
                flags: AuroraInstance.solidFill))
    }

    /// The character the next drawn glyph belongs to: the next glyph in the layout's own list that
    /// is drawn at all and is this glyph. A drawn glyph the list does not have within a short look
    /// ahead, which the text system can add at a line's end, belongs to the character before it.
    private func match(_ glyph: CGGlyph) -> Int32 {
        var probe = cursor
        let limit = min(expected.count, cursor + 24)
        while probe < limit {
            let property = properties[probe]
            if !property.contains(.null), !property.contains(.controlCharacter), expected[probe] == glyph {
                cursor = probe + 1
                lastIndex = Int32(characters[probe])
                return lastIndex
            }
            probe += 1
        }
        return lastIndex
    }

    private func colourOf(_ attributes: [NSAttributedString.Key: Any]) -> UIColor {
        if attributes[.link] != nil, let linkColour { return linkColour }
        return attributes[.foregroundColor] as? UIColor ?? .black
    }

    private func packed(_ attributes: [NSAttributedString.Key: Any]) -> UInt32 {
        let colour = colourOf(attributes)
        if let colourCache, colourCache.colour === colour { return colourCache.packed }
        let value = Self.pack(colour, traits: traits)
        colourCache = (colour, value)
        return value
    }

    /// A colour as four bytes, red lowest, resolved against the view's own traits.
    static func pack(_ colour: UIColor, traits: UITraitCollection) -> UInt32 {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        colour.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return byte(red) | byte(green) << 8 | byte(blue) << 16 | byte(alpha) << 24
    }
}

/// A text view's glyphs as the GPU draws them, read out of its layout and kept up to date one
/// arrival at a time.
///
/// Records are what the text system said; instances are records resolved against the atlas. Both
/// are in the order the text is stored, which for left-to-right text is also top to bottom, so an
/// arrival that changed the words from some character on drops the records from the start of that
/// character's line and reads only what follows; and a tile finds its glyphs by searching on the
/// baseline rather than walking them all.
@MainActor
struct AuroraScene {
    private(set) var records: [AuroraRecord] = []
    private(set) var instances: [AuroraInstance] = []
    private(set) var fills: [AuroraInstance] = []
    private(set) var pictures: [AuroraPicture] = []
    private(set) var generation = -1
    private(set) var tallest: Float = 0
    /// The first instance changed since the GPU last read the buffer.
    private(set) var dirtyInstance = 0

    var isEmpty: Bool { instances.isEmpty && fills.isEmpty }

    /// Why a text view's words go back to the text system.
    enum Refusal: String {
        case unreadable = "a layout it cannot read"
        case rightToLeft = "a right-to-left run"
        case attachment = "an attachment it cannot draw"
        case atlasFull = "more glyphs than the atlas holds"
    }

    mutating func clear() {
        records.removeAll(keepingCapacity: true)
        instances.removeAll(keepingCapacity: true)
        fills.removeAll(keepingCapacity: true)
        pictures.removeAll(keepingCapacity: true)
        tallest = 0
        dirtyInstance = 0
    }

    /// Every instance is in the GPU's buffer.
    mutating func uploaded() {
        dirtyInstance = instances.count
    }

    /// Reads the view's glyphs from the line before the one holding `character` to the end, and
    /// keeps everything before it. Returns why the text cannot be drawn this way, nil when it can.
    mutating func capture(
        _ textView: UITextView, from character: Int, scale: CGFloat, atlas: AuroraAtlas
    ) -> Refusal? {
        guard let manager = textView.layoutManager as? ColourLayoutManager else { return .unreadable }
        let container = textView.textContainer
        let total = manager.numberOfGlyphs
        guard total > 0 else {
            clear()
            return nil
        }
        let start = Self.startGlyph(manager, character: character, total: total)
        let firstCharacter = start == 0 ? 0 : manager.characterIndexForGlyph(at: start)
        let range = NSRange(location: start, length: total - start)
        var expected = [CGGlyph](repeating: 0, count: range.length)
        var properties = [NSLayoutManager.GlyphProperty](repeating: [], count: range.length)
        var characters = [Int](repeating: 0, count: range.length)
        var bidi = [UInt8](repeating: 0, count: range.length)
        _ = manager.getGlyphs(
            in: range, glyphs: &expected, properties: &properties, characterIndexes: &characters,
            bidiLevels: &bidi)
        guard !bidi.contains(where: { $0 & 1 == 1 }) else { return .rightToLeft }

        let link = textView.linkTextAttributes?[.foregroundColor] as? UIColor
        let sink = AuroraCapture(
            manager: manager, container: container, expected: expected, properties: properties,
            characters: characters, scale: scale, traits: textView.traitCollection, linkColour: link
        ) { font, skew in atlas.fontID(font, skew: skew, scale: scale) }
        let origin = CGPoint(x: textView.textContainerInset.left, y: textView.textContainerInset.top)
        manager.inkSink = sink
        UIGraphicsPushContext(Self.blank)
        manager.drawBackground(forGlyphRange: range, at: origin)
        manager.drawGlyphs(forGlyphRange: range, at: origin)
        UIGraphicsPopContext()
        manager.inkSink = nil
        sink.finishFills()
        guard Self.rules(manager, container: container, from: firstCharacter, origin: origin, into: sink) else {
            return .attachment
        }

        let keptRecords = Self.firstAtOrAfter(records, Int32(firstCharacter)) { $0.index }
        records.removeSubrange(keptRecords...)
        let keptInstances = Self.firstAtOrAfter(instances, Float(firstCharacter)) { $0.index }
        instances.removeSubrange(keptInstances...)
        fills.removeAll { Int($0.index) >= firstCharacter }
        pictures.removeAll { Int($0.index) >= firstCharacter }
        dirtyInstance = min(dirtyInstance, keptInstances)
        let fresh = sink.records
        records.append(contentsOf: fresh)
        fills.append(contentsOf: sink.fills)
        pictures.append(contentsOf: sink.pictures)
        if generation == atlas.generation, resolve(fresh, sink.pictures, atlas) { return nil }
        if generation == atlas.generation { atlas.reset(growing: true) }
        return resolveAll(atlas) ? nil : .atlasFull
    }

    /// Turns every record into an instance again, against an atlas that dropped its bitmaps.
    mutating func resolveAll(_ atlas: AuroraAtlas) -> Bool {
        for attempt in 0..<2 {
            instances.removeAll(keepingCapacity: true)
            tallest = 0
            dirtyInstance = 0
            generation = atlas.generation
            if resolve(records, pictures, atlas) { return true }
            atlas.reset(growing: attempt == 0)
        }
        return false
    }

    /// Appends an instance for each record and places one for each picture among them in the order
    /// of the text; false when the atlas filled part way, which leaves the instances incomplete for
    /// the caller to start again from an emptied atlas.
    private mutating func resolve(
        _ fresh: [AuroraRecord], _ freshPictures: [AuroraPicture], _ atlas: AuroraAtlas
    ) -> Bool {
        generation = atlas.generation
        for record in fresh {
            let pen = record.pen
            var whole = pen.rounded(.down)
            var bin = Int(((pen - whole) * Float(AuroraAtlas.bins)).rounded())
            if bin == AuroraAtlas.bins {
                bin = 0
                whole += 1
            }
            guard let entry = atlas.entry(font: record.font, glyph: record.glyph, bin: bin) else {
                return false
            }
            let line = record.ascent + record.descent
            tallest = max(tallest, line)
            guard !entry.isBlank else { continue }
            let baseline = record.baseline.rounded()
            instances.append(
                AuroraInstance(
                    origin: SIMD2(whole + entry.left, baseline - entry.top), size: entry.size,
                    texel: entry.texel, index: Float(record.index), line: line, colour: record.colour,
                    flags: entry.colour ? AuroraInstance.colourGlyph : 0))
        }
        for picture in freshPictures {
            guard let entry = atlas.picture(picture) else { return false }
            guard !entry.isBlank else { continue }
            tallest = max(tallest, picture.line)
            let at = Self.firstAtOrAfter(instances, Float(picture.index) + 0.5) { $0.index }
            dirtyInstance = min(dirtyInstance, at)
            instances.insert(
                AuroraInstance(
                    origin: picture.origin - 1, size: entry.size, texel: entry.texel, index: Float(picture.index),
                    line: picture.line, colour: 0, flags: AuroraInstance.colourGlyph),
                at: at)
        }
        return true
    }

    /// The instances a tile of the canvas, `top` to `bottom` in pixels, has to draw: everything
    /// whose bitmap could reach into it, found by searching on the baseline.
    func instances(from top: Float, to bottom: Float) -> Range<Int> {
        let reach = tallest * 2 + 2
        let lower = Self.firstAtOrAfter(instances, top - reach) { $0.origin.y }
        let upper = Self.firstAtOrAfter(instances, bottom + reach) { $0.origin.y }
        return lower..<max(lower, upper)
    }

    /// Where the pen is at `progress`, in pixels: part way along the character being written, or
    /// just past the last one written, on its line.
    func pen(at progress: Double) -> (x: Float, top: Float, height: Float)? {
        guard !records.isEmpty else { return nil }
        let whole = max(0, progress.rounded(.down))
        let fraction = Float(max(0, progress - whole))
        let found = Self.firstAtOrAfter(records, Int32(whole)) { $0.index }
        let record: AuroraRecord
        let x: Float
        if found < records.count, records[found].index == Int32(whole) {
            record = records[found]
            x = record.pen + record.advance * fraction
        } else if found > 0 {
            record = records[found - 1]
            x = record.pen + record.advance
        } else {
            return nil
        }
        return (x, record.baseline - record.ascent, record.ascent + record.descent)
    }

    /// The vertical extent, in pixels, of the glyphs from character `low` to `high`.
    func extent(from low: Int, to high: Int) -> ClosedRange<Float>? {
        let first = Self.firstAtOrAfter(records, Int32(max(low, 0))) { $0.index }
        let last = Self.firstAtOrAfter(records, Int32(max(high, 0)) + 1) { $0.index }
        guard first < records.count else {
            guard let tail = records.last else { return nil }
            return (tail.baseline - tail.ascent)...(tail.baseline + tail.descent)
        }
        let top = records[first].baseline - records[first].ascent
        let end = records[max(first, last - 1)]
        return top...(end.baseline + end.descent)
    }

    private static func firstAtOrAfter<Element, Key: Comparable>(
        _ items: [Element], _ key: Key, _ read: (Element) -> Key
    ) -> Int {
        var low = 0
        var high = items.count
        while low < high {
            let mid = (low + high) / 2
            if read(items[mid]) < key { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// The glyph to read from: the start of the line before the one holding `character`, because a
    /// word that grew can move the break at the end of the line above it.
    private static func startGlyph(_ manager: NSLayoutManager, character: Int, total: Int) -> Int {
        guard character > 0, let storage = manager.textStorage, storage.length > 0 else { return 0 }
        let glyph = min(manager.glyphIndexForCharacter(at: min(character, storage.length - 1)), total - 1)
        var line = NSRange(location: 0, length: 0)
        manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line, withoutAdditionalLayout: false)
        guard line.location > 0 else { return 0 }
        var previous = NSRange(location: 0, length: 0)
        manager.lineFragmentRect(
            forGlyphAt: line.location - 1, effectiveRange: &previous, withoutAdditionalLayout: false)
        return previous.location
    }

    /// Hands every attachment from `character` on to the capture as the rule or the Clean mark it
    /// is. Any other attachment is one the GPU cannot draw, and the text goes back to the text view.
    /// An attachment's glyph is a control glyph the text system never shows as a glyph, so only one
    /// the glyph generator dropped is passed over.
    private static func rules(
        _ manager: NSLayoutManager, container: NSTextContainer, from character: Int, origin: CGPoint,
        into sink: AuroraCapture
    ) -> Bool {
        guard let storage = manager.textStorage, character < storage.length else { return true }
        var drawable = true
        let range = NSRange(location: character, length: storage.length - character)
        storage.enumerateAttribute(.attachment, in: range) { value, run, stop in
            guard let attachment = value as? NSTextAttachment else { return }
            let mark = attachment as? CleanMarkAttachment
            guard attachment is HairlineAttachment || mark != nil else {
                drawable = false
                stop.pointee = true
                return
            }
            for index in run.location..<run.upperBound {
                let glyph = manager.glyphIndexForCharacter(at: index)
                guard glyph < manager.numberOfGlyphs, !manager.propertyForGlyph(at: glyph).contains(.null) else {
                    continue
                }
                let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                let at = manager.location(forGlyphAt: glyph)
                let bounds = attachment.attachmentBounds(
                    for: container, proposedLineFragment: line, glyphPosition: at, characterIndex: index)
                let baseline = origin.y + line.minY + at.y
                let rect = CGRect(
                    x: origin.x + line.minX + at.x + bounds.minX, y: baseline - bounds.maxY,
                    width: bounds.width, height: bounds.height)
                if let mark {
                    sink.picture(rect, index: index, attachment: mark, line: line.height)
                } else {
                    sink.rule(
                        rect, index: index, attributes: storage.attributes(at: index, effectiveRange: nil),
                        line: line.height)
                }
            }
        }
        return drawable
    }

    /// The context the text system draws into while it is being read: one pixel, never looked at.
    private static let blank: CGContext = {
        CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                | CGBitmapInfo.byteOrder32Little.rawValue)!
    }()
}
