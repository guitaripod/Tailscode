import AppKit
import TailscodeCore

/// The lines of the `?` sheet and of the `:` line, drawn in one piece: there are well over a hundred of
/// them, and a view for each takes longer to lay out than the sheet takes to read.
@MainActor
final class KeySheetBody: NSView, KeyPieced {
    struct Line {
        let id: String
        let title: String
        /// A quieter word: the group a key belongs to, beside the title, or what a command does, under it.
        var note: String?
        var isNoteUnder = false
        let legends: [KeyLegend]
        /// How many of its keys are worth showing where there is room.
        var most = 3
        /// Whether choosing it does something, or it only says what a key means.
        let does: Bool
    }

    enum Block {
        case heading(String)
        case line(Line)
        case words(String)
    }

    private struct Placed {
        let line: Line?
        let frame: NSRect
        var texts: [(NSAttributedString, NSRect)]
        var runs: [(KeycapRun, NSPoint)] = []
    }

    private var placed: [Placed] = []
    private var under: String?
    private var tracking: NSTrackingArea?
    var onPress: ((String) -> Void)?
    /// Whether some line had too little room for its name beside its keys.
    private(set) var isCramped = false

    /// The line the keyboard is on.
    var chosen: String? {
        didSet { if chosen != oldValue { needsDisplay = true } }
    }

    override var isFlipped: Bool { true }

    private static let edge: CGFloat = 8
    private static let pad: CGFloat = 4

    /// Lays the blocks out in columns of the same width and says how high they stand.
    @discardableResult
    func lay(_ columns: [[Block]], width: CGFloat, apart: CGFloat) -> CGFloat {
        let count = CGFloat(max(1, columns.count))
        let wide = (width - apart * (count - 1)) / count
        placed = []
        isCramped = false
        var tallest: CGFloat = 0
        for (index, blocks) in columns.enumerated() {
            let x = CGFloat(index) * (wide + apart)
            var y: CGFloat = 0
            for block in blocks {
                let next = place(block, at: NSPoint(x: x, y: y), width: wide)
                placed.append(next)
                y = next.frame.maxY
            }
            tallest = max(tallest, y)
        }
        under = nil
        needsDisplay = true
        setFrameSize(NSSize(width: width, height: ceil(tallest)))
        return ceil(tallest)
    }

    private func place(_ block: Block, at corner: NSPoint, width: CGFloat) -> Placed {
        switch block {
        case .heading(let words):
            let text = Self.text(words, .sectionLabel, MacTheme.Color.secondaryLabel)
            let height = ceil(text.size().height)
            let above: CGFloat = corner.y > 0 ? MacTheme.Spacing.l : 0
            return Placed(
                line: nil, frame: NSRect(x: corner.x, y: corner.y, width: width, height: above + height + 3),
                texts: [(text, NSRect(x: corner.x + Self.edge, y: corner.y + above, width: width - Self.edge, height: height))])
        case .words(let words):
            let text = Self.text(words, .panelLabel, MacTheme.Color.secondaryLabel)
            let size = Self.size(of: text, in: width - Self.edge * 2)
            return Placed(
                line: nil, frame: NSRect(x: corner.x, y: corner.y, width: width, height: size.height + Self.pad * 2),
                texts: [(text, NSRect(x: corner.x + Self.edge, y: corner.y + Self.pad, width: size.width, height: size.height))])
        case .line(let line): return place(line, at: corner, width: width)
        }
    }

