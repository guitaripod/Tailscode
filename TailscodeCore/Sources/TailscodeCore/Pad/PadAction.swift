import Foundation

/// Where a press of a button lands, which decides what it means.
public enum PadContext: String, CaseIterable, Sendable, Codable {
    /// A page of things to go to: Home, the chats, Settings.
    case list
    case chat
    /// Something that came up over the page: a sheet, a menu, a popover, a question of the app's own.
    case sheet
    /// Words are being written, or are written and wait to be sent.
    case writing
    /// The ring is on something an agent asks: an approval or a question.
    case asking
    case terminal
    case colosseum
    case raid

    public var title: String {
        switch self {
        case .list: return Localized.text("On a page")
        case .chat: return Localized.text("In a chat")
        case .sheet: return Localized.text("In a sheet or a menu")
        case .writing: return Localized.text("While writing")
        case .asking: return Localized.text("When an agent asks")
        case .terminal: return Localized.text("In the terminal")
        case .colosseum: return Localized.text("In the Colosseum")
        case .raid: return Localized.text("In the raid")
        }
    }
}

/// Everything a button can mean, told apart by what the person wants and not by which screen it is on.
public enum PadAction: String, CaseIterable, Sendable, Codable {
    case press
    case back
    case itemMenu
    /// The section, the chat, the pane or the room before this one, whichever the page is made of.
    case previous
    case next
    case pageUp
    case pageDown
    case nextPane
    case newChat
    case search
    case quickAsk
    case sidebar
    case settings
    case colosseum
    case help
    case write
    case talk
    case send
    case erase
    case newest
    case stop
    case model
    case moreEffort
    case lessEffort
    case deny
    case openChat
    case enter
    case interrupt
    case tab
    case escape
    case rally
    case resetView

    /// Whether it lasts as long as the button is down, and letting go is the other half of it.
    public var isHeldDown: Bool { self == .talk }

    /// Whether it comes again and again while the button is down. Between two rooms one press is one way.
    public func repeats(in context: PadContext) -> Bool {
        switch self {
        case .pageUp, .pageDown, .erase, .tab: return true
        case .previous, .next: return context != .colosseum && context != .raid
        default: return false
        }
    }

    /// What the bar of hints says of it: a word or two for what it does here.
    public func hint(in context: PadContext) -> String {
        switch self {
        case .press: return context == .colosseum || context == .raid ? Localized.text("Look closer") : Localized.text("Select")
        case .back: return context == .colosseum || context == .raid ? Localized.text("Leave") : Localized.text("Back")
        case .itemMenu: return Localized.text("Menu")
        case .previous, .next:
            switch context {
            case .chat, .asking: return Localized.text("Chats")
            case .colosseum, .raid: return Localized.text("Rooms")
            default: return Localized.text("Sections")
            }
        case .pageUp, .pageDown: return Localized.text("Page")
        case .nextPane: return Localized.text("Next pane")
        case .newChat: return Localized.text("New chat")
        case .search: return Localized.text("Search")
        case .quickAsk: return Localized.text("Quick ask")
        case .sidebar: return Localized.text("Side bar")
        case .settings: return Localized.text("Settings")
        case .colosseum: return context == .colosseum || context == .raid ? Localized.text("Close") : Localized.text("Colosseum")
        case .help: return Localized.text("Buttons")
        case .write: return Localized.text("Write")
        case .talk: return Localized.text("Talk")
        case .send: return Localized.text("Send")
        case .erase: return Localized.text("Delete a word")
        case .newest: return Localized.text("Newest")
        case .stop: return Localized.text("Stop")
        case .model: return Localized.text("Model")
        case .moreEffort: return Localized.text("More effort")
        case .lessEffort: return Localized.text("Less effort")
        case .deny: return Localized.text("Deny")
        case .openChat: return Localized.text("Open the chat")
        case .enter: return Localized.text("Return")
        case .interrupt: return "Ctrl+C"
        case .tab: return "Tab"
        case .escape: return "Esc"
        case .rally: return Localized.text("Rally")
        case .resetView: return Localized.text("Reset the view")
        }
    }
}

/// The groups the map is read in.
public enum PadGroup: String, CaseIterable, Sendable {
    case everywhere, pages, chat, writing, asking, terminal, arena

    public var title: String {
        switch self {
        case .everywhere: return Localized.text("Everywhere")
        case .pages: return Localized.text("Pages and lists")
        case .chat: return Localized.text("In a chat")
        case .writing: return Localized.text("While writing")
        case .asking: return Localized.text("When an agent asks")
        case .terminal: return Localized.text("In the terminal")
        case .arena: return Localized.text("In the Colosseum and the raid")
        }
    }
}

/// One thing a button can do: a name the file writes, where it means anything, and the buttons it comes on.
public struct PadDefinition: Sendable {
    public let id: String
    public let title: String
    public let action: PadAction
    public let group: PadGroup
    public let contexts: Set<PadContext>
    public let defaults: [String]
}

