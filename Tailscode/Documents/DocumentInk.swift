import TailscodeCore
import UIKit

/// The words of a document as they are set: a page's type rather than a chat's, in the theme's inks.
@MainActor
enum DocumentInk {
    private static let kept: NSCache<NSString, NSAttributedString> = {
        let cache = NSCache<NSString, NSAttributedString>()
        cache.countLimit = 400
        return cache
    }()

    /// How far each list stands inside the one around it.
    private static var step: CGFloat { max(22, Theme.Ramp.font(.answer).pointSize * 1.45) }

    static func words(_ passage: DocumentPassage) -> NSAttributedString {
        let body = Theme.Ramp.font(.answer)
        let key = "\(passage.id)#\(body.pointSize)#\(Theme.Color.accent.description)" as NSString
        if let held = kept.object(forKey: key) { return held }
        let made: NSAttributedString
        switch passage.content {
        case .words(let blocks): made = words(blocks)
        case .quote(let callout, let blocks): made = words(blocks, ink: callout == nil ? Theme.Color.secondaryLabel : Theme.Color.label)
        case .facts(let facts): made = Self.facts(facts)
        default: made = NSAttributedString()
        }
        kept.setObject(made, forKey: key)
        return made
    }

    static func forget() { kept.removeAllObjects() }

