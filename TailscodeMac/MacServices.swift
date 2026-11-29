import AppKit
import CodingAgentKit
import TailscodeCore

/// The Mac's Services menu offers "Find the Chat That Made This" on any selected text in any app:
/// a hash in Terminal, a subject in a pull request, a file name in an editor. A hash some server
/// knows opens the chat that made it at once; anything else becomes the search, with Shipped
/// leading the results.
@MainActor
final class MacServices: NSObject {
    static let shared = MacServices()
    /// The window the found chat opens in.
    weak var main: MainWindowController?
    /// Stands in for the window in a check, so the service can be asked without one.
    var onFind: ((String) -> Void)?

    static let longest = 200

    /// Asked by the Services menu, by the name the Info.plist gives (`NSMessage: findChat`).
    @objc func findChat(
        _ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        guard let words = Self.words(on: pasteboard) else {
            error.pointee = Localized.text("Select a commit's hash or a few of its words first.") as NSString
            return
        }
        if let onFind {
            onFind(words)
            return
        }
        NSApp.activate()
        main?.findWhatShipped(words)
    }

    /// The selected text as a search: one line, trimmed, never longer than a search box holds.
    static func words(on pasteboard: NSPasteboard) -> String? {
        guard let raw = pasteboard.string(forType: .string) else { return nil }
        let line = raw.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let words = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return nil }
        return String(words.prefix(longest))
    }
}

extension MainWindowController {
    /// A hash a server knows opens the chat that made it; anything else is searched for, with
    /// what shipped leading the results.
    func findWhatShipped(_ words: String) {
        window?.makeKeyAndOrderFront(nil)
        let hash = words.lowercased()
        if ShippedSearch.isHash(hash), let entry = ShippedDesk.shared.held?.maker(of: hash) {
            sidebar.openSearchResult(profileID: entry.profileID, sessionID: entry.commit.sessionID)
            return
        }
        if !sidebarShown { setPane(.sidebar, shown: true) }
        sidebar.searchField.stringValue = words
        sidebar.filterChanged()
        sidebar.runTranscriptSearch()
    }
}
