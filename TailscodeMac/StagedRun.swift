import Foundation
import TailscodeCore

/// A launch that only looks at the app (a check, a photograph, a demo) rather than one somebody
/// uses. It leaves nothing behind: no login item, nothing in the menu bar, and none of its pretend
/// pictures among the real ones.
enum StagedRun {
    static let isOn: Bool = {
        let staged = ["--selftest", "--demo", "--shot", "--shot-live", "--bench", "--open", "--tree"]
        return CommandLine.arguments.contains(where: staged.contains)
    }()

    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("tailscode-trial-\(getpid())", isDirectory: true)

    /// Gives the Studio a folder of its own for as long as such a run lasts.
    static func begin() {
        guard isOn else { return }
        ImageGenTrial.keep(in: folder)
        atexit { try? FileManager.default.removeItem(at: StagedRun.folder) }
    }
}
