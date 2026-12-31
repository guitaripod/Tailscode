import MidgarCore
import UIKit

extension ChatViewController {
    #if DEBUG
        /// `TAILSCODE_STUDIO_REVEAL` drives the Studio's edge slide without a finger:
        /// `0.5` holds it paused at that share, and `open@0.5` / `cancel@0.5` carries it to an
        /// end. `TAILSCODE_STUDIO_CONCEAL` does the same for the way back once the Studio stands.
        func stageStudioIfAsked() {
            let environment = ProcessInfo.processInfo.environment
            guard let wait = environment["TAILSCODE_OPEN_STUDIO"] else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Double(wait) ?? 3))
                guard let self else { return }
                if let spec = environment["TAILSCODE_STUDIO_REVEAL"] {
                    let pieces = spec.split(separator: "@", maxSplits: 1).map(String.init)
                    let action = pieces.count == 2 ? pieces[0] : ""
                    let share = CGFloat(Double(pieces.count == 2 ? pieces[1] : pieces[0]) ?? 0.5)
                    self.studioReveal.stageOpen(at: share, ending: action.isEmpty ? nil : action)
                    MidgarLog.info(
                        "studio reveal staged at \(share) action=\(action.isEmpty ? "hold" : action)",
                        category: .ui)
                    guard action == "open" else { return }
                }
                try? await Task.sleep(for: .seconds(2))
                if let spec = environment["TAILSCODE_STUDIO_CONCEAL"] {
                    let pieces = spec.split(separator: "@", maxSplits: 1).map(String.init)
                    let action = pieces.count == 2 ? pieces[0] : ""
                    let share = CGFloat(Double(pieces.count == 2 ? pieces[1] : pieces[0]) ?? 0.5)
                    self.studioReveal.stageClose(at: share, ending: action.isEmpty ? nil : action)
                }
            }
        }
    #endif
}
