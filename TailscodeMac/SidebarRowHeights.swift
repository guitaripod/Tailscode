import AppKit
import CodingAgentKit
import TailscodeCore

/// How tall each row of the chat list is, said before the table lays the row out and by the same
/// arithmetic the chat row places its words with.
///
/// The table used to measure every row from its cell (`usesAutomaticRowHeights`), and kept what it
/// measured under the row's index. A row whose news came or went, a chat that traded places with
/// another, a cell recycled by a scroll: each could leave a row with the height of other words,
/// which is a title crushed under the row above or a hollow row with nothing in its second line.
/// Here a chat row's height is a function of what it says and how wide it is (``SidebarRowMetrics``),
/// and the rare rows that are not chats are measured once on a cell nobody sees and kept against
/// what they say, so a height can never belong to a row it was not measured for.
@MainActor
final class SidebarRowHeights {
    /// How much narrower a row's cell is than the table, which the table's style decides. Learned
    /// from the first cell laid out; the guess is what the source list style insets on macOS 26.
    private(set) var inset: CGFloat = 32
    private var scale = MacTheme.UIScale.factor
    private var measuredWidth: CGFloat = 0
    private var keyed: [String: CGFloat] = [:]
    private var placed: [Int: (row: SidebarRow, height: CGFloat)] = [:]
    private let bench = NSTableView()

    /// The width a row's cell is laid out at in `table`.
    func cellWidth(in table: NSTableView) -> CGFloat {
        max(1, table.bounds.width - inset)
    }

    /// Takes the width a cell was actually laid out at, and says whether that changes what every
    /// row measures, which is when the table has to be asked for its heights again.
    func adopt(cellWidth: CGFloat, in table: NSTableView) -> Bool {
        let seen = (table.bounds.width - cellWidth).rounded()
        guard cellWidth > 0, abs(seen - inset) > 0.5 else { return false }
        inset = seen
        return true
    }

    func height(of row: SidebarRow, at index: Int, in table: NSTableView) -> CGFloat {
        let width = cellWidth(in: table)
        let factor = MacTheme.UIScale.factor
        if abs(width - measuredWidth) > 0.25 || factor != scale {
            measuredWidth = width
            scale = factor
            keyed.removeAll(keepingCapacity: true)
            placed.removeAll(keepingCapacity: true)
        }
        switch row {
        case .session(let model, _, let dress):
            return SidebarSessionCell.height(for: model, dress: dress, width: width)
        case .header, .missedHeader, .searchHeader:
            return remembered("header", row, width)
        case .missed:
            return remembered("missed", row, width)
        case .banner, .awaited, .backLink, .scopeLink, .scopeNew, .addMachine, .localChats, .more, .archived, .peerFold,
            .empty, .shippedHeader, .shippedOffer, .shippedInvite, .shippedNote:
            return remembered(String(describing: row), row, width)
        case .tab, .searchResult, .shipped:
            if let held = placed[index], held.row == row { return held.height }
            let height = measure(row, width)
            placed[index] = (row, height)
            return height
        }
    }

    private func remembered(_ key: String, _ row: SidebarRow, _ width: CGFloat) -> CGFloat {
        if let height = keyed[key] { return height }
        if keyed.count > 256 { keyed.removeAll(keepingCapacity: true) }
        let height = measure(row, width)
        keyed[key] = height
        return height
    }

    /// Lays a row that is not a chat out on a cell of its own at the width it will be drawn, the
    /// cell the table will be handed for it, so the two cannot disagree. Laid out once before it
    /// is asked, because a wrapping line knows how many lines it needs only after it has a width.
    private func measure(_ row: SidebarRow, _ width: CGFloat) -> CGFloat {
        let view = SidebarCellFactory.view(for: row, in: bench)
        view.translatesAutoresizingMaskIntoConstraints = false
        let wide = view.widthAnchor.constraint(equalToConstant: width)
        wide.isActive = true
        view.layoutSubtreeIfNeeded()
        let height = view.fittingSize.height
        wide.isActive = false
        view.translatesAutoresizingMaskIntoConstraints = true
        return max(1, ceil(height))
    }
}

