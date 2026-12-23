import Foundation

/// What a browser slot is pointed at. Typed the way people type addresses — a bare host, a port on
/// this machine, a path, or words to look up — because a pane that only accepts perfect URLs makes
/// its owner do the browser's job.
public enum WebTarget: Sendable, Equatable, Hashable, Codable {
    case page(String)
    case search(String)

    public static func classify(_ input: String) -> WebTarget? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("http://") || text.hasPrefix("https://") || text.hasPrefix("file://") {
            return .page(text)
        }
        if let port = localPort(text) { return .page(port) }
        if text.hasPrefix("/") || text.hasPrefix("~") { return .page("file://\(expand(text))") }
        if isHost(text) { return .page("https://\(text)") }
        return .search(text)
    }

    /// What the pane actually opens.
    public var url: String {
        switch self {
        case .page(let url): return url
        case .search(let words): return "https://duckduckgo.com/?q=\(Self.encode(words))"
        }
    }

    /// What a layout snapshot keeps. A slot restores the page it ended on, so what is persisted is
    /// always a real address — a search that has already been run is the page it produced.
    public var address: String { url }

    public var label: String {
        switch self {
        case .page(let url): return Self.shortened(url)
        case .search(let words): return words
        }
    }

    private static func localPort(_ text: String) -> String? {
        if text.hasPrefix(":"), let port = Int(text.dropFirst().prefix(while: \.isNumber)),
            port > 0, port < 65536
        {
            let rest = text.dropFirst().drop(while: \.isNumber)
            return "http://localhost:\(port)\(rest)"
        }
        let hosts = ["localhost", "127.0.0.1", "0.0.0.0", "[::1]"]
        for host in hosts where text == host || text.hasPrefix("\(host):") || text.hasPrefix("\(host)/") {
            return "http://\(text)"
        }
        return nil
    }

    private static func isHost(_ text: String) -> Bool {
        guard !text.contains(" ") else { return false }
        let host = text.split(separator: "/", maxSplits: 1).first.map(String.init) ?? text
        guard host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return false }
        let tail = host.split(separator: ".").last.map(String.init) ?? ""
        return tail.count >= 2 && tail.allSatisfy { $0.isLetter || $0.isNumber }
    }

    private static func expand(_ path: String) -> String {
        guard path.hasPrefix("~") else { return path }
        return NSString(string: path).expandingTildeInPath
    }

    private static func encode(_ words: String) -> String {
        words.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? words
    }

    private static func shortened(_ url: String) -> String {
        let stripped = url
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "www.", with: "")
        return stripped.count > 48 ? String(stripped.prefix(47)) + "…" : stripped
    }
}

public enum WebSlotPhase: Sendable, Equatable {
    case asking
    case loading(Double)
    case showing
    case failed(String)
}

/// The browser slot's model, toolkit-free: what it points at, what it is doing, and every word the
/// two desktops draw around it. The engine differs per platform — WebKitGTK on one, WKWebView on
/// the other — but the pane behaves identically, which is what parity judges.
public struct WebSlot: Sendable, Equatable {
    public private(set) var target: WebTarget?
    /// How the page is doing, whether or not an address is being asked for over it.
    private var page: WebSlotPhase
    private var asks: Bool
    public private(set) var pageTitle: String?
    public private(set) var currentURL: String?
    public var draft: String
    public var canGoBack: Bool
    public var canGoForward: Bool
    public var zoom: Double
    /// Whether something in the page fills the screen, which has every key until it is left.
    public var isFullscreen = false

    public init(target: WebTarget? = nil) {
        self.target = target
        page = .loading(0)
        asks = target == nil
        draft = ""
        canGoBack = false
        canGoForward = false
        zoom = 1
    }

    public mutating func point(at target: WebTarget) {
        self.target = target
        page = .loading(0)
        asks = false
        pageTitle = nil
        currentURL = target.url
        draft = ""
    }

    public mutating func progress(_ fraction: Double) {
        guard case .failed = page else {
            page = fraction >= 1 ? .showing : .loading(max(0, min(1, fraction)))
            return
        }
    }

    public mutating func arrived(url: String?, title: String?) {
        if let url, !url.isEmpty { currentURL = url }
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        pageTitle = (trimmed?.isEmpty ?? true) ? nil : trimmed
        page = .showing
    }

    public mutating func failed(_ reason: String) {
        page = .failed(reason)
        asks = false
    }

    /// Back to the address bar with what it is showing already in it, so a typo is an edit.
    public mutating func ask() {
        draft = currentURL ?? target?.label ?? draft
        asks = true
    }

    /// Back to the page the address was asked over, when there is one.
    public mutating func stopAsking() {
        guard target != nil else { return }
        draft = ""
        asks = false
    }

    public var phase: WebSlotPhase { asks ? .asking : page }

    public var isAsking: Bool { asks }

