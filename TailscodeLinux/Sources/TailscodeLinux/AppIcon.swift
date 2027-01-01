import CGtkShim
import Foundation
import TailscodeCore

/// The symbolic glyphs Settings and Software Updates wear, drawn here so they look the same under every icon theme.
/// A theme is the person's choice and no two agree on which names they carry — Adwaita has
/// `chat-message-new-symbolic` and Breeze does not, Breeze has `notifications-symbolic` and Adwaita
/// does not — and GTK answers a name its theme lacks with a red prohibition sign. Each glyph is a
/// 16×16 filled shape, which is all GTK's symbolic loader recolours, written once into the app's own
/// data directory and put on the icon theme's search path.
enum AppIcon: String, CaseIterable {
    case general = "tailscode-general-symbolic"
    case appearance = "tailscode-appearance-symbolic"
    case icons = "tailscode-icons-symbolic"
    case conversation = "tailscode-conversation-symbolic"
    case ironwit = "tailscode-ironwit-symbolic"
    case notifications = "tailscode-notifications-symbolic"
    case power = "tailscode-power-symbolic"
    case accounts = "tailscode-accounts-symbolic"
    case keyboard = "tailscode-keyboard-symbolic"
    case controller = "tailscode-controller-symbolic"
    case yourModel = "tailscode-your-model-symbolic"
    case clean = "tailscode-clean-symbolic"
    case advanced = "tailscode-advanced-symbolic"
    case warning = "tailscode-warning-symbolic"
    case server = "tailscode-server-symbolic"
    case desktop = "tailscode-desktop-symbolic"
    case updates = "tailscode-updates-symbolic"
    case cleanEveryWord = "tailscode-clean-every-word-symbolic"
    case cleanEdited = "tailscode-clean-edited-symbolic"
    case cleanBriefing = "tailscode-clean-briefing-symbolic"
    case cleanTelegram = "tailscode-clean-telegram-symbolic"
    case cleanGrunt = "tailscode-clean-grunt-symbolic"
    case keepCode = "tailscode-keep-code-symbolic"
    case keepNumbers = "tailscode-keep-numbers-symbolic"
    case keepFiles = "tailscode-keep-files-symbolic"
    case keepLinks = "tailscode-keep-links-symbolic"
    case lock = "tailscode-lock-symbolic"
    case hourglass = "tailscode-hourglass-symbolic"
    case quote = "tailscode-quote-symbolic"
    case phone = "tailscode-phone-symbolic"
    case rename = "tailscode-rename-symbolic"
    case guide = "tailscode-guide-symbolic"
    case picture = "tailscode-picture-symbolic"
    case video = "tailscode-video-symbolic"
    case sound = "tailscode-sound-symbolic"
    case attachment = "tailscode-attachment-symbolic"
    case free = "tailscode-free-symbolic"
    case offline = "tailscode-offline-symbolic"
    case rests = "tailscode-rests-symbolic"
    case download = "tailscode-download-symbolic"
    case remove = "tailscode-remove-symbolic"
    case tablet = "tailscode-tablet-symbolic"
    case laptop = "tailscode-laptop-symbolic"

    /// The name to hand GTK. Reading it is what puts the glyphs on disk and on the search path, so a
    /// name is never offered before its file exists.
    var name: String {
        Self.installed
        return rawValue
    }

    /// The mark a waiting message wears for the files it carries.
    static func queued(_ media: QueueMedia) -> AppIcon {
        switch media {
        case .picture: return .picture
        case .video: return .video
        case .sound: return .sound
        case .file: return .attachment
        }
    }

