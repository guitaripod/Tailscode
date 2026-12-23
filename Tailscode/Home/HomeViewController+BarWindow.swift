import CodingAgentKitApple
import TailscodeCore
import UIKit

/// The window into the Colosseum across the phone's bar.
extension HomeViewController {
    /// Whether the bar holds it: on a phone's stack, whose bar lies along the top.
    var showsBarWindow: Bool { workspace == nil && ColosseumGlimpseView.isAvailable && !VerticalBar.isPresent(in: traitCollection) }

    /// What a long press on it offers: the machine a new chat starts on, everything read, and the orb's own.
    func barWindowMenu(for servers: [ConnectionProfile]) -> UIMenu {
        var sections: [UIMenuElement] = []
        if servers.count > 1 {
            sections.append(UIMenu(title: String(localized: "New chat on…"), options: .displayInline, children: newChatActions(for: servers)))
        }
        sections.append(UIMenu(options: .displayInline, children: [readElement()]))
        if let own = AgentsOrbButton.menu() { sections.append(UIMenu(options: .displayInline, children: own.children)) }
        return UIMenu(children: sections)
    }
}
