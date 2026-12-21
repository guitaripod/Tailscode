import TailscodeCore
import UIKit

extension ArenaViewController {
    /// The close and wall buttons in the top corners, the headline between them, and the roster under
    /// them, all over the fight and inside the safe area.
    func buildChrome() {
        style(closeButton, symbol: "xmark", label: String(localized: "Close"), id: "arena.close")
        closeButton.addAction(UIAction { [weak self] _ in self?.close() }, for: .primaryActionTriggered)
        style(watchButton, symbol: "tv", label: String(localized: "Watch"), id: "agents.watch")
        watchButton.addAction(UIAction { [weak self] _ in self?.presentWatch() }, for: .primaryActionTriggered)
        if traitCollection.userInterfaceIdiom == .pad, UIApplication.shared.supportsMultipleScenes {
            watchButton.menu = UIMenu(children: [
                UIAction(
                    title: String(localized: "Open in New Window"),
                    image: UIImage(systemName: "macwindow.badge.plus")
                ) { _ in WatchScene.openWindow() }
            ])
        }
        headline.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: .systemFont(ofSize: 13, weight: .semibold), maximumPointSize: 20)
        headline.adjustsFontForContentSizeCategory = true
        headline.textColor = UIColor.white.withAlphaComponent(0.78)
        headline.textAlignment = .center
        headline.numberOfLines = 2
        headline.accessibilityTraits = .header
        for part in [closeButton, watchButton, headline, roster] as [UIView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let guide = view.safeAreaLayoutGuide
        let side = Theme.Spacing.l
        NSLayoutConstraint.activate([
            closeButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: side),
            closeButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: Theme.Spacing.s),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),
            watchButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -side),
            watchButton.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            watchButton.widthAnchor.constraint(equalToConstant: 44),
            watchButton.heightAnchor.constraint(equalToConstant: 44),
            headline.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor, constant: Theme.Spacing.m),
            headline.trailingAnchor.constraint(equalTo: watchButton.leadingAnchor, constant: -Theme.Spacing.m),
            headline.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            roster.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            roster.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            roster.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: Theme.Spacing.s),
        ])
        roster.inset = side
        view.accessibilityElements = [closeButton, headline, roster, watchButton]
    }

    private func style(_ button: UIButton, symbol: String, label: String, id: String) {
        var config = Theme.Glass.buttonConfiguration()
        config.image = UIImage(
            systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        config.cornerStyle = .capsule
        if #unavailable(iOS 26.0) {
            config.baseForegroundColor = .white
            config.background.backgroundColor = UIColor.black.withAlphaComponent(0.4)
        }
        button.configuration = config
        button.accessibilityLabel = label
        button.accessibilityIdentifier = id
        button.pointerStyleProvider = { button, _, _ in
            UIPointerStyle(effect: .highlight(UITargetedPreview(view: button)))
        }
    }

    /// The scene going to the background, a call or Control Centre coming over it, and Reduce Motion
    /// being turned on or off.
    func observe() {
        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(sceneWillDeactivate(_:)), name: UIScene.willDeactivateNotification, object: nil)
        center.addObserver(
            self, selector: #selector(sceneDidEnterBackground(_:)), name: UIScene.didEnterBackgroundNotification,
            object: nil)
        center.addObserver(
            self, selector: #selector(sceneDidActivate(_:)), name: UIScene.didActivateNotification, object: nil)
        center.addObserver(
            self, selector: #selector(reduceMotionChanged),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        center.addObserver(
            self, selector: #selector(batteryChanged), name: UIDevice.batteryStateDidChangeNotification, object: nil)
    }

    private func ownsScene(_ note: Notification) -> Bool {
        guard let scene = note.object as? UIScene else { return true }
        return scene === viewIfLoaded?.window?.windowScene
    }

    @objc private func sceneWillDeactivate(_ note: Notification) {
        guard ownsScene(note), !gateInFlight else { return }
        suspend()
    }

    @objc private func sceneDidEnterBackground(_ note: Notification) {
        guard ownsScene(note) else { return }
        suspend()
    }

    @objc private func sceneDidActivate(_ note: Notification) {
        guard ownsScene(note), viewIfLoaded?.window != nil else { return }
        resume()
    }

    @objc private func reduceMotionChanged() {
        arena.hold(still: UIAccessibility.isReduceMotionEnabled)
    }

    @objc private func batteryChanged() {
        updateAwake()
    }

    /// The wall over the arena, full screen; the arena lets go of the tower while it is covered and
    /// takes it back as the wall closes and the arena appears again.
    func presentWatch() {
        guard presentedViewController == nil else { return }
        Theme.Haptics.tap()
        suspend()
        present(WatchViewController(), animated: true)
    }
}