/// Every action a pad can reach, in one table that the reading of a press, the hints, the page in Settings
/// and the file are all made from.
public enum PadRegistry {
    public static let all: [PadDefinition] = [
        define("press", .press, .everywhere, Localized.text("Press what the ring is on"), except(.terminal), ["a"]),
        define("back", .back, .everywhere, Localized.text("Go back or close"), except(), ["b"]),
        define(
            "menu", .itemMenu, .everywhere, Localized.text("Open the menu of what the ring is on"), [.list, .chat, .sheet],
            ["x", "hold+a"]),
        define(
            "previous", .previous, .everywhere, Localized.text("The section, chat or room before"), except(.writing, .terminal), ["l1"]),
        define("next", .next, .everywhere, Localized.text("The section, chat or room after"), except(.writing, .terminal), ["r1"]),
        define("page.up", .pageUp, .everywhere, Localized.text("A page up"), [.list, .chat, .sheet, .asking, .terminal], ["l2"]),
        define("page.down", .pageDown, .everywhere, Localized.text("A page down"), [.list, .chat, .sheet, .asking, .terminal], ["r2"]),
        define("pane.next", .nextPane, .everywhere, Localized.text("Go to the next pane"), except(.sheet, .colosseum, .raid), ["l3"]),
        define("sidebar", .sidebar, .everywhere, Localized.text("Show or hide the side bar"), except(.sheet, .colosseum, .raid), ["menu"]),
        define("settings", .settings, .everywhere, Localized.text("Open Settings"), except(.sheet), ["hold+menu"]),
        define("colosseum", .colosseum, .everywhere, Localized.text("Open or leave the Colosseum"), except(), ["options"]),
        define("help", .help, .everywhere, Localized.text("Show what every button does here"), except(), ["hold+options"]),
        define("chat.new", .newChat, .pages, Localized.text("Start a new chat"), [.list], ["y"]),
        define("search", .search, .pages, Localized.text("Search"), [.list, .chat], ["share"]),
        define("quickAsk", .quickAsk, .pages, Localized.text("Quick ask"), [.list, .chat], ["p4"]),
        define("write", .write, .chat, Localized.text("Write a message"), [.chat, .asking, .terminal], ["y"]),
        define("talk", .talk, .chat, Localized.text("Talk for as long as it is held"), [.list, .chat, .asking, .writing], ["hold+y"]),
        define("newest", .newest, .chat, Localized.text("Go to the newest, or to what waits for you"), [.chat, .asking], ["r3"]),
        define("stop", .stop, .chat, Localized.text("Stop the running turn"), [.chat, .asking], ["hold+b"]),
        define("model", .model, .chat, Localized.text("Model and effort"), [.list, .chat, .writing], ["p3"]),
        define("effort.more", .moreEffort, .chat, Localized.text("More effort on the next send"), [.list, .chat, .writing], ["p1"]),
        define("effort.less", .lessEffort, .chat, Localized.text("Less effort on the next send"), [.list, .chat, .writing], ["p2"]),
        define("send", .send, .writing, Localized.text("Send"), [.writing], ["r2"]),
        define("erase", .erase, .writing, Localized.text("Take back a word"), [.writing], ["x"]),
        define("deny", .deny, .asking, Localized.text("Deny, or skip a question"), [.asking, .colosseum, .raid], ["x"]),
        define("terminal.enter", .enter, .terminal, Localized.text("Return"), [.terminal], ["a"]),
        define("terminal.interrupt", .interrupt, .terminal, Localized.text("Stop the command"), [.terminal], ["x"]),
        define("terminal.tab", .tab, .terminal, "Tab", [.terminal], ["r1"]),
        define("terminal.escape", .escape, .terminal, "Esc", [.terminal], ["l1"]),
        define("arena.chat", .openChat, .arena, Localized.text("Open the agent's chat"), [.colosseum, .raid], ["y"]),
        define("arena.view", .resetView, .arena, Localized.text("Put the view back"), [.colosseum, .raid], ["r3"]),
        define("raid.rally", .rally, .arena, Localized.text("Rally the raid"), [.raid], ["r2"]),
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func definition(_ id: String) -> PadDefinition? { byID[id] }
    public static func definition(of action: PadAction) -> PadDefinition? { all.first { $0.action == action } }

    private static func define(
        _ id: String, _ action: PadAction, _ group: PadGroup, _ title: String, _ contexts: Set<PadContext>, _ defaults: [String]
    ) -> PadDefinition {
        PadDefinition(id: id, title: title, action: action, group: group, contexts: contexts, defaults: defaults)
    }

    private static func except(_ left: PadContext...) -> Set<PadContext> { Set(PadContext.allCases).subtracting(left) }
}
