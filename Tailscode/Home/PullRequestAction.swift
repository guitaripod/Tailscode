import CodingAgentKit
import TailscodeCore
import UIKit

extension UIAction {
    /// Opens the pull request the chat is in review for in the GitHub app, or on the web without it; nil for a chat with none open.
    static func openPullRequest(of session: AgentSession, from presenter: UIViewController) -> UIAction? {
        guard let face = PullRequestFace(session), let link = face.link else { return nil }
        let action = UIAction(
            title: face.openTitle, subtitle: face.spoken,
            image: UIImage(systemName: face.tone.symbol)?.withTintColor(face.tone.color, renderingMode: .alwaysOriginal)
        ) { [weak presenter] _ in
            Theme.Haptics.tap()
            guard let presenter else { return }
            WebLink.open(link, from: presenter)
        }
        return action
    }
}
