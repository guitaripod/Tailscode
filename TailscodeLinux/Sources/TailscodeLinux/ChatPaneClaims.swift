import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The keys a pane keeps for what it holds, asked about without pressing them, so that no control
/// elsewhere in the window shows a key that would never reach it.
extension ChatPane {
    /// Whether this pane, being the focused one, takes a key before the app's own table is asked.
    func claims(_ chord: KeyChord, typing: Bool) -> Bool {
        if let video, video.isAsking { return WatchChooser.command(for: chord, typing: typing) != nil }
        if page != nil { return webCommand(for: chord, typing: typing).map { $0 != .page } ?? false }
        if draw != nil { return ImageGenCommand.command(for: chord).map { !typing || $0.worksWhileTyping } ?? false }
        guard !typing else { return false }
        if var chooser, let command = PaneChooser.command(for: chord) { return chooser.handle(command).handled }
        if video != nil { return VideoCommand.command(for: chord) != nil }
        return preview?.claims(chord) ?? false
    }

    /// Which keys the pane keeps now, in a word: a reading of them holds while this stays the same.
    var claimsKind: String {
        if let video { return "video \(video.isAsking)" }
        if let page { return "page \(page.slot.showsAddress) \(page.slot.isLoading) \(page.keyboard)" }
        if draw != nil { return "draw" }
        if let chooser { return "chooser \(chooser.chosenServer != nil)" }
        return preview?.claimsKind ?? ""
    }
}

extension PreviewPane {
    func claims(_ chord: KeyChord) -> Bool {
        guard !isAsking else { return false }
        if keysOn { return PreviewKeyReading.action(for: chord) != nil }
        if PreviewLensKeys.lens(for: chord) != nil || PreviewLensKeys.isEscape(chord) { return true }
        return PreviewCommand.command(for: chord).map { !$0.foldsDuo || canFold } ?? false
    }

    var claimsKind: String { "preview \(isAsking) \(keysOn) \(canFold)" }
}
