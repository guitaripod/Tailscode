import TailscodeCore
import UIKit

/// The window into the Colosseum across the bar.
extension HomeViewController {
    /// Whether the bar holds it: wherever the bar lies along the top — the phone's stack or the
    /// window's columns — and Metal can draw the world in it.
    var showsBarWindow: Bool { ColosseumGlimpseView.isAvailable && !VerticalBar.isPresent(in: traitCollection) }

    /// What a long press on it offers, made as it opens: whoever waits for the person and whoever is at work, each with
    /// what can be done about it, what has ended, and then where to go from here.
    func barWindowMenu() -> UIMenu {
        let news = barWindow.glimpse.news
        return UIMenu(
            title: news.isHeard ? news.board.sentence : String(localized: "Connecting…"),
            children: [barWindowTools(), barWindowAgents(news), barWindowRest(news)].compactMap { $0 })
    }

    /// The three things most often wanted on the way, side by side.
    private func barWindowTools() -> UIMenu {
        let car = CarModePresenter.isAvailable
            ? UIAction(title: String(localized: "Car mode"), image: UIImage(systemName: CarModePresenter.symbol)) { _ in CarModePresenter.presentInKeyWindow() } : nil
        let tools = [
            car,
            UIAction(title: String(localized: "Quick ask"), image: UIImage(systemName: "bolt")) { [weak self] _ in self?.presentQuickAsk() },
            UIAction(title: SidebarOutline.title(of: .usage), image: UIImage(systemName: SidebarOutline.symbol(of: .usage))) { [weak self] _ in
                self?.pushUsage()
            },
        ]
        let row = UIMenu(options: .displayInline, children: tools.compactMap { $0 })
        row.preferredElementSize = .medium
        return row
    }

    /// What has ended, the other rooms with who stands in the raid and how much is left of them, and how they all look.
    private func barWindowRest(_ news: ColosseumNews) -> UIMenu {
        let room = ColosseumStyleStore.current.room
        return UIMenu(
            options: .displayInline,
            children: [barWindowEnded(news), barWindowDoor(to: room.next), barWindowDoor(to: room.previous), barWindowLook()].compactMap { $0 })
    }

    private func barWindowDoor(to room: ColosseumRoom) -> UIAction {
        let foe = room == .raid ? (AgentsHub.shared.isDemo ? RaidLedger() : .device).foe : nil
        return UIAction(
            title: room.title, subtitle: foe.map { "\($0.boss.title) · \($0.life.formatted(.percent.precision(.fractionLength(0))))" },
            image: UIImage(systemName: AgentsPresenter.symbol(of: room))
        ) { [weak self] _ in self?.presentAgents(in: room) }
    }

    private func barWindowLook() -> UIMenu {
        let style = ColosseumStyleStore.current
        let choices = [ColosseumSetting.fight, .sky].map { setting in
            let chosen = setting.chosen(in: style)
            return UIMenu(
                title: setting.title, subtitle: setting.value(in: style), image: UIImage(systemName: setting == .fight ? "figure.fencing" : "sun.horizon"),
                options: .singleSelection,
                children: setting.choices.enumerated().map { index, name in
                    UIAction(title: name, state: index == chosen ? .on : .off) { _ in
                        ColosseumStyleStore.save(setting.choosing(index, in: ColosseumStyleStore.current))
                    }
                })
        }
        let isLoud = AppPreferences.raidSound.enabled
        let sound = UIAction(
            title: RaidSoundWords.title, image: UIImage(systemName: isLoud ? "speaker.wave.2" : "speaker.slash"), state: isLoud ? .on : .off
        ) { _ in AppPreferences.raidSound.enabled = !isLoud }
        let all = UIAction(title: String(localized: "More"), image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
            if let self { ColosseumStyleViewController.present(from: self) }
        }
        return UIMenu(
            title: String(localized: "Style"), image: UIImage(systemName: "paintpalette"),
            children: choices + [sound, UIMenu(options: .displayInline, children: [all])])
    }
}
