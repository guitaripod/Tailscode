import AppKit
import TailscodeCore

/// A run of keys as they are printed on a keyboard: a small rounded plate per key, with the dim
/// words that join them ("then" between the keys of a sequence, "or" between two bindings) set
/// between. Measured once and drawn wherever it is wanted.
@MainActor
struct KeycapRun {
    enum Tone {
        case plain
        case warning
    }

    enum Item {
        case cap(String, Tone)
        case word(String)

        var text: String {
            switch self {
            case .cap(let legend, _): return legend
            case .word(let word): return word
            }
        }
    }

    private struct Placed {
        let item: Item
        let x: CGFloat
        let width: CGFloat
    }

    private static let gap: CGFloat = 4
    private static let padding: CGFloat = 6
    private let placed: [Placed]
    private let textHeight: CGFloat
    let size: NSSize
    let spoken: String

    init(_ items: [Item]) {
        let font = MacTheme.Ramp.font(.panelFootnote)
        var x: CGFloat = 0
        var run: [Placed] = []
        var height: CGFloat = 0
        for item in items {
            let measured = (item.text as NSString).size(withAttributes: [.font: font])
            height = max(height, ceil(measured.height))
            let width: CGFloat
            switch item {
            case .cap: width = max(ceil(measured.height) + 4, ceil(measured.width) + Self.padding * 2)
            case .word: width = ceil(measured.width)
            }
            run.append(Placed(item: item, x: x, width: width))
            x += width + Self.gap
        }
        placed = run
        textHeight = height
        size = NSSize(width: max(0, x - Self.gap), height: height + 4)
        spoken = items.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
    }

    func draw(at corner: NSPoint = .zero, in dirtyRect: NSRect) {
        let font = MacTheme.Ramp.font(.panelFootnote)
        let top = corner.y + (size.height - textHeight) / 2
        for each in placed where corner.x + each.x + each.width >= dirtyRect.minX && corner.x + each.x <= dirtyRect.maxX {
            switch each.item {
            case .word(let word):
                (word as NSString).draw(
                    at: NSPoint(x: corner.x + each.x, y: top),
                    withAttributes: [.font: font, .foregroundColor: MacTheme.Color.tertiaryLabel])
            case .cap(let legend, let tone):
                let warning = tone == .warning
                let plate = NSBezierPath(
                    roundedRect: NSRect(x: corner.x + each.x, y: corner.y, width: each.width, height: size.height)
                        .insetBy(dx: 0.5, dy: 0.5),
                    xRadius: 5, yRadius: 5)
                MacTheme.Color.canvasRaised.setFill()
                plate.fill()
                (warning ? MacTheme.Color.warning : MacTheme.Color.separator).setStroke()
                plate.lineWidth = 1
                plate.stroke()
                let measured = (legend as NSString).size(withAttributes: [.font: font])
                (legend as NSString).draw(
                    at: NSPoint(x: corner.x + each.x + (each.width - measured.width) / 2, y: top),
                    withAttributes: [
                        .font: font,
                        .foregroundColor: warning ? MacTheme.Color.warning : MacTheme.Color.label,
                    ])
            }
        }
    }
}

/// A run of keys as a view: one view for the whole run, drawn in one pass, because a settings page
/// carries well over a hundred of them and a plate that is a view with constraints of its own made
/// the page cost several hundred milliseconds to lay out.
@MainActor
final class KeycapView: NSView {
    private let run: KeycapRun

    init(_ items: [KeycapRun.Item]) {
        run = KeycapRun(items)
        super.init(frame: NSRect(origin: .zero, size: run.size))
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(run.spoken)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { run.size }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        run.draw(at: NSPoint(x: 0, y: (bounds.height - run.size.height) / 2), in: dirtyRect)
    }
}

/// The runs of caps the keyboard page and the capture sheet both draw a binding with, so a key
/// reads the same where it is listed and where it is changed.
@MainActor
enum Keycaps {
    private static func items(for chord: KeyChord) -> [KeycapRun.Item] {
        chord.caps(on: .apple).map { .cap($0, .plain) }
    }

    private static func items(for chords: [KeyChord]) -> [KeycapRun.Item] {
        var run: [KeycapRun.Item] = []
        for (index, each) in chords.enumerated() {
            if index > 0 { run.append(.word(Localized.text("then"))) }
            run += items(for: each)
        }
        return run
    }

    /// One binding: a single chord, or two with "then" between them. A spec nothing can read is
    /// shown as it was written, in the warning tone, so a hand-edited file never hides a key that
    /// the page cannot draw.
    static func key(_ key: ShortcutKey) -> KeycapView {
        guard key.isReadable else { return KeycapView([.cap(key.spec, .warning)]) }
        return KeycapView(items(for: key.chords))
    }

    /// Every key an action answers to, with "or" between them, or a dim "Not set".
    static func keys(_ keys: [ShortcutKey]) -> KeycapView {
        guard !keys.isEmpty else { return KeycapView([.word(Localized.text("Not set"))]) }
        var run: [KeycapRun.Item] = []
        for (index, each) in keys.enumerated() {
            if index > 0 { run.append(.word(Localized.text("or"))) }
            run += each.isReadable ? items(for: each.chords) : [.cap(each.spec, .warning)]
        }
        return KeycapView(run)
    }

    /// The caps of chords that are still being pressed, before any binding exists.
    static func pressed(_ chords: [KeyChord]) -> KeycapView {
        KeycapView(items(for: chords))
    }

    /// Different keys for the same thing, side by side.
    static func either(_ chords: [KeyChord]) -> KeycapView {
        KeycapView(Array(chords.map(items(for:)).joined(separator: [.word(Localized.text("or"))])))
    }

    /// A legend of the key sheet: the caps of each stroke together, a little room between strokes, and a
    /// dash to the last key of a numbered run.
    static func run(_ legend: KeyLegend) -> KeycapRun {
        let strokes = legend.strokes.map { $0.map { KeycapRun.Item.cap($0, .plain) } }
        let last: [KeycapRun.Item] = legend.through.map { [.word("–"), .cap($0, .plain)] } ?? []
        return KeycapRun(Array(strokes.joined(separator: [.word("")])) + last)
    }
}
