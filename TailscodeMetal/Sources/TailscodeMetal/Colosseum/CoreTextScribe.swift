import CoreGraphics
import CoreText
import Foundation
import TailscodeCore

#if os(macOS)
import AppKit
private typealias SystemFont = NSFont
#else
import UIKit
private typealias SystemFont = UIFont
#endif

/// Sets the Colosseum's words with Core Text in the system's own faces. It is asked on one thread at
/// a time, never the interface's.
public final class CoreTextScribe: ColosseumScribe, @unchecked Sendable {
    private struct Row {
        var line: CTLine
        var ascent: Double
        var height: Double
        var width: Double
    }

    /// A line broken into rows, in points, before any edge round its letters.
    private struct Setting {
        var rows: [Row] = []
        var width = 0.0
        var height = 0.0
        var cut = false
    }

    private struct Face: Hashable {
        var size: Double
        var weight: ColosseumRun.Weight
        var mono: Bool
    }

    private static let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let facesKept = 64
    /// The room between rows beyond what the face itself asks for, as a share of its height.
    private static let air = 0.07

    private var faces: [Face: CTFont] = [:]
    /// The line set last, which is nearly always the one drawn next.
    private var latest: (line: ColosseumLine, setting: Setting)?

    public init() {}

    public func measure(_ line: ColosseumLine) -> ColosseumMeasure {
        let setting = set(line), edge = Self.edge(line)
        return ColosseumMeasure(width: setting.width + edge * 2, height: setting.height + edge * 2, lines: setting.rows.count, cut: setting.cut)
    }

    public func draw(_ line: ColosseumLine, width: Int, height: Int, scale: Double, pad: Int) -> [UInt8] {
        guard width > 0, height > 0 else { return [] }
        let setting = set(line), edge = Self.edge(line)
        return [UInt8](unsafeUninitializedCapacity: width * height * 4) { bytes, count in
            bytes.initialize(repeating: 0)
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: Self.space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            count = bytes.count
            Self.plain(context)
            context.translateBy(x: Double(pad), y: Double(height - pad))
            context.scaleBy(x: scale, y: scale)
            var places: [CGPoint] = []
            var top = edge
            for row in setting.rows {
                let spare = setting.width - row.width
                let x = edge + (line.alignment == .leading ? 0 : (line.alignment == .center ? spare / 2 : spare))
                places.append(CGPoint(x: x, y: -((top + row.ascent) * scale).rounded() / scale))
                top += row.height
            }
            if edge > 0 {
                for (row, place) in zip(setting.rows, places) { Self.outline(row.line, at: place, reach: edge, in: context) }
            }
            for (row, place) in zip(setting.rows, places) {
                context.textPosition = place
                CTLineDraw(row.line, context)
            }
        }
    }

    /// Letters as they are, without the weight the system adds for screens of another age.
    private static func plain(_ context: CGContext) {
        context.setAllowsFontSmoothing(false)
        context.setShouldSmoothFonts(false)
        context.setAllowsFontSubpixelPositioning(true)
        context.setShouldSubpixelPositionFonts(true)
        context.setAllowsFontSubpixelQuantization(false)
        context.setShouldSubpixelQuantizeFonts(false)
        context.textMatrix = .identity
    }

    /// How far the dark edge of edged words reaches out of them, in points.
    private static func edge(_ line: ColosseumLine) -> Double { line.edged ? max(1.4, line.size * 0.11) : 0 }

