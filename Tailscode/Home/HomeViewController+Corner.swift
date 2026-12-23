import CodingAgentKitApple
import TailscodeCore
import UIKit

/// The window into the Colosseum in the phone's top right corner, and what the bar and the board do for it.
extension HomeViewController {
    /// Whether the corner is the window's: on a phone's stack, whose bar lies along the top.
    var showsCorner: Bool { workspace == nil && ColosseumGlimpseView.isAvailable && !VerticalBar.isPresent(in: traitCollection) }

    func configureCorner() {
        corner.button.onPress = { [weak self] in self?.presentAgents(out: self?.corner.glimpse) }
        corner.isHidden = !showsCorner
        view.addSubview(corner)
        guard #unavailable(iOS 26.0) else { return }
        let clear = UINavigationBarAppearance()
        clear.configureWithTransparentBackground()
        navigationItem.standardAppearance = clear
        navigationItem.compactAppearance = clear
        let scrim = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        scrim.isUserInteractionEnabled = false
        scrim.alpha = 0
        view.insertSubview(scrim, belowSubview: corner)
        barScrim = scrim
    }

    /// The room the bar keeps for the window's press, in no glass of its own: the window is what is seen there.
    func makeCornerItem() -> UIBarButtonItem {
        let item = UIBarButtonItem(customView: corner.button)
        item.title = "Colosseum"
        item.image = UIImage(systemName: AgentsPresenter.symbol)
        if #available(iOS 26.0, *) {
            item.sharesBackground = false
            item.hidesSharedBackground = true
        }
        return item
    }

    /// Lays the window out in its corner, and the scrim under the bar.
    func standCorner() {
        guard isViewLoaded else { return }
        barScrim?.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: view.safeAreaInsets.top)
        guard !corner.isHidden else { return }
        let status = view.window?.windowScene?.statusBarManager?.statusBarFrame.maxY ?? 0
        corner.stand(in: view.bounds.size, safe: view.safeAreaInsets, status: status)
    }

    /// Shows what the board is seen through under the bar once some of it is there.
    func shadeBar() {
        guard let barScrim else { return }
        let shown: CGFloat = collectionView.contentOffset.y + collectionView.adjustedContentInset.top > 2 ? 1 : 0
        if barScrim.alpha != shown { barScrim.alpha = shown }
    }

    /// What a long press on the window offers: the machine a new chat starts on, everything read, and the orb's own.
    func cornerMenu(for servers: [ConnectionProfile]) -> UIMenu {
        var sections: [UIMenuElement] = []
        if servers.count > 1 {
            sections.append(UIMenu(title: String(localized: "New chat on…"), options: .displayInline, children: newChatActions(for: servers)))
        }
        sections.append(UIMenu(options: .displayInline, children: [readElement()]))
        if let own = AgentsOrbButton.menu() { sections.append(UIMenu(options: .displayInline, children: own.children)) }
        return UIMenu(children: sections)
    }
}
