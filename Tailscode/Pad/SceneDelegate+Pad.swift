import MidgarUI
import TailscodeCore
import UIKit

/// The buttons that mean the same wherever the person is.
extension SceneDelegate: PadApp {
    var padCan: Set<PadAction> {
        guard let home = coordinator?.home, let window else { return [] }
        var can: Set<PadAction> = [.colosseum]
        if drawer?.headsOpen == true { can.insert(.back) }
        let front = PadFinder.front(of: window)
        guard !front.isSheet else { return can }
        can.formUnion([.settings, .sidebar])
        if !home.viewModel.servers.isEmpty { can.formUnion([.newChat, .search, .quickAsk]) }
        return can
    }

    func padRun(_ action: PadAction) -> Bool {
        guard let home = coordinator?.home, let window else { return false }
        switch action {
        case .back:
            guard let drawer, drawer.headsOpen else { return false }
            drawer.close()
        case .colosseum: AgentsPresenter.toggle(from: PadFinder.front(of: window).controller ?? home)
        case .settings: coordinator?.openSettings(page: nil)
        case .sidebar: showSidebar(of: home)
        case .newChat: startChat(from: home)
        case .search:
            if home.navigationController?.topViewController !== home, home.workspace == nil { home.navigationController?.popToRootViewController(animated: false) }
            return home.performKeyAction(.search)
        case .quickAsk: home.presentQuickAsk()
        default: return false
        }
        return true
    }

    /// The panel the side bar comes in on, which its package keeps to itself.
    var padCover: UIView? {
        guard drawer?.headsOpen == true else { return nil }
        return window.flatMap { Self.panel(in: $0, deep: 4) }
    }

    private static func panel(in view: UIView, deep: Int) -> UIView? {
        if NSStringFromClass(type(of: view)).hasSuffix("MidgarSidebarPanel") { return view }
        guard deep > 0 else { return nil }
        return view.subviews.reversed().lazy.compactMap { panel(in: $0, deep: deep - 1) }.first
    }

    private var drawer: MidgarSidebar? { coordinator?.home?.phoneSidebar?.sidebar }

    /// The side bar where the window has one in reach, and Settings where the way to it is a screen or two
    /// back.
    private func showSidebar(of home: HomeViewController) {
        if let workspace = home.workspace { return workspace.toggleColumns() }
        guard let drawer, drawer.isAvailable, home.viewIfLoaded?.window != nil, home.navigationController?.topViewController === home else {
            coordinator?.openSettings(page: nil)
            return
        }
        drawer.toggle()
    }

    private func startChat(from home: HomeViewController) {
        if home.workspace == nil { home.navigationController?.popToRootViewController(animated: true) }
        home.workspace?.showHome(animated: true)
        home.beginNewChat()
    }
}
