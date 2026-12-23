import AppKit
import ApplicationServices

/// A person at a Mac app, from outside it: reads what is on its windows and presses it through accessibility,
/// and types into whatever has the keyboard.
///
///     press <pid> tree | see <words> <seconds> | gone <words> <seconds> | under <answer> <words> <seconds>
///         | press <words> | into <words> | type <words> | return | box
@main
struct Press {
    static func main() {
        let said = CommandLine.arguments
        guard said.count > 2, let pid = pid_t(said[1]) else { return leave("usage: press <pid> <what> …", 2) }
        guard AXIsProcessTrusted() else { return leave("accessibility is not allowed here", 3) }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 5)
        let words = said.count > 3 ? said[3] : ""
        let seconds = said.count > 4 ? said.last.flatMap(Double.init) ?? 10 : 10
        switch said[2] {
        case "tree": walk(app) { element, depth in line(element).map { print(String(repeating: "  ", count: depth) + $0) } }
        case "see": wait(seconds, "“\(words)” is not on screen") { !named(words, in: app).isEmpty }
        case "gone": wait(seconds, "“\(words)” is still on screen") { named(words, in: app).isEmpty }
        case "under" where said.count > 4:
            wait(seconds, "“\(words)” cannot be read under “\(said[4])”") { stands(words, under: said[4], in: app) }
        case "press": push(words, in: app)
        case "into": enter(words, in: app)
        case "type": words.forEach { key($0, to: pid) }
        case "return": key("\r", code: 36, to: pid)
        case "box": print(box(in: app) ?? "")
        default: leave("no such thing: \(said[2])", 2)
        }
    }

    private static func leave(_ why: String, _ code: Int32) {
        FileHandle.standardError.write(Data((why + "\n").utf8))
        exit(code)
    }

    private static func wait(_ seconds: Double, _ otherwise: String, until truth: () -> Bool) {
        let deadline = Date().addingTimeInterval(seconds)
        while !truth() {
            guard Date() < deadline else { return leave(otherwise, 1) }
            usleep(100_000)
        }
    }

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var found: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &found) == .success ? found : nil
    }

    private static func words(of element: AXUIElement) -> [String] {
        [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute].compactMap { value(element, $0) as? String }
            .filter { !$0.isEmpty }
    }

    private static func role(_ element: AXUIElement) -> String { value(element, kAXRoleAttribute) as? String ?? "?" }

    private static func frame(_ element: AXUIElement) -> CGRect {
        var origin = CGPoint.zero, size = CGSize.zero
        if let found = value(element, kAXPositionAttribute) { AXValueGetValue(found as! AXValue, .cgPoint, &origin) }
        if let found = value(element, kAXSizeAttribute) { AXValueGetValue(found as! AXValue, .cgSize, &size) }
        return CGRect(origin: origin, size: size)
    }

    private static func line(_ element: AXUIElement) -> String? {
        let said = words(of: element).joined(separator: " | ").replacingOccurrences(of: "\n", with: " ")
        let place = frame(element).integral
        return "\(role(element)) [\(Int(place.minX)),\(Int(place.minY)) \(Int(place.width))x\(Int(place.height))] \(String(said.prefix(160)))"
    }

    private static func walk(_ element: AXUIElement, depth: Int = 0, _ visit: (AXUIElement, Int) -> Void) {
        guard depth < 60 else { return }
        visit(element, depth)
        for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] where role(child) != kAXMenuBarRole {
            walk(child, depth: depth + 1, visit)
        }
    }

    private static func named(_ said: String, in app: AXUIElement) -> [AXUIElement] {
        var found: [AXUIElement] = []
        walk(app) { element, _ in if words(of: element).contains(where: { $0.contains(said) }) { found.append(element) } }
        return found
    }

    /// Whether an answer can be read under the words it answers: the words stand there once, and both they and
    /// the first line of the answer, below them, are in the window. What is scrolled out of sight still has a
    /// place, outside the window, so being on the page is not enough.
    private static func stands(_ answer: String, under words: String, in app: AXUIElement) -> Bool {
        let asked = named(words, in: app).filter { self.words(of: $0) == [words] }.map(frame)
        let below = named(answer, in: app).map(frame).max { $0.minY < $1.minY }
        let window = (value(app, kAXWindowsAttribute) as? [AXUIElement])?.first.map(frame)
        guard asked.count == 1, let below, let window, asked[0].maxY <= below.minY else { return false }
        return [asked[0], below].allSatisfy { window.contains(CGPoint(x: $0.midX, y: $0.minY + 8)) }
    }

    private static func button(_ said: String, in app: AXUIElement) -> AXUIElement? {
        let pressable = named(said, in: app).filter { element in
            var names: CFArray?
            AXUIElementCopyActionNames(element, &names)
            return (names as? [String])?.contains(kAXPressAction) == true
        }
        return pressable.first { role($0) == kAXButtonRole } ?? pressable.first
    }

    /// A button that is gone by the time its press is over can no longer say how the press went, so its being
    /// gone is what says it.
    private static func push(_ said: String, in app: AXUIElement) {
        guard let pressed = button(said, in: app) else { return leave("nothing to press says “\(said)”", 1) }
        let answer = AXUIElementPerformAction(pressed, kAXPressAction as CFString)
        guard answer != .success, answer != .cannotComplete else { return }
        wait(5, "“\(said)” was not pressed: \(answer.rawValue)") { button(said, in: app) == nil }
    }

    /// Puts the keyboard into the box that says these words, as a click on it does.
    private static func enter(_ said: String, in app: AXUIElement) {
        guard let box = named(said, in: app).first(where: { role($0) == kAXTextAreaRole }) else {
            return leave("no box says “\(said)”", 1)
        }
        AXUIElementSetAttributeValue(box, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        wait(3, "the keyboard did not go into “\(said)”") { value(box, kAXFocusedAttribute) as? Bool == true }
    }

    private static func box(in app: AXUIElement) -> String? {
        guard let focused = value(app, kAXFocusedUIElementAttribute) else { return nil }
        let element = focused as! AXUIElement
        return "\(role(element)): \(value(element, kAXValueAttribute) as? String ?? "")"
    }

    private static func key(_ letter: Character, code: CGKeyCode = 0, to pid: pid_t) {
        let units = Array(String(letter).utf16)
        for isDown in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown) else { continue }
            if code == 0 { event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units) }
            event.flags = []
            event.postToPid(pid)
            usleep(15_000)
        }
    }
}
