import AppKit
import TailscodeCore

/// The keys a pane keeps for what it holds, asked about without pressing them, so that no control
/// elsewhere in the window shows a key that would never reach it.
extension TranscriptViewController {
    /// Whether this pane, being the focused one, takes a key before the app's own table is asked.
    func claims(_ chord: KeyChord, typing: Bool) -> Bool {
        #if !TAILSCODE_MAS
            if isChoosingStream { return WatchChooser.command(for: chord, typing: typing) != nil }
        #endif
        if page != nil { return webCommand(for: chord, typing: typing).map { $0 != .page } ?? false }
        guard !typing else { return false }
        if var chooser, let command = PaneChooser.command(for: chord) { return chooser.handle(command).handled }
        #if !TAILSCODE_MAS
            if isWatching { return VideoCommand.command(for: chord) != nil }
        #endif
        guard let preview, !preview.isAsking else { return false }
        return PreviewCommand.command(for: chord).map { !$0.foldsDuo } ?? false
    }

    /// Which keys the pane keeps now, in a word: a reading of them holds while this stays the same.
    var claimsKind: String {
        #if !TAILSCODE_MAS
            if isWatching { return "video \(isChoosingStream)" }
        #endif
        if let page { return "page \(page.slot.showsAddress) \(page.slot.isLoading) \(page.keyboard)" }
        if let chooser { return "chooser \(chooser.chosenServer != nil)" }
        return preview.map { "preview \($0.isAsking)" } ?? ""
    }
}
