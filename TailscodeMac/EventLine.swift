import AppKit

/// Who is asked about a key or a press before the window it is meant for. AppKit asks its own local
/// monitors in no order at all, and in another one every launch, so a sheet that closes on Escape and
/// the window under it would each win on some days. Here the newest is asked first: what opened last is
/// what a key is about.
@MainActor
enum EventLine {
    /// One place in the line, kept for as long as it is to be asked.
    final class Reader {
        fileprivate let kinds: NSEvent.EventTypeMask
        fileprivate let isAhead: Bool
        fileprivate let read: (NSEvent) -> NSEvent?

        fileprivate init(kinds: NSEvent.EventTypeMask, isAhead: Bool, read: @escaping (NSEvent) -> NSEvent?) {
            self.kinds = kinds
            self.isAhead = isAhead
            self.read = read
        }
    }

    private static var readers: [Reader] = []
    private static var monitor: Any?

    /// Asks `read` about every key, press or scroll of these kinds, which hands back the ones it has no
    /// use for. `ahead` is for what has to be asked before any sheet or popover, however late that
    /// opened: letters over a window, a field that is recording a key.
    static func add(
        _ kinds: NSEvent.EventTypeMask, ahead: Bool = false, _ read: @escaping (NSEvent) -> NSEvent?
    ) -> Reader {
        let reader = Reader(kinds: kinds, isAhead: ahead, read: read)
        readers.append(reader)
        if monitor == nil { monitor = NSEvent.addLocalMonitorForEvents(matching: everyKind) { ask($0) } }
        return reader
    }

    static func remove(_ reader: Any?) {
        guard let reader = reader as? Reader else { return }
        readers.removeAll { $0 === reader }
    }

    /// Everything anyone in the line reads, for the one monitor that stands for all of them.
    private static let everyKind: NSEvent.EventTypeMask = [
        .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
    ]

    /// What is left of an event once everyone in the line has been asked. One of them can open or close
    /// what another belongs to, so each is asked only while it still has its place.
    static func ask(_ event: NSEvent) -> NSEvent? {
        let kind = NSEvent.EventTypeMask(type: event.type)
        let asked = readers.reversed().filter { $0.kinds.contains(kind) }
        let about = event.type == .keyDown ? named(event) : event
        for reader in asked.filter(\.isAhead) + asked.filter({ !$0.isAhead })
        where readers.contains(where: { $0 === reader }) {
            if reader.read(about) == nil { return nil }
        }
        return event
    }

    /// The key as one of the popover it is pressed in. The system says every key is for the window a
    /// popover came out of, and lends that window the popover's own first responder, so whoever goes by
    /// the event's window would take it for a key of the window behind.
    private static func named(_ event: NSEvent) -> NSEvent {
        guard let window = event.window, window.keyboardHolder !== window else { return event }
        return NSEvent.keyEvent(
            with: event.type, location: event.locationInWindow, modifierFlags: event.modifierFlags,
            timestamp: event.timestamp, windowNumber: window.keyboardHolder.windowNumber, context: nil,
            characters: event.characters ?? "", charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
            isARepeat: event.isARepeat, keyCode: event.keyCode) ?? event
    }
}

extension NSWindow {
    /// The window what is typed here goes to: this one, or a popover over it that has the keyboard.
    var keyboardHolder: NSWindow { (firstResponder as? NSView)?.window ?? self }
}