    private static func outline(_ line: CTLine, at place: CGPoint, reach: Double, in context: CGContext) {
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard count > 0, let font = attributes[kCTFontAttributeName] else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count), spots = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &spots)
            // swiftlint:disable:next force_cast
            let face = font as! CTFont
            for (glyph, spot) in zip(glyphs, spots) {
                let moved = CGAffineTransform(translationX: place.x + spot.x, y: place.y + spot.y)
                if let shape = CTFontCreatePathForGlyph(face, glyph, nil) { path.addPath(shape, transform: moved) }
            }
        }
        context.addPath(path)
        context.setLineJoin(.round)
        context.setLineWidth(reach * 2)
        context.setStrokeColor(CGColor(colorSpace: space, components: [0.02, 0.02, 0.05, 0.88]) ?? CGColor(gray: 0, alpha: 0.88))
        context.strokePath()
    }

    private func font(_ face: Face) -> CTFont {
        if let known = faces[face] { return known }
        if faces.count >= Self.facesKept { faces = [:] }
        let weight: SystemFont.Weight
        switch face.weight {
        case .regular: weight = .regular
        case .medium: weight = .medium
        case .semibold: weight = .semibold
        case .heavy: weight = .heavy
        }
        let made = face.mono
            ? SystemFont.monospacedSystemFont(ofSize: face.size, weight: weight) : SystemFont.monospacedDigitSystemFont(ofSize: face.size, weight: weight)
        faces[face] = made as CTFont
        return made as CTFont
    }

    private func attributes(_ run: ColosseumRun, _ line: ColosseumLine) -> [NSAttributedString.Key: Any] {
        let ink = [run.ink.red, run.ink.green, run.ink.blue, run.ink.alpha].map { CGFloat($0) / 255 }
        var out: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font(Face(size: line.size, weight: run.weight, mono: run.mono)),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(colorSpace: Self.space, components: ink) ?? CGColor(gray: 1, alpha: 1),
        ]
        if line.tracking != 0 { out[NSAttributedString.Key(kCTTrackingAttributeName as String)] = line.tracking }
        return out
    }

    private func set(_ line: ColosseumLine) -> Setting {
        if let latest, latest.line == line { return latest.setting }
        let words = NSMutableAttributedString()
        for run in line.runs {
            let text = line.lines <= 1 ? run.text.replacingOccurrences(of: "\n", with: " ") : run.text
            words.append(NSAttributedString(string: text, attributes: attributes(run, line)))
        }
        let setting = broken(words, line)
        latest = (line, setting)
        return setting
    }

    /// Breaks the words into rows as wide as the line allows, the last row it may have cut with an
    /// ellipsis when there is more to say.
    private func broken(_ words: NSAttributedString, _ line: ColosseumLine) -> Setting {
        var out = Setting()
        let wide = max(1, line.width - Self.edge(line) * 2), most = max(1, line.lines), length = words.length
        let text = words.string as NSString
        guard length > 0 else { return out }
        let setter = CTTypesetterCreateWithAttributedString(words)
        var start = 0
        while start < length {
            let count = max(1, CTTypesetterSuggestLineBreak(setter, start, wide))
            var made = CTTypesetterCreateLine(setter, CFRange(location: start, length: count))
            let end = start + count
            if end < length, out.rows.count == most - 1 {
                let paragraph = text.range(of: "\n", range: NSRange(location: start, length: length - start))
                let stop = paragraph.location == NSNotFound ? length : paragraph.location
                made = cut(words.attributedSubstring(from: NSRange(location: start, length: stop - start)), wide, endsEarly: stop < length)
                out.cut = true
            }
            append(made, to: &out)
            if out.cut { break }
            start = end
        }
        return out
    }

    private func append(_ made: CTLine, to out: inout Setting) {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let advance = CTLineGetTypographicBounds(made, &ascent, &descent, &leading) - CTLineGetTrailingWhitespaceWidth(made)
        let air = (ascent + descent) * Self.air
        out.rows.append(Row(line: made, ascent: ascent + air / 2, height: ascent + descent + leading + air, width: advance))
        out.width = max(out.width, advance)
        out.height += ascent + descent + leading + air
    }

    /// The words cut to a width with an ellipsis after them, whether they are too wide or only have
    /// more paragraphs after them.
    private func cut(_ words: NSAttributedString, _ wide: Double, endsEarly: Bool) -> CTLine {
        let last = max(0, words.length - 1)
        let dots = NSAttributedString(string: "\u{2026}", attributes: words.length > 0 ? words.attributes(at: last, effectiveRange: nil) : [:])
        let token = CTLineCreateWithAttributedString(dots)
        let whole = NSMutableAttributedString(attributedString: words)
        if endsEarly { whole.append(dots) }
        return CTLineCreateTruncatedLine(CTLineCreateWithAttributedString(whole), wide, .end, token) ?? token
    }
}