    private static func words(_ blocks: [DocumentBlock], ink: UIColor = Theme.Color.label) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for (index, block) in blocks.enumerated() {
            let isLast = index == blocks.count - 1
            let next = isLast ? nil : blocks[index + 1]
            let piece = self.piece(block, next: next, isFirst: index == 0, ink: ink)
            guard piece.length > 0 else { continue }
            out.append(piece)
            if !isLast {
                let tail = piece.attributes(at: piece.length - 1, effectiveRange: nil)
                    .filter { $0.key == .paragraphStyle || $0.key == .font }
                out.append(NSAttributedString(string: "\n", attributes: tail))
            }
        }
        while out.string.hasSuffix("\n") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        TextBubbleCell.linkFilePaths(in: out)
        return out
    }

    private static func piece(
        _ block: DocumentBlock, next: DocumentBlock?, isFirst: Bool, ink: UIColor
    ) -> NSAttributedString {
        let body = Theme.Ramp.font(.answer)
        let style = TextBubbleCell.prose()
        let indent = CGFloat(block.depth) * step
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        style.paragraphSpacing = body.lineHeight * (isOneList(block, next) ? 0.28 : 0.62)
        switch block.kind {
        case .heading(let level, let text, _):
            let font = heading(level)
            style.lineHeightMultiple = 1.04
            style.paragraphSpacingBefore = isFirst ? 0 : body.lineHeight * 0.7
            style.paragraphSpacing = body.lineHeight * (level < 3 ? 0.5 : 0.34)
            style.lineBreakStrategy = .standard
            return inline(text, font: font, ink: level > 5 ? Theme.Color.secondaryLabel : Theme.Color.label, style: style)
        case .paragraph(let text):
            return inline(text, font: body, ink: ink, style: style)
        case .item(let mark, let text):
            return item(mark, text, depth: block.depth, style: style, ink: ink)
        case .footnote(let label, let text):
            let small = Theme.Ramp.font(.panelDetail)
            let words = NSMutableAttributedString(
                string: label + "  ", attributes: [.font: small, .foregroundColor: Theme.Color.accent, .paragraphStyle: style])
            words.append(inline(text, font: small, ink: Theme.Color.secondaryLabel, style: style))
            return words
        case .code(_, let source):
            style.paragraphSpacing = 0
            return NSAttributedString(
                string: source, attributes: [.font: Theme.Ramp.font(.code), .foregroundColor: ink, .paragraphStyle: style])
        case .table, .image, .fold:
            return NSAttributedString(
                string: block.plain, attributes: [.font: body, .foregroundColor: ink, .paragraphStyle: style])
        case .quote(_, let inner):
            return words(
                inner.map { DocumentBlock($0.kind, depth: $0.depth + block.depth + 1) }, ink: Theme.Color.secondaryLabel)
        case .rule:
            return NSAttributedString(
                attachment: HairlineAttachment(font: body),
                attributes: [.foregroundColor: Theme.Color.separator, .paragraphStyle: style])
        }
    }

    /// Whether two pieces are neighbours in one list: another kind of mark at the same depth begins a
    /// list of its own.
    private static func isOneList(_ block: DocumentBlock, _ next: DocumentBlock?) -> Bool {
        guard let next, case .item(let mark, _) = block.kind, case .item(let other, _) = next.kind else { return false }
        guard block.depth == next.depth else { return true }
        switch (mark, other) {
        case (.bullet, .bullet), (.number, .number), (.task, .task): return true
        default: return false
        }
    }

    static func heading(_ level: Int) -> UIFont {
        let body = Theme.Ramp.font(.answer)
        let scale: CGFloat = [1.72, 1.38, 1.17, 1.04, 1, 0.94][min(max(level, 1), 6) - 1]
        return .systemFont(ofSize: body.pointSize * scale, weight: level < 3 ? .bold : .semibold)
    }

    private static func item(
        _ mark: DocumentBlock.ListMark, _ text: String, depth: Int, style: NSMutableParagraphStyle, ink: UIColor
    ) -> NSAttributedString {
        let body = Theme.Ramp.font(.answer)
        let start = CGFloat(max(depth - 1, 0)) * step
        var ink = ink
        let sign: NSAttributedString
        var width = step
        switch mark {
        case .bullet:
            let dot = ["circle.fill", "circle", "square.fill"][min(max(depth - 1, 0), 2)]
            let glyph = NSTextAttachment()
            let side = (body.pointSize * 0.34).rounded()
            glyph.image = UIImage(systemName: dot, withConfiguration: UIImage.SymbolConfiguration(pointSize: side, weight: .bold))?
                .withTintColor(Theme.Color.secondaryLabel, renderingMode: .alwaysOriginal)
            glyph.bounds = CGRect(x: side * 0.7, y: (body.xHeight - side) / 2, width: side, height: side)
            sign = NSAttributedString(attachment: glyph, attributes: [.font: body])
        case .number(let number):
            let digits = body.monospacedDigits()
            sign = NSAttributedString(
                string: "\(number).", attributes: [.font: digits, .foregroundColor: Theme.Color.secondaryLabel])
            width = max(width, sign.size().width + 7)
        case .task(let done):
            if done { ink = Theme.Color.secondaryLabel }
            let glyph = NSTextAttachment()
            let color = done ? Theme.Color.success : Theme.Color.tertiaryLabel
            glyph.image = UIImage(
                systemName: done ? "checkmark.circle.fill" : "circle",
                withConfiguration: UIImage.SymbolConfiguration(font: body, scale: .medium))?
                .withTintColor(color, renderingMode: .alwaysOriginal)
            glyph.accessibilityLabel = done ? Localized.text("Done") : Localized.text("Not done")
            if let size = glyph.image?.size {
                glyph.bounds = CGRect(x: 0, y: (body.capHeight - size.height) / 2, width: size.width, height: size.height)
                width = max(width, size.width + 8)
            }
            sign = NSAttributedString(attachment: glyph, attributes: [.font: body])
        }
        style.firstLineHeadIndent = start
        style.headIndent = start + width
        style.tabStops = [NSTextTab(textAlignment: .natural, location: start + width)]
        let out = NSMutableAttributedString(attributedString: sign)
        out.append(NSAttributedString(string: "\t", attributes: [.font: body]))
        out.append(inline(text, font: body, ink: ink, style: style))
        out.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: out.length))
        return out
    }

    private static func facts(_ facts: [DocumentFact]) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = 4
        for (index, fact) in facts.enumerated() {
            out.append(
                NSAttributedString(
                    string: fact.name + "  ",
                    attributes: [
                        .font: Theme.Ramp.font(.panelDetail), .foregroundColor: Theme.Color.secondaryLabel, .paragraphStyle: style,
                    ]))
            out.append(
                inline(
                    fact.value + (index == facts.count - 1 ? "" : "\n"), font: Theme.Ramp.font(.panelDetail),
                    ink: Theme.Color.label, style: style))
        }
        return out
    }

    /// One text with its bold, italics, code, struck words and links.
    static func inline(
        _ text: String, font: UIFont, ink: UIColor, style: NSParagraphStyle
    ) -> NSAttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        options.failurePolicy = .returnPartiallyParsedIfPossible
        guard let read = try? AttributedString(markdown: text.replacingOccurrences(of: "\n", with: "\u{2028}"), options: options)
        else {
            return NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink, .paragraphStyle: style])
        }
        let out = NSMutableAttributedString()
        for run in read.runs {
            let intent = run.inlinePresentationIntent ?? []
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .paragraphStyle: style]
            if intent.contains(.code) {
                attributes[.font] = UIFont.monospacedSystemFont(
                    ofSize: font.pointSize * 0.9, weight: intent.contains(.stronglyEmphasized) ? .semibold : .regular)
                attributes[.backgroundColor] = Theme.Color.reasoningBackground
            } else {
                var traits: UIFontDescriptor.SymbolicTraits = []
                if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
                if intent.contains(.emphasized) { traits.insert(.traitItalic) }
                if !traits.isEmpty { attributes[.font] = font.withTraits(font.fontDescriptor.symbolicTraits.union(traits)) }
            }
            if intent.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attributes[.foregroundColor] = Theme.Color.secondaryLabel
            }
            if let link = run.link {
                attributes[.link] = link
                if link.relativeString.hasPrefix("#fn-") {
                    attributes[.font] = UIFont.systemFont(ofSize: font.pointSize * 0.72, weight: .medium)
                    attributes[.baselineOffset] = font.pointSize * 0.3
                }
            }
            out.append(NSAttributedString(string: String(read[run.range].characters), attributes: attributes))
        }
        return out
    }
}

extension DocumentCallout {
    var color: UIColor {
        switch self {
        case .note: Theme.Color.info
        case .tip: Theme.Color.success
        case .important: Theme.Color.special
        case .warning: Theme.Color.warning
        case .caution: Theme.Color.danger
        }
    }
}
