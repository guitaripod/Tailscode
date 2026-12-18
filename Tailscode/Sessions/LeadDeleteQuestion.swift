import CodingAgentKit
import TailscodeCore
import UIKit

extension SessionListViewModel {
    /// The chats a lead's peers worked in, as the listing holds them.
    func peerChats(of lead: SessionEntry) -> [SessionEntry] {
        entries.filter { $0.session.askedBy?.sessionID == lead.session.id }
    }
}

extension UIViewController {
    /// Deleting a lead asks once what becomes of its peers' chats (docs/model-swarm.md §7.3): all
    /// of them go with it, or they stay as ordinary chats.
    func askLeadDelete(
        _ lead: SessionEntry, peers: [SessionEntry], in model: SessionListViewModel,
        done: @escaping (Bool) -> Void = { _ in }
    ) {
        let words = PeerReading.deleteQuestion(
            title: SessionListViewController.displayTitle(lead.session.title), peerChats: peers.count)
        let alert = UIAlertController(
            title: words.question,
            message: String(localized: "\"\(SessionListViewController.displayTitle(lead.session.title))\" will be removed from the server."),
            preferredStyle: .alert)
        alert.addAction(
            UIAlertAction(title: words.all, style: .destructive) { _ in
                Theme.Haptics.warning()
                Task {
                    _ = await model.delete([lead] + peers)
                    done(true)
                }
            })
        alert.addAction(
            UIAlertAction(title: words.keep, style: .default) { _ in
                Theme.Haptics.warning()
                Task {
                    await model.delete(lead)
                    done(true)
                }
            })
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in done(false) })
        present(alert, animated: true)
    }
}