/// The arithmetic of a chat row: the insets, the gaps, and the height of each of its lines, read
/// from the faces they are set in and kept per face. Both the cell placing its words and the
/// table asking how tall the row is read these, so a row is always as tall as it is laid out.
@MainActor
enum SidebarRowMetrics {
    static let gap: CGFloat = 2
    static let leading: CGFloat = 2
    static let trailing: CGFloat = 4
    /// The room before the time where it stands at the end of a line of words.
    static let ageGap: CGFloat = 6
    /// The room between a title and its marks.
    static let marksGap: CGFloat = 3

    /// The room above and below a row's words in one look.
    static func inset(_ preset: ChatRowPreset) -> CGFloat {
        (6 * CGFloat(preset.shape.air)).rounded(.up)
    }

    static func columnX(_ preset: ChatRowPreset) -> CGFloat {
        leading + SidebarSessionCell.stateColumn(preset) + 4
    }

    static func columnWidth(in width: CGFloat, preset: ChatRowPreset) -> CGFloat {
        max(0, width - columnX(preset) - trailing)
    }

    /// The face a title is set in, grown by the look that sets it larger.
    static func titleFont(_ emphasis: ChatRowInk.Emphasis, preset: ChatRowPreset) -> NSFont {
        let font = MacTheme.Ramp.font(ChatRowInk.titleRole(emphasis))
        let scale = CGFloat(preset.shape.type)
        guard scale != 1 else { return font }
        return NSFont(descriptor: font.fontDescriptor, size: (font.pointSize * scale).rounded()) ?? font
    }

