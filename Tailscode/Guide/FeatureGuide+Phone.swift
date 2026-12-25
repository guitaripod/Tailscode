import TailscodeCore
import UIKit

extension FeatureArea {
    /// The colour its tile wears in Settings and on its page.
    var tile: SettingsTile {
        switch self {
        case .deviceChat, .chats, .reading, .composer, .quickAsk: SettingsTile(symbol, .green)
        case .approvals, .notifications, .feedback: SettingsTile(symbol, .red)
        case .ironwit, .models, .yourModel, .masters, .delegate: SettingsTile(symbol, .indigo)
        case .clean, .search, .files, .look, .panes: SettingsTile(symbol, .cyan)
        case .voice, .carMode, .schedules, .extras: SettingsTile(symbol, .orange)
        case .colosseum, .imageStudio, .video, .livePreview, .pro: SettingsTile(symbol, .purple)
        case .machines, .usage, .widgets, .systemDoors, .demo: SettingsTile(symbol, .blue)
        case .localChats, .updates, .terminal, .keyboard: SettingsTile(symbol, .gray)
        }
    }
}

extension UIAction {
    /// The way to a part's page from a menu, for a screen whose bar is full.
    @MainActor
    static func explain(_ area: FeatureArea, from presenter: UIViewController) -> UIAction {
        UIAction(title: FeatureGuide.title, image: UIImage(systemName: "info.circle")) { [weak presenter] _ in
            guard let presenter else { return }
            FeatureGuideViewController.present(area, from: presenter)
        }
    }
}

extension UIViewController {
    /// Puts the way to a part's page at the inner end of the bar's trailing items, where it stays:
    /// what the screen is for and what it cannot do is one press from the screen.
    func explain(_ area: FeatureArea) {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "info.circle"),
            primaryAction: UIAction { [weak self] _ in
                guard let self else { return }
                FeatureGuideViewController.present(area, from: self)
            })
        item.accessibilityLabel = FeatureGuide.title
        item.accessibilityIdentifier = "guide.\(area.rawValue)"
        navigationItem.rightBarButtonItems = (navigationItem.rightBarButtonItems ?? []) + [item]
    }
}
