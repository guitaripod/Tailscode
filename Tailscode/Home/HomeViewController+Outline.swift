import CodingAgentKit
import MidgarBoardUI
import TailscodeCore
import UIKit

extension HomeViewController {
    /// Opens a row of the side of the window from Home, as the iPhone's sidebar does: a place over or on top of Home,
    /// a scope of chats as its own list, a pinned chat or a master as their own screens.
    func open(_ item: SidebarOutline.Item) {
        let stack = navigationController
        switch item {
        case .header, .place(.home): return
        case .place(.agents): AgentsPresenter.present(from: self)
        case .place(.journal): stack?.pushViewController(JournalViewController(), animated: true)
        case .place(.usage): pushUsage()
        case .place(.schedules): stack?.pushViewController(SchedulesViewController(), animated: true)
        case .place(.masters): stack?.pushViewController(MastersViewController(), animated: true)
        case .place(.delegate):
            let middle = CGRect(origin: CGPoint(x: view.bounds.midX, y: view.bounds.midY), size: .zero)
            SidebarOutline.openDelegate(from: self, anchor: view, rect: middle) { [weak self] profile in
                if let self { DelegateGate.open(from: self, profile: profile) }
            }
        case .place(.studio): presentStudio()
        case .place(.downloads): pushDownloads()
        case .scope(.all): pushChats()
        case .scope(.live):
            let list = SessionListViewController()
            list.listFilter = .live
            stack?.pushViewController(list, animated: true)
        case .scope(.saved): pushSaved()
        case .scope(.archived): stack?.pushViewController(ArchivedChatsViewController(), animated: true)
        case .scope(.server(let id)): openServer(withID: id)
        case .pinned(let key):
            guard let entry = viewModel.entries.first(where: { ChatSelection.key($0) == key }) else { return }
            SessionSeenStore.markSeen(entry.session.id)
            _ = openChat(for: entry)
        case .master(let id):
            guard let row = MasterDesk.shared.board.rows.first(where: { $0.id == id }) else { return }
            openMaster(row)
        case .newMaster: MasterRouter.newMaster(from: self)
        case .board: MidgarBugBoard.open(from: self)
        }
    }
}