    /// How wide a title draws on one line, with the padding its cell sets it in by.
    static func titleWidth(_ words: String, font: NSFont) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: font]).width) + labelPadding()
    }

    private struct TitleKey: Hashable {
        let words: String
        let font: String
        let size: CGFloat
        let width: Int
        let lines: Int
    }

    private static var titles: [TitleKey: CGFloat] = [:]
    private static let titleRuler: NSTextField = {
        let field = NSTextField(wrappingLabelWithString: "")
        field.isSelectable = false
        field.cell?.truncatesLastVisibleLine = true
        return field
    }()

    /// The height of a title that may wrap at this width, one line or as many as its look lets it take.
    static func titleHeight(_ words: String, font: NSFont, lines: Int, width: CGFloat) -> CGFloat {
        let line = lineHeight(font)
        guard lines > 1 else { return line }
        let key = TitleKey(
            words: words, font: font.fontName, size: font.pointSize, width: Int((width * 2).rounded()), lines: lines)
        if let height = titles[key] { return height }
        if titles.count > 1_024 { titles.removeAll(keepingCapacity: true) }
        titleRuler.font = font
        titleRuler.maximumNumberOfLines = lines
        titleRuler.stringValue = words
        let wrapped = titleRuler.cell?.cellSize(
            forBounds: NSRect(x: 0, y: 0, width: max(1, width), height: 10_000)).height ?? line
        let height = max(line, min(ceil(wrapped), line * CGFloat(lines)))
        titles[key] = height
        return height
    }

    private static var lines: [String: CGFloat] = [:]
    private static var news: [NewsKey: CGFloat] = [:]
    private static let ruler = NSTextField(labelWithString: "")
    private static let newsRuler: NSTextField = {
        let field = NSTextField(wrappingLabelWithString: "")
        field.isSelectable = false
        field.cell?.truncatesLastVisibleLine = true
        return field
    }()

    private struct NewsKey: Hashable {
        let news: ChatRowNews
        let lines: Int
        let width: Int
        let scale: CGFloat
    }

    /// The height of one line of a label set in `font`, as a label lays it out.
    static func lineHeight(_ font: NSFont) -> CGFloat {
        let key = "\(font.fontName)|\(font.pointSize)"
        if let height = lines[key] { return height }
        ruler.font = font
        ruler.stringValue = "Ag"
        let height = SidebarSessionCell.drawn(ruler).height
        lines[key] = height
        return height
    }

    /// The last line's height. The model chip is set in the line's own face, so a row with a chip
    /// and a row without stand the same height.
    static func detailHeight() -> CGFloat {
        lineHeight(MacTheme.Ramp.font(.panelFootnote))
    }

    /// How much wider a label draws than its words: the padding its cell sets them in by.
    static func labelPadding() -> CGFloat {
        if let padding = lines["padding"] { return padding }
        let face = MacTheme.Ramp.font(.panelFootnote)
        let words = NSAttributedString(string: "Tailscode", attributes: [.font: face])
        ruler.attributedStringValue = words
        let padding = max(0, (ruler.cell?.cellSize.width ?? 0) - words.size().width)
        lines["padding"] = padding
        return padding
    }

    private static var ages: [String: NSSize] = [:]

    /// The size the age's label draws a reading like "5h" at.
    static func ageSize(_ text: String, face: NSFont) -> NSSize {
        let key = "\(text)|\(face.pointSize)"
        if let size = ages[key] { return size }
        if ages.count > 512 { ages.removeAll(keepingCapacity: true) }
        ruler.font = face
        ruler.stringValue = text
        let size = SidebarSessionCell.drawn(ruler)
        ages[key] = size
        return size
    }

    /// Where a title's first baseline sits under the top of its label.
    static func baseline(title face: NSFont) -> CGFloat {
        let key = "title-baseline|\(face.fontName)|\(face.pointSize)"
        if let offset = lines[key] { return offset }
        ruler.font = face
        ruler.stringValue = "Ag"
        let offset = ruler.firstBaselineOffsetFromTop
        lines[key] = offset
        return offset
    }

    /// Where the age's baseline sits under the top of its label.
    static func baseline(age face: NSFont) -> CGFloat {
        let key = "age-baseline|\(face.pointSize)"
        if let offset = lines[key] { return offset }
        ruler.font = face
        ruler.stringValue = "5h"
        let offset = ruler.firstBaselineOffsetFromTop
        lines[key] = offset
        return offset
    }

    /// Where the last line's baseline sits under the top of its label. The model chip
    /// is set in the same face, so it does not move it.
    static func detailBaseline() -> CGFloat {
        let footnote = MacTheme.Ramp.font(.panelFootnote)
        let key = "detail-baseline|\(footnote.pointSize)"
        if let offset = lines[key] { return offset }
        ruler.attributedStringValue = NSAttributedString(string: "Ag", attributes: [.font: footnote])
        let offset = ruler.firstBaselineOffsetFromTop
        lines[key] = offset
        return offset
    }

    /// The news line's height at a column this wide: one line, or as many as a quoted answer
    /// may take in this look.
    static func newsHeight(_ said: ChatRowNews, preset: ChatRowPreset, width: CGFloat) -> CGFloat {
        let count = ChatRowInk.newsLines(said.voice, preset: preset)
        let key = NewsKey(
            news: said, lines: count, width: Int((width * 2).rounded()), scale: MacTheme.UIScale.factor)
        if let height = news[key] { return height }
        if news.count > 1_024 { news.removeAll(keepingCapacity: true) }
        let text = SidebarSessionCell.newsText(said, lines: count)
        newsRuler.maximumNumberOfLines = 1
        newsRuler.cell?.usesSingleLineMode = true
        newsRuler.cell?.lineBreakMode = .byTruncatingTail
        newsRuler.attributedStringValue = text
        let line = SidebarSessionCell.drawn(newsRuler).height
        var height = line
        if count > 1 {
            newsRuler.maximumNumberOfLines = count
            newsRuler.cell?.usesSingleLineMode = false
            newsRuler.cell?.lineBreakMode = .byWordWrapping
            newsRuler.attributedStringValue = text
            let wrapped = newsRuler.cell?.cellSize(
                forBounds: NSRect(x: 0, y: 0, width: max(1, width), height: 10_000)).height ?? line
            height = min(ceil(wrapped), line * CGFloat(count))
        }
        news[key] = height
        return height
    }
}