    /// One line, with as many of its keys as leave the name whole. The first one always shows, and a
    /// line that only says what keys mean shows them all.
    private func place(_ line: Line, at corner: NSPoint, width: CGFloat) -> Placed {
        let title = Self.text(line.title, .panelLabel, MacTheme.Color.label)
        let note = line.note.map { Self.text($0, .panelFootnote, MacTheme.Color.secondaryLabel) }
        let beside = line.isNoteUnder ? 0 : note.map { ceil($0.size().width) + 12 } ?? 0
        let wanted = ceil(title.size().width) + beside + 14
        let room = width - Self.edge * 2
        var runs: [KeycapRun] = []
        var keys: CGFloat = 0
        for (index, legend) in line.legends.prefix(line.most).enumerated() {
            let run = Keycaps.run(legend)
            let next = keys + run.size.width + (index > 0 ? 10 : 0)
            if index > 0, line.does, wanted + next > room { break }
            runs.append(run)
            keys = next
        }
        let words = max(60, room - keys - (keys > 0 ? 14 : 0) - beside)
        if words < min(ceil(title.size().width), 130 * MacTheme.UIScale.factor) { isCramped = true }
        let titleSize = Self.size(of: title, in: words)
        var noteSize = note.map { Self.size(of: $0, in: line.isNoteUnder ? words : beside) } ?? .zero
        if line.isNoteUnder, let note { noteSize.height = min(noteSize.height, ceil(note.size().height) * 2) }
        let text = titleSize.height + (line.isNoteUnder && note != nil ? noteSize.height + 1 : 0)
        let height = max(text, runs.map(\.size.height).max() ?? 0) + Self.pad * 2
        let frame = NSRect(x: corner.x, y: corner.y, width: width, height: ceil(height))
        let top = frame.midY - text / 2
        var placed = Placed(
            line: line, frame: frame,
            texts: [(title, NSRect(x: frame.minX + Self.edge, y: top, width: titleSize.width, height: titleSize.height))])
        var x = frame.maxX - Self.edge - keys
        if let note {
            let origin = line.isNoteUnder
                ? NSPoint(x: frame.minX + Self.edge, y: top + titleSize.height + 1)
                : NSPoint(x: x - (keys > 0 ? 14 : 0) - noteSize.width, y: frame.midY - noteSize.height / 2)
            placed.texts.append((note, NSRect(origin: origin, size: noteSize)))
        }
        for run in runs {
            placed.runs.append((run, NSPoint(x: x, y: (frame.midY - run.size.height / 2).rounded())))
            x += run.size.width + 10
        }
        return placed
    }

    private static func text(_ words: String, _ role: TypeRole, _ ink: NSColor) -> NSAttributedString {
        NSAttributedString(string: words, attributes: [.font: MacTheme.Ramp.font(role), .foregroundColor: ink])
    }

    private static func size(of text: NSAttributedString, in width: CGFloat) -> NSSize {
        let box = text.boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
        return NSSize(width: min(width, ceil(box.width) + 1), height: ceil(box.height))
    }

    func frame(of id: String) -> NSRect? { placed.first { $0.line?.id == id }?.frame }

    private func line(at point: NSPoint) -> Line? {
        placed.first { $0.line?.does == true && $0.frame.contains(point) }?.line
    }

    var keyPieces: [KeyPiece] {
        placed.compactMap { each in
            each.line.flatMap { $0.does ? KeyPiece(frame: each.frame, words: $0.title) : nil }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        for each in placed where each.frame.intersects(dirtyRect) {
            if let line = each.line, line.id == chosen || line.id == under {
                let isChosen = line.id == chosen
                (isChosen ? MacTheme.Color.accent.withAlphaComponent(0.24) : NSColor.labelColor.withAlphaComponent(0.07)).setFill()
                NSBezierPath(roundedRect: each.frame.insetBy(dx: 0, dy: 0.5), xRadius: 6, yRadius: 6).fill()
            }
            for (text, frame) in each.texts {
                text.draw(with: frame, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
            for (run, corner) in each.runs { run.draw(at: corner, in: dirtyRect) }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) { rest(on: line(at: convert(event.locationInWindow, from: nil))?.id) }

    override func mouseExited(with event: NSEvent) { rest(on: nil) }

    private func rest(on id: String?) {
        guard id != under else { return }
        under = id
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        guard let line = line(at: convert(event.locationInWindow, from: nil)) else { return }
        onPress?(line.id)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func isAccessibilityElement() -> Bool { false }

    /// Each line as a screen reader reads it, with its keys after its name.
    override func accessibilityChildren() -> [Any]? {
        placed.compactMap { each in
            guard let line = each.line else { return nil }
            let press: @MainActor () -> Void = { [weak self] in self?.onPress?(line.id) }
            let element = DrawnPart(
                each.frame, of: self, as: line.does ? .button : .staticText, press: line.does ? press : nil)
            element.setAccessibilityLabel(
                ([line.title, line.note].compactMap { $0 } + line.legends.map(\.spoken)).joined(separator: ", "))
            return element
        }
    }
}
