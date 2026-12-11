import CodingAgentKit
import TailscodeCore
import UIKit

extension UIAction {
    /// Opens the pull request the chat is in review for on GitHub, nil for a chat with none open.
    static func openPullRequest(of session: AgentSession) -> UIAction? {
        guard let face = PullRequestFace(session), let link = face.link else { return nil }
        let action = UIAction(
            title: face.openTitle, subtitle: face.spoken,
            image: UIImage(systemName: face.tone.symbol)?.withTintColor(face.tone.color, renderingMode: .alwaysOriginal)
        ) { _ in
            Theme.Haptics.tap()
            UIApplication.shared.open(link)
        }
        return action
    }
}
