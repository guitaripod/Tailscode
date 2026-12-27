#if canImport(UIKit) || canImport(AppKit)
import CoreText
import Foundation
import QuartzCore

/// What a line of ink is set in.
public struct InkStyle: Equatable {
    public var font: CTFont
    public var ink: CGColor
    /// What stands in for words that are still to come.
    public var dim: CGColor
    public var leading: CGFloat
    public var tracking: CGFloat

    public init(font: CTFont, ink: CGColor, dim: CGColor, leading: CGFloat = 1, tracking: CGFloat = 0) {
        self.font = font
        self.ink = ink
        self.dim = dim
        self.leading = leading
        self.tracking = tracking
    }

    func attributes(_ color: CGColor) -> [NSAttributedString.Key: Any] {
        var leading = leading
        let paragraph = withUnsafeBytes(of: &leading) { raw in
            var setting = CTParagraphStyleSetting(
                spec: .lineHeightMultiple, valueSize: MemoryLayout<CGFloat>.size, value: raw.baseAddress!)
            return CTParagraphStyleCreate(&setting, 1)
        }
        return [
            .init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color,
            .init(kCTKernAttributeName as String): tracking, .init(kCTParagraphStyleAttributeName as String): paragraph,
        ]
    }
}

/// Words laid out in a width: where each one stands, so each can arrive by itself.
struct InkSetting {
    struct Word: Equatable {
        let text: String
        let range: NSRange
        /// From its left edge to its right one and from the top of its line to the bottom, with the
        /// baseline measured from the top of the box.
        let box: CGRect
        let baseline: CGFloat
    }

    /// A whole line and where its baseline starts, measured from the top.
    struct Line {
        let line: CTLine
        let origin: CGPoint
    }

    private(set) var words: [Word] = []
    private(set) var lines: [Line] = []
    private(set) var height: CGFloat = 0
    /// Where a word after the last one would stand.
    private(set) var end = CGPoint.zero

    init(_ text: String, width: CGFloat, style: InkStyle) {
        guard !text.isEmpty, width >= 8 else { return }
        let string = NSAttributedString(string: text, attributes: style.attributes(style.ink))
        let setter = CTFramesetterCreateWithAttributedString(string)
        let tall: CGFloat = 20_000
        let frame = CTFramesetterCreateFrame(
            setter, CFRange(location: 0, length: 0), CGPath(rect: CGRect(x: 0, y: 0, width: width, height: tall), transform: nil), nil)
        let lines = CTFrameGetLines(frame) as? [CTLine] ?? []
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        let tokens = Self.tokens(text)
        var next = 0
        for (line, origin) in zip(lines, origins) {
            var ascent: CGFloat = 0, descent: CGFloat = 0
            let long = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
            let part = CTLineGetStringRange(line)
            let last = part.location + part.length
            let baseline = tall - origin.y
            self.lines.append(Line(line: line, origin: CGPoint(x: origin.x, y: baseline)))
            while next < tokens.count, tokens[next].location < last {
                let token = tokens[next]
                let from = max(token.location, part.location), to = min(NSMaxRange(token), last)
                let left = CTLineGetOffsetForStringIndex(line, from, nil), right = CTLineGetOffsetForStringIndex(line, to, nil)
                let range = NSRange(location: from, length: to - from)
                if to > from {
                    words.append(
                        Word(
                            text: (text as NSString).substring(with: range), range: range,
                            box: CGRect(
                                x: origin.x + min(left, right), y: baseline - ascent, width: abs(right - left), height: ascent + descent),
                            baseline: ascent))
                }
                if NSMaxRange(token) > last { break }
                next += 1
            }
            height = baseline + descent
            end = CGPoint(x: origin.x + long, y: baseline)
        }
        height = height.rounded(.up)
    }

    /// The words of a text, by where they stand in it. A script that puts no spaces between its
    /// words arrives a character at a time.
    static func tokens(_ text: String) -> [NSRange] {
        var found: [NSRange] = []
        var start: Int?
        var at = 0
        func close() {
            if let from = start { found.append(NSRange(location: from, length: at - from)) }
            start = nil
        }
        for character in text {
            let length = character.utf16.count
            if character.isWhitespace {
                close()
            } else if isUnspaced(character) {
                if start == nil { start = at }
                at += length
                close()
                continue
            } else if start == nil {
                start = at
            }
            at += length
        }
        close()
        return found
    }

    private static func isUnspaced(_ character: Character) -> Bool {
        guard let value = character.unicodeScalars.first?.value else { return false }
        return (0x0E00...0x0EFF).contains(value) || (0x3040...0x30FF).contains(value) || (0x3400...0x9FFF).contains(value)
            || (0xF900...0xFAFF).contains(value)
    }

    /// The part of a text whose last word is known to be whole.
    static func whole(_ text: String) -> String {
        guard let last = text.last else { return "" }
        if last.isWhitespace || isUnspaced(last) || ".,;:!?…".contains(last) { return text }
        guard let cut = text.lastIndex(where: { $0.isWhitespace || isUnspaced($0) }) else { return "" }
        return String(text[...cut])
    }
}
#endif
