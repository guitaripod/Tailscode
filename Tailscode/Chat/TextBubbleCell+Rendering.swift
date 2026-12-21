import CodingAgentKit
import TailscodeCore
import UIKit

extension TextBubbleCell {
    /// `foldLine` is the line under a long prompt that shows the rest of it or folds it again:
    /// its words and the address a press on it is told by (`PromptFold`).
    func configure(
        text: String, role: MessageRole, reasoning: Bool, timestamp: Bool = false,
        cascade: CascadeTail? = nil, foldLine: (words: String, address: URL)? = nil,
        clean: CleanBar? = nil
    ) {
        let isUser = role == .user
        contentChanged()
        measuresItself = false
        promptFitKey = nil

        padText(isUser && !timestamp ? CGFloat(Theme.Chat.metrics.promptBubblePadding) : 0)
        cascadeBase = nil
        let inked = textView.inks(!timestamp && (cascade.map { $0.aurora != nil } ?? StreamRendererSetting.isAurora))
        if !inked || cascade?.aurora == nil { textView.ink?.rest() }
        textView.ink?.traces = inked && isUser
        timestampLeading?.isActive = false
        timestampTrailing?.isActive = false
        applyHorizontalInsets(
            outer: isUser || timestamp ? Theme.Spacing.l : Theme.Spacing.s,
            inner: isUser || timestamp ? Theme.Spacing.m : Theme.Spacing.s)

        if timestamp {
            wearsAnswerStyle = false
            constrainWords()
            bubble.backgroundColor = .clear
            emptyBeforeRestyling(for: text)
            textView.textColor = Theme.Color.tertiaryLabel
            textView.font = Theme.Ramp.font(.rowStamp)
            if textView.textAlignment != .center { textView.textAlignment = .center }
            textView.text = text
            leadingPin.isActive = false
            trailingPin.isActive = false
            maxWidth.isActive = false
            if timestampLeading == nil {
                timestampLeading = bubble.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Theme.Spacing.l)
                timestampTrailing = bubble.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Theme.Spacing.l)
            }
            timestampLeading?.isActive = true
            timestampTrailing?.isActive = true
            return
        }

        maxWidth.isActive = isUser
        leadingPin.isActive = !isUser
        trailingPin.isActive = true
        measuresItself = !isUser
        if measuresItself { placeWords() } else { constrainWords() }
        if textView.textAlignment != .natural { textView.textAlignment = .natural }
        let detectsLinks = cascade == nil
        if (textView.dataDetectorTypes == [.link]) != detectsLinks {
            textView.dataDetectorTypes = detectsLinks ? [.link] : []
        }

        if reasoning {
            wearsAnswerStyle = false
            bubble.backgroundColor = .clear
            if cascade == nil {
                emptyBeforeRestyling(for: text)
                textView.textColor = Theme.Color.secondaryLabel
                textView.font = Theme.Ramp.font(.thought)
            } else {
                restyle(color: Theme.Color.secondaryLabel)
                restyle(font: Theme.Ramp.font(.thought))
            }
            if let cascade {
                let string = NSAttributedString(
                    string: text,
                    attributes: Theme.Ramp.attributes(
                        .thought, color: Theme.Color.secondaryLabel))
                if inked, let frame = cascade.aurora {
                    adopt(string)
                    textView.ink?.wave(frame)
                } else {
                    adopt(cascade.paint(string, settled: Theme.Color.secondaryLabel))
                }
                cascadeBase = (cascade.textRevision, true, string)
            } else {
                textView.text = text
            }
            textView.linkTextAttributes = [
                .foregroundColor: Theme.Color.secondaryLabel,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]
        } else if isUser {
            wearsAnswerStyle = false
            bubble.backgroundColor = Theme.Color.userBubble
            restyle(color: Theme.Color.onAccent)
            restyle(font: Theme.Ramp.font(.prompt))
            let words = NSMutableAttributedString(
                string: text,
                attributes: Theme.Ramp.attributes(.prompt, color: Theme.Color.onAccent))
            if let foldLine {
                words.append(Self.foldLine(foldLine.words, address: foldLine.address))
            }
            adopt(words)
            promptFitKey = PromptFit(
                text: text, fold: foldLine?.words, font: textView.font,
                padding: CGFloat(Theme.Chat.metrics.promptBubblePadding), width: 0)
            textView.linkTextAttributes = [.foregroundColor: Theme.Color.onAccent]
        } else {
            bubble.backgroundColor = .clear
            if !wearsAnswerStyle {
                restyle(color: Theme.Color.label)
                restyle(font: Theme.Ramp.font(.answer))
            }
            let rendered = clean.map { Self.marked(Self.rendered(text, color: Theme.Color.label), with: $0) }
                ?? Self.rendered(text, color: Theme.Color.label)
            if inked, let frame = cascade?.aurora {
                adopt(rendered)
                textView.ink?.wave(frame)
            } else {
                adopt(cascade.map { $0.paint(rendered, settled: Theme.Color.label) } ?? rendered)
            }
            if let cascade { cascadeBase = (cascade.textRevision, false, rendered) }
            if !wearsAnswerStyle {
                textView.linkTextAttributes = [
                    .foregroundColor: Theme.Color.accent,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ]
                wearsAnswerStyle = true
            }
        }
    }

    /// Sets the words' colour only when it differs: a text view lays every word it holds out again
    /// for each change of style, and a reused cell was restyled with the style it already wore,
    /// laying the previous row's words out twice before its own arrived.
    private func restyle(color: UIColor) {
        if textView.textColor != color { textView.textColor = color }
    }

    private func restyle(font: UIFont) {
        if textView.font != font { textView.font = font }
    }

    /// Plain words take the view's own font and colour, which are set for them whatever the view
    /// holds; the words the view holds from another row go first, so those sets cost nothing.
    private func emptyBeforeRestyling(for text: String) {
        if textView.textStorage.length > 0, textView.text != text { textView.text = nil }
    }

    /// The answer with its Clean mark after the last word: one glyph in the answer's own line, so a
    /// tidied reply is no taller than its words (`CleanMark`): the model's colour when a model wrote it,
    /// dimmed while it is still writing.
    private static func marked(_ words: NSAttributedString, with bar: CleanBar) -> NSAttributedString {
        let font = Theme.Ramp.font(.answer)
        let ink = (bar.writer == nil ? Theme.Color.tertiaryLabel : Theme.Color.special)
            .withAlphaComponent(bar.writing ? 0.45 : 1)
        guard let image = UIImage(
            systemName: CleanMark.symbol(bar),
            withConfiguration: UIImage.SymbolConfiguration(font: Theme.Ramp.font(.rowMeta)))?
            .withTintColor(ink, renderingMode: .alwaysOriginal)
        else { return words }
        let attachment = CleanMarkAttachment(
            image: image, tint: ink, address: CleanMark.address(bar), toggleTitle: bar.toggleTitle,
            symbol: CleanMark.symbol(bar), summary: CleanMark.spoken(bar))
        attachment.accessibilityLabel = CleanMark.spoken(bar)
        let lift = (font.capHeight - image.size.height) / 2
        attachment.bounds = CGRect(origin: CGPoint(x: 0, y: lift), size: image.size)
        let result = NSMutableAttributedString(attributedString: words)
        var tail = result.length > 0 ? result.attributes(at: result.length - 1, effectiveRange: nil) : [:]
        tail[.link] = nil
        tail[.attachment] = nil
        result.append(NSAttributedString(string: "\u{00A0}", attributes: tail))
        let glyph = NSMutableAttributedString(attachment: attachment)
        glyph.addAttributes(tail, range: NSRange(location: 0, length: glyph.length))
        result.append(glyph)
        return result
    }

    /// The line under a long prompt that opens or folds it: its words as a link on a line tall
    /// enough for a finger, because a link is pressed by its line and a line of small type is a
    /// smaller target than a hand is owed.
    private static func foldLine(_ words: String, address: URL) -> NSAttributedString {
        let font = Theme.Ramp.font(.rowStamp)
        let height = max(CGFloat(ChatChrome.chip(on: .touch).height), font.lineHeight)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = height
        paragraph.maximumLineHeight = height
        var line = Theme.Ramp.attributes(.rowStamp, color: Theme.Color.onAccent)
        line[.link] = address
        line[.paragraphStyle] = paragraph
        line[.baselineOffset] = (height - font.lineHeight) / 2
        return NSAttributedString(string: "\n" + words, attributes: line)
    }

    /// A frame of the wave. When the glyphs did not change, only colours move, so the storage is
    /// re-tinted in place and nothing re-measures; when text arrived, the full render lands at
    /// once. Either way the paragraph is measured once per arrival and never again.
    ///
    /// What the glyphs are is decided by `CascadeTail.textRevision`, never by reading the words:
    /// the answer is rendered and compared with the storage once per arrival, and every frame
    /// between two arrivals goes straight to the tail.
    func applyCascade(_ cascade: CascadeTail, text: String, reasoning: Bool) {
        let held = cascadeBase.flatMap {
            $0.revision == cascade.textRevision && $0.reasoning == reasoning ? $0 : nil
        }
        if let frame = cascade.aurora, let ink = textView.ink, ink.isEngaged {
            if held == nil {
                #if DEBUG
                    StreamBench.timed(StreamBench.arrival) { inkArrival(cascade, text: text, reasoning: reasoning) }
                #else
                    inkArrival(cascade, text: text, reasoning: reasoning)
                #endif
            }
            ink.wave(frame)
            return
        }
        if let held, textView.textStorage.length == held.text.length {
            textView.paintingColours {
                cascade.repaint(
                    textView.textStorage, base: held.text,
                    settled: reasoning ? Theme.Color.secondaryLabel : Theme.Color.label)
            }
            return
        }
        #if DEBUG
            StreamBench.timed(StreamBench.arrival) { applyArrival(cascade, text: text, reasoning: reasoning) }
        #else
            applyArrival(cascade, text: text, reasoning: reasoning)
        #endif
    }

    /// Words arriving while the GPU writes them: the storage takes the new words in their settled
    /// colours as an edit, and the shaders do the revealing, so nothing is painted clear or tinted.
    private func inkArrival(_ cascade: CascadeTail, text: String, reasoning: Bool) {
        contentChanged()
        let string =
            reasoning
            ? NSAttributedString(
                string: text, attributes: Theme.Ramp.attributes(.thought, color: Theme.Color.secondaryLabel))
            : Self.rendered(text, color: Theme.Color.label)
        adopt(string)
        cascadeBase = (cascade.textRevision, reasoning, string)
    }

    private func applyArrival(_ cascade: CascadeTail, text: String, reasoning: Bool) {
        contentChanged()
        if reasoning {
            let string = NSAttributedString(
                string: text,
                attributes: Theme.Ramp.attributes(.thought, color: Theme.Color.secondaryLabel))
            adopt(cascade.paint(string, settled: Theme.Color.secondaryLabel))
            cascadeBase = (cascade.textRevision, true, string)
            return
        }
        let rendered = Self.rendered(text, color: Theme.Color.label)
        if textView.textStorage.length == rendered.length,
            textView.textStorage.string == rendered.string
        {
            textView.paintingColours {
                cascade.repaint(textView.textStorage, base: rendered, settled: Theme.Color.label)
            }
        } else {
            adopt(cascade.paint(rendered, settled: Theme.Color.label))
        }
        cascadeBase = (cascade.textRevision, false, rendered)
    }

    /// Where the last written glyph ends, in this cell's coordinates — the bottom edge of the
    /// text the reader can actually see, read off the layout the row was measured with. The
    /// transcript follows this rather than the row's bottom, which is where the laid-out but
    /// still invisible remainder of the paragraph ends.
    func revealedBottom(_ revealed: Int) -> CGFloat {
        let storage = textView.textStorage
        let shown = min(max(revealed, 0), storage.length)
        var y = textView.textContainerInset.top
        if shown > 0 {
            let manager = textView.layoutManager
            let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: 0, length: shown),
                actualCharacterRange: nil)
            let rect = manager.boundingRect(forGlyphRange: glyphs, in: textView.textContainer)
            y += rect.maxY
        }
        return textView.convert(CGPoint(x: 0, y: y), to: contentView).y
    }

    /// How far past the last written glyph's line the follow aims: none as a line begins, the
    /// whole step to the next line's bottom as it ends, which is where the next line's first
    /// glyph puts the written end, so the aim never jumps. The written edge moves a line at a
    /// time, and a page that followed it stood still along a line and lurched as the next began;
    /// aiming into the next line by how far along this one the pen is, the page rises as steadily
    /// as the words are written. A blank line between paragraphs is written in an instant, so the
    /// line before it leads past it to the paragraph after, and the blank line itself is all lead.
    /// A last line with nothing laid out after it leads nowhere.
    func revealedLead(_ revealed: Int) -> CGFloat {
        let shown = min(max(revealed, 0), textView.textStorage.length)
        guard shown > 0 else { return 0 }
        let manager = textView.layoutManager
        let glyphs = manager.glyphRange(
            forCharacterRange: NSRange(location: 0, length: shown), actualCharacterRange: nil)
        let glyph = NSMaxRange(glyphs) - 1
        guard glyph >= 0, glyph < manager.numberOfGlyphs else { return 0 }
        let bottom = manager.boundingRect(
            forGlyphRange: NSRange(location: glyph, length: 1), in: textView.textContainer
        ).maxY
        var line = NSRange()
        manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &line)
        guard line.length > 0, let next = firstWrittenGlyph(after: line) else { return 0 }
        let nextBottom = manager.boundingRect(
            forGlyphRange: NSRange(location: next, length: 1), in: textView.textContainer
        ).maxY
        let along = isBlank(line) ? 1 : CGFloat(glyph + 1 - line.location) / CGFloat(line.length)
        return max(0, nextBottom - bottom) * min(max(along, 0), 1)
    }

    /// The first glyph of the first line after `line` that has something on it, looking a few
    /// lines ahead; nil when the layout ends first.
    private func firstWrittenGlyph(after line: NSRange) -> Int? {
        let manager = textView.layoutManager
        var next = NSMaxRange(line)
        for _ in 0..<4 {
            guard next < manager.numberOfGlyphs else { return nil }
            var following = NSRange()
            manager.lineFragmentRect(forGlyphAt: next, effectiveRange: &following)
            guard following.length > 0 else { return nil }
            if !isBlank(following) { return next }
            next = NSMaxRange(following)
        }
        return next < manager.numberOfGlyphs ? next : nil
    }

    /// Whether a line holds nothing but white space.
    private func isBlank(_ line: NSRange) -> Bool {
        let characters = textView.layoutManager.characterRange(forGlyphRange: line, actualGlyphRange: nil)
        let text = textView.textStorage.mutableString
        guard NSMaxRange(characters) <= text.length else { return false }
        return text.substring(with: characters).allSatisfy(\.isWhitespace)
    }

    /// Renders inline markdown (bold/italic/code/links) while preserving whitespace, and styles
    /// inline `code` spans with a monospaced font and a subtle fill.
    private static let renderCache: NSCache<NSString, NSAttributedString> = {
        let cache = NSCache<NSString, NSAttributedString>()
        cache.countLimit = 200
        return cache
    }()

    static func relieveRenderCache() {
        renderCache.removeAllObjects()
    }

    static func rendered(_ text: String, color: UIColor) -> NSAttributedString {
        let key = "\(text)#\(color.description)" as NSString
        if let cached = renderCache.object(forKey: key) { return cached }
        let base = Theme.Ramp.font(.answer)
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        let result: NSAttributedString
        if var attr = try? AttributedString(markdown: MarkdownBreaks.resolve(text), options: options) {
            attr.font = base
            attr.foregroundColor = color
            let headingFont = Theme.Ramp.font(.cardTitle)
            for run in attr.runs {
                if run.inlinePresentationIntent?.contains(.code) == true {
                    attr[run.range].font = Theme.Ramp.font(.code)
                    attr[run.range].backgroundColor = Theme.Color.reasoningBackground
                }
                var traits: UIFontDescriptor.SymbolicTraits = []
                if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                    traits.insert(.traitBold)
                }
                if run.inlinePresentationIntent?.contains(.emphasized) == true {
                    traits.insert(.traitItalic)
                }
                if !traits.isEmpty, run.inlinePresentationIntent?.contains(.code) != true {
                    attr[run.range].font = base.withTraits(traits)
                }
            }
            let mutable = NSMutableAttributedString(attr)
            Self.dropSpentIntents(mutable)
            mutable.addAttribute(
                .paragraphStyle, value: Self.prose(),
                range: NSRange(location: 0, length: mutable.length))
            var edits: [(range: NSRange, replacement: String)] = []
            var ruleLocations = Set<Int>()
            mutable.mutableString.enumerateSubstrings(
                in: NSRange(location: 0, length: mutable.length),
                options: .byLines
            ) { _, substringRange, paragraphRange, _ in
                let line = mutable.attributedSubstring(from: substringRange).string
                let marks = line.prefix(while: { $0 == "#" }).count
                if marks >= 1, marks <= 6, line.dropFirst(marks).hasPrefix(" ") {
                    let font = marks <= 2 ? Theme.Ramp.font(.headline) : headingFont
                    mutable.addAttribute(.font, value: font, range: substringRange)
                    edits.append(
                        (NSRange(location: substringRange.location, length: marks + 1), ""))
                    return
                }
                let trimmedStart = line.drop { $0 == " " }
                let indentDepth = line.count - trimmedStart.count
                if Self.isHorizontalRule(line) {
                    ruleLocations.insert(substringRange.location)
                    edits.append((substringRange, ""))
                } else if trimmedStart.hasPrefix("- ") || trimmedStart.hasPrefix("* ") {
                    let paragraph = Self.prose()
                    paragraph.firstLineHeadIndent = CGFloat(indentDepth) * 6
                    paragraph.headIndent = CGFloat(indentDepth) * 6 + 14
                    paragraph.paragraphSpacing = Self.listItemSpacing
                    mutable.addAttribute(.paragraphStyle, value: paragraph, range: paragraphRange)
                    let item = trimmedStart.dropFirst(2)
                    if let box = ["[ ] ": "☐  ", "[x] ": "☑  ", "[X] ": "☑  "]
                        .first(where: { item.hasPrefix($0.key) })
                    {
                        edits.append((
                            NSRange(location: substringRange.location + indentDepth, length: 6),
                            box.value
                        ))
                    } else {
                        edits.append((
                            NSRange(location: substringRange.location + indentDepth, length: 2),
                            indentDepth >= 2 ? "◦  " : "•  "
                        ))
                    }
                } else if let digits = Self.orderedListPrefixLength(trimmedStart) {
                    let paragraph = Self.prose()
                    paragraph.firstLineHeadIndent = CGFloat(indentDepth) * 6
                    paragraph.headIndent = CGFloat(indentDepth) * 6 + CGFloat(digits + 1) * 8
                    paragraph.paragraphSpacing = Self.listItemSpacing
                    mutable.addAttribute(.paragraphStyle, value: paragraph, range: paragraphRange)
                } else if trimmedStart.hasPrefix("> ") {
                    let paragraph = Self.prose()
                    paragraph.firstLineHeadIndent = 12
                    paragraph.headIndent = 12
                    mutable.addAttribute(.paragraphStyle, value: paragraph, range: paragraphRange)
                    mutable.addAttribute(
                        .foregroundColor, value: Theme.Color.secondaryLabel, range: substringRange)
                    edits.append((
                        NSRange(location: substringRange.location + indentDepth, length: 2), ""
                    ))
                }
            }
            for edit in edits.sorted(by: { $0.range.location > $1.range.location }) {
                if ruleLocations.contains(edit.range.location) {
                    mutable.replaceCharacters(in: edit.range, with: Self.rule(font: base))
                } else {
                    mutable.replaceCharacters(in: edit.range, with: edit.replacement)
                }
            }
            linkFilePaths(in: mutable)
            result = mutable
        } else {
            let mutable = NSMutableAttributedString(
                string: text, attributes: [.font: base, .foregroundColor: color])
            linkFilePaths(in: mutable)
            result = mutable
        }
        renderCache.setObject(result, forKey: key)
        return result
    }

    /// Takes the parser's inline intents off the words once they have been spent on fonts. Nothing
    /// reads them after that, and the storage cannot tell two renders' intents apart from a change:
    /// a growing answer was handed to the text view as changed from its first bold or `code` word on
    /// every arrival, and everything after that word was laid out again each time.
    private static func dropSpentIntents(_ text: NSMutableAttributedString) {
        text.removeAttribute(.inlinePresentationIntent, range: NSRange(location: 0, length: text.length))
    }

    /// The line a rule becomes: one attachment that is as wide as the line it stands on, so it is a
    /// full-width hairline in the separator colour at any width or type size.
    private static func rule(font: UIFont) -> NSAttributedString {
        NSAttributedString(
            attachment: HairlineAttachment(font: font),
            attributes: [.foregroundColor: Theme.Color.separator, .paragraphStyle: prose()])
    }

    /// A line of three or more dashes on its own, which is how a model draws a rule between
    /// sections.
    private static func isHorizontalRule(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.count >= 3 && trimmed.allSatisfy { $0 == "-" }
    }

    /// Every paragraph in an answer starts from the ramp's leading, so an indented list item is not
    /// set tighter than the prose above it merely for having asked to be indented.
    static func prose() -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = Typography.spec(.answer).lineHeight
        return paragraph
    }

    /// A list reads as a list when the gap between two items is bigger than the gap inside one.
    /// Equal spacing everywhere is what makes a wrapped item look like two items — the hanging
    /// indent says where an item continues, and this says where the next one starts.
    static let listItemSpacing: CGFloat = 3

    /// The digit count of a `1. ` / `12) ` ordered-list marker, or nil when
    /// the line is not a list item — used to hang wrapped lines past the number.
    private static func orderedListPrefixLength(_ line: Substring) -> Int? {
        let digits = line.prefix(while: \.isNumber)
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = line.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return digits.count
    }

    private static let filePathRegex = try? NSRegularExpression(
        pattern: "(?<![\\w/~.-])(~?/(?:[\\w.@%+-]+/)+[\\w.@%+-]+(:\\d+)?)")

    /// Absolute and home-relative paths in assistant prose become tappable
    /// links (`tailscode-path` scheme) so a mentioned file can be copied or
    /// dropped into the composer without hand-selecting text.
    static func pathActionURL(for path: String) -> URL? {
        var components = URLComponents()
        components.scheme = "tailscode-path"
        components.host = "path"
        components.queryItems = [URLQueryItem(name: "p", value: path)]
        return components.url
    }

    static func path(fromActionURL url: URL) -> String? {
        guard url.scheme == "tailscode-path" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "p" })?.value
    }

    private static func linkFilePaths(in text: NSMutableAttributedString) {
        guard let regex = filePathRegex, text.length <= 12_000, text.string.contains("/")
        else { return }
        let matches = regex.matches(
            in: text.string, range: NSRange(location: 0, length: text.length))
        for match in matches.reversed() {
            var range = match.range(at: 1)
            var hasLink = false
            text.enumerateAttribute(.link, in: range, options: []) { value, _, stop in
                if value != nil {
                    hasLink = true
                    stop.pointee = true
                }
            }
            guard !hasLink else { continue }
            var token = (text.string as NSString).substring(with: range)
            while let last = token.last, ".,;:)".contains(last) {
                token.removeLast()
                range.length -= 1
            }
            guard token.dropFirst().contains("/"), let url = pathActionURL(for: token) else { continue }
            text.addAttribute(.link, value: url, range: range)
        }
    }
}

/// The Clean mark's glyph, carrying the address its press is told by: an attachment rather than a
/// link, so the answer's link ink and underline never reach it.
final class CleanMarkAttachment: NSTextAttachment {
    let tint: UIColor
    let address: URL
    let toggleTitle: String
    let symbol: String
    let summary: String

    init(image: UIImage, tint: UIColor, address: URL, toggleTitle: String, symbol: String, summary: String) {
        self.tint = tint
        self.address = address
        self.toggleTitle = toggleTitle
        self.symbol = symbol
        self.summary = summary
        super.init(data: nil, ofType: nil)
        self.image = image
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

extension TextBubbleCell {
    /// A lead's task at the top of a peer's chat is drawn in the answer's grey, never as the
    /// person's own blue prompt (docs/model-swarm.md §5.3).
    func wearLeadTask() {
        bubble.backgroundColor = Theme.Color.assistantBubble
        guard let words = textView.attributedText?.mutableCopy() as? NSMutableAttributedString else { return }
        words.addAttribute(.foregroundColor, value: Theme.Color.label, range: NSRange(location: 0, length: words.length))
        textView.attributedText = words
        textView.linkTextAttributes = [.foregroundColor: Theme.Color.accent]
    }
}
