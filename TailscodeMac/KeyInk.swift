import AppKit
import TailscodeCore

/// Something drawn only to be looked past, which a key may lie on: it hides nothing there is to read.
@MainActor
protocol KeyBackdrop: NSView {}

extension HorizonSunsView: KeyBackdrop {}
extension ProjectionView: KeyBackdrop {}

/// A solid ground over whatever the window drew before it: what it hides is nothing a key has to keep off.
@MainActor
protocol KeyCover: NSView {}

extension SheetCanvas: KeyCover {}

/// Where the words and pictures around a control are, so its key is set down beside them and never on
/// them, and where the other controls are, one of which it would seem to belong to.
@MainActor
enum KeyInk {
    /// How far around a control its key can end up.
    private static let reach = 24.0

    static func near(_ frames: [SplitRect], in window: NSWindow, on overlay: KeyOverlay) -> KeyCapLayout.Ground {
        guard let root = KeyFinder.root(of: window), !frames.isEmpty else { return KeyCapLayout.Ground() }
        let near = frames.map {
            SplitRect(x: $0.x - reach, y: $0.y - reach, width: $0.width + reach * 2, height: $0.height + reach * 2)
        }
        var ground = KeyCapLayout.Ground()
        collect(root, near, overlay, &ground)
        return ground
    }

    private static func collect(
        _ view: NSView, _ near: [SplitRect], _ overlay: KeyOverlay, _ ground: inout KeyCapLayout.Ground
    ) {
        guard !view.isHidden, view.alphaValue > 0.05, !(view is KeyOverlay), !(view is KeyBackdrop) else { return }
        guard (view as? SheetView)?.interactive != false else { return }
        let seen = view.seenRect
        if !view.bounds.isEmpty {
            guard !seen.isEmpty else { return }
            let place = overlay.place(view.convert(seen, to: nil))
            guard near.contains(where: { meets($0, place) }) else { return }
            if view is KeyCover { ground.hide(under: place) }
            if view is NSButton || view is PressSurface { ground.controls.append(place) }
        }
        if let drawn = drawn(by: view)?.intersection(seen), !drawn.isEmpty {
            let place = overlay.place(view.convert(drawn, to: nil))
            if near.contains(where: { meets($0, place) }) { ground.words.append(place) }
        }
        for each in view.subviews { collect(each, near, overlay, &ground) }
    }

    private static func meets(_ one: SplitRect, _ other: SplitRect) -> Bool {
        one.x < other.maxX && other.x < one.maxX && one.y < other.maxY && other.y < one.maxY
    }

    /// The part of a view that is there to be read or seen, in its own coordinates.
    private static func drawn(by view: NSView) -> NSRect? {
        switch view {
        case let field as NSTextField: return words(of: field)
        case let text as NSTextView: return words(of: text)
        case is NSImageView: return view.bounds
        case let button as NSButton: return face(of: button)
        case is NSSegmentedControl, is NSSwitch, is NSSlider: return view.bounds
        default: return view.subviews.isEmpty && draws(view) && view.bounds.height < 60 ? view.bounds : nil
        }
    }

    private static func words(of field: NSTextField) -> NSRect? {
        let words = field.attributedStringValue.length > 0 ? field.attributedStringValue : field.placeholderAttributedString
        guard let size = words?.size() ?? field.placeholderString.map({ $0.size(withAttributes: [.font: field.font as Any]) }),
            size.width > 0
        else { return nil }
        let room = field.cell?.drawingRect(forBounds: field.bounds) ?? field.bounds
        let width = min(size.width + 4, room.width)
        guard size.width <= room.width else { return room }
        switch field.alignment {
        case .center: return NSRect(x: room.midX - width / 2, y: room.minY, width: width, height: room.height)
        case .right: return NSRect(x: room.maxX - width, y: room.minY, width: width, height: room.height)
        default: return NSRect(x: room.minX, y: room.minY, width: width, height: room.height)
        }
    }

    /// The lines of a text view that hold something, each as wide as its words.
    private static func words(of text: NSTextView) -> NSRect? {
        guard let storage = text.textStorage, storage.length > 0, let window = text.window else { return nil }
        let on = text.firstRect(forCharacterRange: NSRange(location: 0, length: min(storage.length, 400)), actualRange: nil)
        let first = text.convert(window.convertFromScreen(on), from: nil)
        let used = text.textLayoutManager?.usageBoundsForTextContainer ?? text.bounds
        guard used.height > first.height * 1.5 else { return first }
        return used.offsetBy(dx: text.textContainerOrigin.x, dy: text.textContainerOrigin.y)
    }

    /// A button's title and picture, without the room around them.
    private static func face(of button: NSButton) -> NSRect? {
        guard let cell = button.cell as? NSButtonCell else { return button.bounds }
        let title = button.attributedTitle.size()
        let picture = button.image?.size ?? .zero
        let hasWords = button.imagePosition != .imageOnly && title.width > 0
        guard hasWords || picture.width > 0 else { return nil }
        let isStacked = button.imagePosition == .imageAbove || button.imagePosition == .imageBelow
        let width = isStacked
            ? max(hasWords ? title.width : 0, picture.width) : (hasWords ? title.width : 0) + picture.width + (hasWords && picture.width > 0 ? 6 : 0)
        let height = max(hasWords ? title.height : 0, picture.height)
        let room = cell.drawingRect(forBounds: button.bounds)
        let isLeading = button.alignment == .left && hasWords
        return NSRect(
            x: isLeading ? room.minX : button.bounds.midX - width / 2, y: button.bounds.midY - height / 2,
            width: min(width, button.bounds.width), height: min(height, button.bounds.height))
    }

    private static var painters: [ObjectIdentifier: Bool] = [:]

    /// Whether the app draws this kind of view itself.
    private static func draws(_ view: NSView) -> Bool {
        let kind = ObjectIdentifier(type(of: view))
        if let known = painters[kind] { return known }
        let draws = KeyFinder.isWrittenHere(#selector(NSView.draw(_:)), by: type(of: view))
        painters[kind] = draws
        return draws
    }
}