    /// The page stopped coming in because a hand asked it to: what there is of it is what it shows.
    public mutating func stopped() {
        if isLoading { page = .showing }
    }

    public var isLoading: Bool {
        if case .loading = page { return true }
        return false
    }

    /// Whether the address is what the pane shows, asked for or over a page that would not open.
    public var showsAddress: Bool {
        if case .failed = page { return true }
        return asks
    }

    /// What a key does to the pane as it is now. While an address is typed the keys are the field's, and
    /// while one is asked for there is no page to move, stop or zoom. A page that has the keyboard has every
    /// plain key too, and Escape goes one step at a time: it stops what is still coming in, goes back to the
    /// page an address was asked over, and takes the keyboard out of the page.
    public func command(for chord: KeyChord, from keyboard: WebKeyboard, on platform: SummonPlatform = .here) -> WebCommand? {
        if keyboard == .page, isFullscreen || WebCommand.isThePages(chord, on: platform) { return .own }
        guard let command = WebCommand.command(for: chord) else { return nil }
        switch command {
        case .stop where asks: return target == nil ? nil : .page
        case .stop where keyboard == .address: return nil
        case .stop: return isLoading ? .stop : keyboard == .page ? .leave : nil
        case .address: return keyboard == .address ? nil : .address
        case .reload: return asks ? nil : .reload
        default: return asks || keyboard == .address ? nil : command
        }
    }

    /// What the identity strip says: the page's own title once it has one, its address until then.
    public var title: String {
        if let pageTitle { return pageTitle }
        if let currentURL { return WebTarget.page(currentURL).label }
        if let target { return target.label }
        return Localized.text("Browse")
    }

    public var subtitle: String {
        switch phase {
        case .asking: return Localized.text("Nothing open")
        case .loading(let fraction):
            return Localized.text("Loading %@%%", "\(Int(fraction * 100))")
        case .showing:
            guard let currentURL else { return "" }
            return WebTarget.page(currentURL).label
        case .failed(let reason): return reason
        }
    }

    public var prompt: String { Localized.text("Address, or words to look up") }

    public var hint: String {
        Localized.text(
            "enter opens · ctrl+l address · alt+←→ history · ctrl+r reloads · ctrl+w c closes")
    }
}

/// Where the keyboard is while the pane in use is one that browses.
public enum WebKeyboard: Sendable, Equatable {
    /// In the field its address is typed into.
    case address
    /// In the page itself, whose fields, links and own shortcuts have every plain key.
    case page
    /// With the app, whose keys are commands.
    case commands
}

/// What a keystroke means inside a browsing pane. Deliberately narrow: a page takes the keyboard,
/// so only chords a browser owns are claimed here and every plain key goes to the page.
public enum WebCommand: Sendable, Equatable {
    case back
    case forward
    case reload
    case stop
    case address
    /// Back to the page an address was asked over.
    case page
    /// Out of the page, back to the app's own keys.
    case leave
    /// The page's own, whatever the app would do with it.
    case own
    case zoomIn
    case zoomOut
    case zoomReset

    public static func command(for chord: KeyChord) -> WebCommand? {
        if chord.alt, !chord.control {
            switch chord.keyval {
            case 0xFF51: return .back
            case 0xFF53: return .forward
            default: return nil
            }
        }
        if chord.control, !chord.alt {
            guard let character = Keymap.scalar(chord.keyval) else { return nil }
            switch character {
            case "r": return .reload
            case "l": return .address
            case "+", "=": return .zoomIn
            case "-": return .zoomOut
            case "0": return .zoomReset
            default: return nil
            }
        }
        guard !chord.control, !chord.alt else { return nil }
        switch chord.keyval {
        case 0xFFC2: return .reload
        case Keymap.escape: return .stop
        default: return nil
        }
    }

    /// What a page keeps although the app or a browser has a use for it: Tab, which walks its links and
    /// fields, and on a Mac the arrows Option moves by a word while something is written there.
    static func isThePages(_ chord: KeyChord, on platform: SummonPlatform) -> Bool {
        guard !chord.control else { return false }
        return chord.alt ? platform == .apple : chord.keyval == Keymap.tab
    }

    /// The zoom a step lands on, kept here so both desktops step the same amounts and stop at the
    /// same ends rather than each inventing a ladder.
    public static func zoom(_ current: Double, _ command: WebCommand) -> Double {
        switch command {
        case .zoomIn: return min(3.0, (current * 1.1).rounded(toPlaces: 2))
        case .zoomOut: return max(0.4, (current / 1.1).rounded(toPlaces: 2))
        case .zoomReset: return 1
        default: return current
        }
    }
}

extension Double {
    fileprivate func rounded(toPlaces places: Int) -> Double {
        let factor = Foundation.pow(10.0, Double(places))
        return (self * factor).rounded() / factor
    }
}