    private static let installed: Void = {
        let directory = directoryURL.appendingPathComponent("hicolor/scalable/actions", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for icon in allCases {
            let target = directory.appendingPathComponent("\(icon.rawValue).svg")
            let document = icon.document
            guard (try? String(contentsOf: target, encoding: .utf8)) != document else { continue }
            try? document.write(to: target, atomically: true, encoding: .utf8)
        }
        guard let display = gdk_display_get_default() else { return }
        gtk_icon_theme_add_search_path(gtk_icon_theme_get_for_display(display), directoryURL.path)
    }()

    private static var directoryURL: URL {
        let dataHome =
            ProcessInfo.processInfo.environment["XDG_DATA_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share").path
        return URL(fileURLWithPath: dataHome, isDirectory: true)
            .appendingPathComponent("tailscode/icons", isDirectory: true)
    }

    private var document: String {
        """
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16">\(shapes)</svg>
        """
    }

    private var shapes: String {
        switch self {
        case .general:
            return """
                <g transform="translate(8 8)"><path fill-rule="evenodd" d="M0-5.4A5.4 5.4 0 1 1 0 5.4A5.4 5.4 0 1 1 0-5.4ZM0-2.3A2.3 2.3 0 1 0 0 2.3A2.3 2.3 0 1 0 0-2.3Z"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2" transform="rotate(45)"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2" transform="rotate(90)"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2" transform="rotate(135)"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2" transform="rotate(180)"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2" transform="rotate(225)"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2" transform="rotate(270)"/>\
                <rect x="-1.4" y="-7.4" width="2.8" height="3.2" transform="rotate(315)"/></g>
                """
        case .appearance:
            return """
                <path fill-rule="evenodd" d="M8 1.2A6.8 6.8 0 1 1 8 14.8A6.8 6.8 0 1 1 8 1.2ZM8 2.7A5.3 5.3 0 1 0 8 13.3A5.3 5.3 0 1 0 8 2.7Z"/>\
                <path d="M8 4.1A3.9 3.9 0 0 1 8 11.9Z"/>
                """
        case .icons:
            return """
                <path fill-rule="evenodd" d="M2.6 5.6L3.4 1.9L6.4 4.1A6 6 0 0 1 9 4.1L10 3.4A3.9 3.9 0 0 0 12.6 8.2A5.7 5.7 0 0 1 12.8 9.4A5.3 5.2 0 0 1 2.2 9.4A5.6 5.6 0 0 1 2.6 5.6ZM5.3 8.1A1 1 0 1 0 5.3 10.1A1 1 0 1 0 5.3 8.1ZM9.7 8.1A1 1 0 1 0 9.7 10.1A1 1 0 1 0 9.7 8.1Z"/>\
                <circle cx="13" cy="4.2" r="2.5"/>
                """
        case .conversation:
            return """
                <path fill-rule="evenodd" d="M3.5 1.8h9A1.7 1.7 0 0 1 14.2 3.5v6A1.7 1.7 0 0 1 12.5 11.2H8.4L5 14.4V11.2H3.5A1.7 1.7 0 0 1 1.8 9.5v-6A1.7 1.7 0 0 1 3.5 1.8ZM4.6 4.4v1.3h6.8V4.4ZM4.6 7v1.3h4.4V7Z"/>
                """
        case .ironwit:
            return """
                <path fill-rule="evenodd" d="M7.6 1.4C11.2 1.2 14 3.5 14 6.8C14 8.6 13.2 9.9 12 10.7V14.4H6.6V12.4H4.6A1.4 1.4 0 0 1 3.2 11V9.2L1.8 8.6L3.1 6.2C3.2 3.5 5 1.5 7.6 1.4ZM6.2 4.6A1.1 1.1 0 1 0 6.2 6.8A1.1 1.1 0 1 0 6.2 4.6ZM9.6 3.4A1.1 1.1 0 1 0 9.6 5.6A1.1 1.1 0 1 0 9.6 3.4ZM10.9 6.9A1.1 1.1 0 1 0 10.9 9.1A1.1 1.1 0 1 0 10.9 6.9ZM7.6 8A1.1 1.1 0 1 0 7.6 10.2A1.1 1.1 0 1 0 7.6 8Z"/>
                """
        case .notifications:
            return """
                <path d="M8 1.2a1 1 0 0 1 1 1v.5c1.9.5 3.1 2.2 3.1 4.2v2.4l1.4 1.8v1H2.5v-1L3.9 9.3V6.9c0-2 1.2-3.7 3.1-4.2v-.5a1 1 0 0 1 1-1Z"/>\
                <path d="M6.1 13.4h3.8a1.9 1.9 0 0 1-3.8 0Z"/>
                """
        case .power:
            return """
                <path fill-rule="evenodd" d="M8.9 0.8C9.2 3.7 13.1 5.3 13.1 9.7A5.1 5.4 0 0 1 8 15.1A5.1 5.4 0 0 1 2.9 9.8C2.9 7.7 3.9 6.3 5 5.1C5.1 6.3 5.5 7.1 6.3 7.5C6 5 6.9 2.4 8.9 0.8ZM8.2 8.8C7.3 9.8 6.4 10.5 6.4 11.8A1.7 1.8 0 0 0 8.1 13.6A1.7 1.8 0 0 0 9.8 11.8C9.8 10.6 8.9 10 8.2 8.8Z"/>
                """
        case .accounts:
            return """
                <circle cx="8" cy="4.9" r="3"/>\
                <path d="M2.6 14.4c0-3.1 2.4-5 5.4-5s5.4 1.9 5.4 5Z"/>
                """
        case .keyboard:
            return """
                <path fill-rule="evenodd" d="M2.5 3.2h11A1.5 1.5 0 0 1 15 4.7v6.6a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 1 11.3V4.7a1.5 1.5 0 0 1 1.5-1.5ZM3 5.2v1.4h1.6V5.2ZM5.8 5.2v1.4h1.6V5.2ZM8.6 5.2v1.4h1.6V5.2ZM11.4 5.2v1.4H13V5.2ZM3 7.6V9h1.6V7.6ZM5.8 7.6V9h4.4V7.6ZM11.4 7.6V9H13V7.6ZM4.6 10v1.2h6.8V10Z"/>
                """
        case .controller:
            return """
                <path fill-rule="evenodd" d="M4.9 3.4h6.2c2.5 0 3.7 2.2 4.1 5.2.3 2.5-.2 4.2-1.7 4.2-1.3 0-1.9-1.2-3-2.6h-5c-1.1 1.4-1.7 2.6-3 2.6-1.5 0-2-1.7-1.7-4.2.4-3 1.6-5.2 4.1-5.2ZM4.6 5.2v1.1H3.5v1.3h1.1v1.1h1.3V7.6H7V6.3H5.9V5.2ZM11.7 5a.8.8 0 1 0 0 1.6.8.8 0 1 0 0-1.6ZM10.1 7.1a.8.8 0 1 0 0 1.6.8.8 0 1 0 0-1.6Z"/>
                """
        case .clean:
            return """
                <rect x="1.5" y="2.4" width="13" height="1.8" rx="0.9"/><rect x="1.5" y="7" width="8.6" height="1.8" rx="0.9"/>\
                <rect x="1.5" y="11.6" width="4.6" height="1.8" rx="0.9"/><path d="M9.6 10.2l5 2.3-5 2.3Z"/>
                """
        case .yourModel:
            return """
                <path d="M6.4 3.2Q6.9 8.4 12.1 8.9Q6.9 9.4 6.4 14.6Q5.9 9.4 0.7 8.9Q5.9 8.4 6.4 3.2Z"/>\
                <path d="M12.4 0.9Q12.7 3.2 15 3.5Q12.7 3.8 12.4 6.1Q12.1 3.8 9.8 3.5Q12.1 3.2 12.4 0.9Z"/>
                """
        case .guide:
            return """
                <path fill-rule="evenodd" d="M8 1.2A6.8 6.8 0 1 1 8 14.8A6.8 6.8 0 1 1 8 1.2ZM8 2.7A5.3 5.3 0 1 0 8 13.3A5.3 5.3 0 1 0 8 2.7Z"/>\
                <path d="M5.6 6.5A2.4 2.4 0 1 1 9.3 8.5C8.8 8.8 8.7 9 8.7 9.6H7.3C7.3 8.4 7.7 7.9 8.5 7.4A1 1 0 1 0 7 6.5Z"/>\
                <circle cx="8" cy="11.2" r=".95"/>
                """
        case .picture:
            return """
                <path fill-rule="evenodd" d="M2.8 2.4h10.4A1.6 1.6 0 0 1 14.8 4v8a1.6 1.6 0 0 1-1.6 1.6H2.8A1.6 1.6 0 0 1 1.2 12V4A1.6 1.6 0 0 1 2.8 2.4ZM2.7 3.9v7.3L6 7.6L8.6 10.4L10.6 8.5L13.3 11.1V3.9ZM10.7 4.9A1.2 1.2 0 1 1 10.7 7.3A1.2 1.2 0 1 1 10.7 4.9Z"/>
                """
        case .video:
            return """
                <path d="M2.4 3.6h6.8a1.4 1.4 0 0 1 1.4 1.4v6a1.4 1.4 0 0 1-1.4 1.4H2.4A1.4 1.4 0 0 1 1 11V5a1.4 1.4 0 0 1 1.4-1.4ZM11.6 7.1L15 4.6v6.8L11.6 8.9Z"/>
                """
        case .sound:
            return """
                <rect x="1.2" y="6.4" width="1.6" height="3.2" rx=".8"/>\
                <rect x="4.2" y="4" width="1.6" height="8" rx=".8"/>\
                <rect x="7.2" y="1.8" width="1.6" height="12.4" rx=".8"/>\
                <rect x="10.2" y="4.6" width="1.6" height="6.8" rx=".8"/>\
                <rect x="13.2" y="6.4" width="1.6" height="3.2" rx=".8"/>
                """
        case .attachment:
            return """
                <g transform="rotate(40 8 8)"><path fill-rule="evenodd" d="M4.4 4.6A3.6 3.6 0 0 1 11.6 4.6V11.4H10.2V4.6A2.2 2.2 0 0 0 5.8 4.6V12A1.2 1.2 0 0 0 8.2 12V5.4H9.6V12A2.6 2.6 0 0 1 4.4 12Z"/></g>
                """
        case .advanced:
            return """
                <rect x="1.5" y="3.2" width="13" height="1.6" rx=".8"/>\
                <rect x="1.5" y="7.2" width="13" height="1.6" rx=".8"/>\
                <rect x="1.5" y="11.2" width="13" height="1.6" rx=".8"/>\
                <circle cx="10.6" cy="4" r="2.1"/><circle cx="5.2" cy="8" r="2.1"/><circle cx="9.6" cy="12" r="2.1"/>
                """
        case .warning:
            return """
                <path fill-rule="evenodd" d="M8 1.6c.4 0 .8.2 1 .6l5.7 9.9c.4.7-.1 1.6-.9 1.6H2.2c-.8 0-1.3-.9-.9-1.6L7 2.2c.2-.4.6-.6 1-.6ZM7.3 5.4v3.9h1.4V5.4ZM7.3 10.3v1.4h1.4v-1.4Z"/>
                """
        case .server:
            return """
                <path fill-rule="evenodd" d="M3 1.8h10a1.5 1.5 0 0 1 1.5 1.5v2.4A1.5 1.5 0 0 1 13 7.2H3A1.5 1.5 0 0 1 1.5 5.7V3.3A1.5 1.5 0 0 1 3 1.8ZM3.6 3.8v1.4H5V3.8ZM6.2 3.8v1.4h1.4V3.8Z"/>\
                <path fill-rule="evenodd" d="M3 8.8h10a1.5 1.5 0 0 1 1.5 1.5v2.4a1.5 1.5 0 0 1-1.5 1.5H3a1.5 1.5 0 0 1-1.5-1.5v-2.4A1.5 1.5 0 0 1 3 8.8ZM3.6 10.8v1.4H5v-1.4ZM6.2 10.8v1.4h1.4v-1.4Z"/>
                """
        case .desktop:
            return """
                <path fill-rule="evenodd" d="M2.5 1.8h11A1.5 1.5 0 0 1 15 3.3v6.9a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 1 10.2V3.3a1.5 1.5 0 0 1 1.5-1.5ZM2.6 3.4v6.7h10.8V3.4Z"/>\
                <path d="M6.6 11.7h2.8l.5 1.9h1.6v1.2H4.5v-1.2h1.6Z"/>
                """
        case .updates:
            return """
                <path d="M2.65 10.49A5.9 5.9 0 0 1 12.83 4.62L11.44 5.59A4.2 4.2 0 0 0 4.19 9.77Z"/>\
                <path d="M14.06 3.76L10.21 6.45L13.04 8.26Z"/>\
                <g transform="rotate(180 8 8)"><path d="M2.65 10.49A5.9 5.9 0 0 1 12.83 4.62L11.44 5.59A4.2 4.2 0 0 0 4.19 9.77Z"/>\
                <path d="M14.06 3.76L10.21 6.45L13.04 8.26Z"/></g>
                """
        default:
            return cleanShapes
        }
    }

    /// Clean's glyphs: its five stops, the kinds it keeps, and the furniture of its page.
    private var cleanShapes: String {
        switch self {
        case .cleanEveryWord:
            return """
                <rect x="1.5" y="2.2" width="13" height="1.6" rx=".8"/><rect x="1.5" y="5.7" width="13" height="1.6" rx=".8"/>\
                <rect x="1.5" y="9.2" width="13" height="1.6" rx=".8"/><rect x="1.5" y="12.7" width="8.5" height="1.6" rx=".8"/>
                """
        case .cleanEdited:
            return """
                <path fill-rule="evenodd" d="M4.4 9.6a2.6 2.6 0 1 1 0 5.2a2.6 2.6 0 0 1 0-5.2ZM4.4 11a1.2 1.2 0 1 0 0 2.4a1.2 1.2 0 0 0 0-2.4Z"/>\
                <path fill-rule="evenodd" d="M11.6 9.6a2.6 2.6 0 1 1 0 5.2a2.6 2.6 0 0 1 0-5.2ZM11.6 11a1.2 1.2 0 1 0 0 2.4a1.2 1.2 0 0 0 0-2.4Z"/>\
                <path d="M5.2 9.9L11.5 1l1.2.8-6.2 8.9Z"/><path d="M10.8 9.9L4.5 1l-1.2.8 6.2 8.9Z"/>
                """
        case .cleanBriefing:
            return """
                <circle cx="2.7" cy="3.9" r="1.3"/><circle cx="2.7" cy="8" r="1.3"/><circle cx="2.7" cy="12.1" r="1.3"/>\
                <rect x="5.4" y="3.1" width="9.1" height="1.6" rx=".8"/><rect x="5.4" y="7.2" width="9.1" height="1.6" rx=".8"/>\
                <rect x="5.4" y="11.3" width="6.4" height="1.6" rx=".8"/>
                """
        case .cleanTelegram:
            return """
                <path d="M1 7.3L15 1.2 12.3 14.6 8.4 10.9 6.3 14.2 5.9 9.5 12.4 3.6 4.6 8.7Z"/>
                """
        case .cleanGrunt:
            return """
                <path d="M9.7.8L2.6 9.3h4.6L5.9 15.2l7.5-9H8.8Z"/>
                """
        case .keepCode:
            return """
                <path d="M5.4 3.4L1 8l4.4 4.6 1.1-1.1L3.2 8l3.3-3.5Z"/><path d="M10.6 3.4L15 8l-4.4 4.6-1.1-1.1L12.8 8 9.5 4.5Z"/>\
                <path d="M9.1 2.2l1.4.4-3.6 11.2-1.4-.4Z"/>
                """
        case .keepNumbers:
            return """
                <path d="M5.3 1.5h1.5L5.7 14.5H4.2Z"/><path d="M10.3 1.5h1.5l-1.1 13H9.2Z"/>\
                <rect x="1.5" y="4.7" width="13" height="1.5" rx=".75"/><rect x="1.5" y="9.8" width="13" height="1.5" rx=".75"/>
                """
        case .keepFiles:
            return """
                <path fill-rule="evenodd" d="M3.2 1h6.4L13 4.4V15H3.2ZM4.7 2.5v11h6.8V5.6H8.4V2.5Z"/>\
                <rect x="6" y="8" width="4.2" height="1.3" rx=".65"/><rect x="6" y="10.6" width="4.2" height="1.3" rx=".65"/>
                """
        case .keepLinks:
            return """
                <g transform="rotate(-45 8 8)"><path fill-rule="evenodd" d="M3.6 5.4h3.2a2.6 2.6 0 0 1 0 5.2H3.6a2.6 2.6 0 0 1 0-5.2ZM3.6 6.9h3.2a1.1 1.1 0 0 1 0 2.2H3.6a1.1 1.1 0 0 1 0-2.2Z"/>\
                <path fill-rule="evenodd" d="M9.2 5.4h3.2a2.6 2.6 0 0 1 0 5.2H9.2a2.6 2.6 0 0 1 0-5.2ZM9.2 6.9h3.2a1.1 1.1 0 0 1 0 2.2H9.2a1.1 1.1 0 0 1 0-2.2Z"/></g>
                """
        case .lock:
            return """
                <path d="M8 1.2a3.6 3.6 0 0 1 3.6 3.6V7h-1.5V4.8a2.1 2.1 0 0 0-4.2 0V7H4.4V4.8A3.6 3.6 0 0 1 8 1.2Z"/>\
                <rect x="3" y="6.6" width="10" height="8.2" rx="1.6"/>
                """
        case .hourglass:
            return """
                <path d="M3.5 1h9v1.5h-1v1.6c0 1.6-1.1 2.8-2.4 3.9 1.3 1.1 2.4 2.3 2.4 3.9v1.6h1V15h-9v-1.5h1v-1.6c0-1.6 1.1-2.8 2.4-3.9C5.6 6.9 4.5 5.7 4.5 4.1V2.5h-1Z"/>
                """
        case .quote:
            return """
                <path d="M1.8 9.6C1.8 6 3.6 3.6 6.4 2.7l.6 1.3C5.5 4.8 4.7 6 4.6 7.4H7v5.8H1.8Z"/>\
                <path d="M8.8 9.6C8.8 6 10.6 3.6 13.4 2.7l.6 1.3c-1.5.8-2.3 2-2.4 3.4H14v5.8H8.8Z"/>
                """
        case .free:
            return """
                <path fill-rule="evenodd" d="M1.8 1.8H8L14.6 8.4L8.4 14.6L1.8 8ZM4.9 3.6A1.3 1.3 0 1 0 4.9 6.2A1.3 1.3 0 1 0 4.9 3.6Z"/>
                """
        case .offline:
            return """
                <path d="M8 1C8.8 1 9.2 2 9.2 3V5.9L14.6 9.2V10.9L9.2 9.3V12.2L10.9 13.5V14.8L8 14L5.1 14.8V13.5L6.8 12.2V9.3L1.4 10.9V9.2L6.8 5.9V3C6.8 2 7.2 1 8 1Z"/>
                """
        case .rests:
            return """
                <path d="M6.4 1.4A6.8 6.8 0 1 0 14.6 9.6A5.8 5.8 0 0 1 6.4 1.4Z"/>
                """
        case .download:
            return """
                <path d="M7.1 1.4H8.9V7.4L11 5.3L12.2 6.5L8 10.7L3.8 6.5L5 5.3L7.1 7.4Z"/><rect x="2.2" y="12.4" width="11.6" height="1.9" rx=".9"/>
                """
        case .remove:
            return """
                <path fill-rule="evenodd" d="M6 1.2H10L10.6 2.5H13.6V4.1H2.4V2.5H5.4ZM3.4 5.2H12.6L11.9 14.8H4.1ZM6.1 6.8L6.4 13.2H7.3L7.1 6.8ZM8.9 6.8L8.7 13.2H9.6L9.9 6.8Z"/>
                """
        case .tablet:
            return """
                <path fill-rule="evenodd" d="M3.7 1h8.6A1.7 1.7 0 0 1 14 2.7v10.6a1.7 1.7 0 0 1-1.7 1.7H3.7A1.7 1.7 0 0 1 2 13.3V2.7A1.7 1.7 0 0 1 3.7 1ZM3.5 2.6v9.8h9V2.6Z"/>
                """
        case .laptop:
            return """
                <path fill-rule="evenodd" d="M3.6 2.4h8.8A1.2 1.2 0 0 1 13.6 3.6v7H2.4v-7A1.2 1.2 0 0 1 3.6 2.4ZM3.9 3.9v5.2h8.2V3.9Z"/><path d="M.8 11.6h14.4v.8a1.2 1.2 0 0 1-1.2 1.2H2a1.2 1.2 0 0 1-1.2-1.2Z"/>
                """
        case .phone:
            return """
                <path fill-rule="evenodd" d="M5.8 1h4.4A1.8 1.8 0 0 1 12 2.8v10.4a1.8 1.8 0 0 1-1.8 1.8H5.8A1.8 1.8 0 0 1 4 13.2V2.8A1.8 1.8 0 0 1 5.8 1ZM5.4 2.8v9.4h5.2V2.8Z"/>
                """
        case .rename:
            return """
                <path d="M4.8 1.5h2.3c.4 0 .7.2.9.5.2-.3.5-.5.9-.5h2.3v1.4H9.6c-.5 0-.9.4-.9.9v8.4c0 .5.4.9.9.9h1.6v1.4H8.9c-.4 0-.7-.2-.9-.5-.2.3-.5.5-.9.5H4.8v-1.4h1.6c.5 0 .9-.4.9-.9V3.8c0-.5-.4-.9-.9-.9H4.8Z"/>
                """
        default:
            return ""
        }
    }
}

