import Foundation

/// One part of the app as somebody meets it, which the guide explains once: why it is there and
/// what it cannot do. Every capability belongs to one (``AppCapability/guideArea``), so a feature
/// cannot be added without saying where its reason and its limits are told.
public enum FeatureArea: String, CaseIterable, Sendable {
    case deviceChat
    case chats
    case reading
    case approvals
    case ironwit
    case clean
    case search
    case localChats
    case composer
    case models
    case yourModel
    case quickAsk
    case voice
    case schedules
    case machines
    case updates
    case files
    case terminal
    case masters
    case delegate
    case colosseum
    case notifications
    case widgets
    case usage
    case journal
    case carMode
    case livePreview
    case studio
    case panes
    case keyboard
    case look
    case systemDoors
    case demo
    case pro
    case feedback
    case extras

    public enum Group: CaseIterable, Sendable {
        case chats, writing, machines, watching, making, app

        public var title: String {
            switch self {
            case .chats: Localized.text("Chats")
            case .writing: Localized.text("Asking")
            case .machines: Localized.text("Machines and work")
            case .watching: Localized.text("Keeping an eye on it")
            case .making: Localized.text("Making things")
            case .app: Localized.text("This app")
            }
        }

        public var areas: [FeatureArea] {
            switch self {
            case .chats: [.deviceChat, .chats, .reading, .approvals, .ironwit, .clean, .search, .localChats]
            case .writing: [.composer, .models, .yourModel, .quickAsk, .voice, .schedules]
            case .machines: [.machines, .updates, .files, .terminal, .masters, .delegate]
            case .watching: [.colosseum, .journal, .notifications, .widgets, .usage, .carMode]
            case .making: [.livePreview, .studio]
            case .app: [.panes, .keyboard, .look, .systemDoors, .demo, .pro, .feedback, .extras]
            }
        }
    }

    /// The SF Symbol an Apple client draws beside the title.
    public var symbol: String {
        switch self {
        case .deviceChat: "cpu"
        case .chats: "bubble.left.and.bubble.right"
        case .reading: "text.alignleft"
        case .approvals: "checkmark.shield"
        case .ironwit: "list.bullet.rectangle"
        case .clean: "scissors"
        case .search: "magnifyingglass"
        case .localChats: "folder"
        case .composer: "square.and.pencil"
        case .models: "slider.horizontal.3"
        case .yourModel: "house"
        case .quickAsk: "questionmark.bubble"
        case .voice: "mic"
        case .schedules: "clock"
        case .machines: "server.rack"
        case .updates: "arrow.down.circle"
        case .files: "doc.text.magnifyingglass"
        case .terminal: "terminal"
        case .masters: "graduationcap"
        case .delegate: "arrow.triangle.branch"
        case .colosseum: "person.3"
        case .notifications: "bell"
        case .widgets: "square.grid.2x2"
        case .usage: "gauge.with.needle"
        case .journal: JournalWords.symbol
        case .carMode: "car"
        case .livePreview: "play.rectangle"
        case .studio: StudioEntryPoint.symbol
        case .panes: "rectangle.split.2x1"
        case .keyboard: "keyboard"
        case .look: "paintpalette"
        case .systemDoors: "arrow.up.forward.app"
        case .demo: "theatermasks"
        case .pro: "star"
        case .feedback: "ladybug"
        case .extras: "trophy"
        }
    }
}
