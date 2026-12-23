import TailscodeCore
import UIKit

/// The keys the Colosseum answers and what it hears of the app around it.
extension ColosseumViewController: KeyActionHost {
    var keyContext: KeyContext { .normal }

    func performKeyAction(_ action: KeyAction) -> Bool {
        switch action {
        case .toggleAgents, .leaveInsert:
            leave()
            return true
        default:
            return false
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        stir()
        guard let key = presses.first?.key, !perform(key) else { return }
        if !handleKeyPresses(presses) { super.pressesBegan(presses, with: event) }
    }

    /// Escape and Command-W leave, a digit looks closer at the agent that stands there, and `d` and
    /// `s` are the menu's. `r` goes over to the other room, `m` turns the raid's sound off and on, and the space
    /// bar calls its army on.
    private func perform(_ key: UIKey) -> Bool {
        let letter = key.charactersIgnoringModifiers.lowercased()
        if key.keyCode == .keyboardEscape || (key.modifierFlags.contains(.command) && letter == "w") {
            leave()
            return true
        }
        guard key.modifierFlags.isDisjoint(with: [.command, .control, .alternate]) else { return false }
        switch letter {
        case "d": dim()
        case "s": presentStyle()
        case "r": go(to: style.room.other)
        case "m" where style.room == .raid: AppPreferences.raidSound.enabled.toggle()
        case " " where style.room == .raid: rally()
        default:
            let agents = world.controls.filter { $0.kind == .agent }.sorted { ($0.rect.y, $0.rect.x) < ($1.rect.y, $1.rect.x) }
            guard let digit = Int(letter), agents.indices.contains(digit - 1) else { return false }
            press(agents[digit - 1])
        }
        return true
    }

    func menu() -> UIMenu {
        var actions = [
            UIAction(title: String(localized: "Style"), image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in self?.presentStyle() },
            UIAction(
                title: world.isResting ? String(localized: "Undim") : String(localized: "Dim"),
                image: UIImage(systemName: world.isResting ? "sun.max" : "moon")
            ) { [weak self] _ in self?.dim() },
        ]
        if ColosseumWindow.isAvailable, !standalone {
            actions.append(
                UIAction(title: String(localized: "Open in New Window"), image: UIImage(systemName: "macwindow.badge.plus")) { [weak self] _ in
                    self?.leave { ColosseumWindow.open() }
                })
        }
        return UIMenu(children: actions)
    }

    private func dim() { if world.isResting { world.stir() } else { world.rest() } }

    private func presentStyle() {
        guard presentedViewController == nil else { return }
        ColosseumStyleViewController.present(from: self)
    }

    func observe() {
        let center = NotificationCenter.default
        for (name, action) in [
            (UIScene.willDeactivateNotification, #selector(sceneWillDeactivate(_:))),
            (UIScene.didEnterBackgroundNotification, #selector(sceneDidEnterBackground(_:))),
            (UIScene.didActivateNotification, #selector(sceneDidActivate(_:))),
            (UIAccessibility.reduceMotionStatusDidChangeNotification, #selector(styleChanged)),
            (ColosseumStyleStore.didChange, #selector(styleChanged)), (RaidSoundSetting.changed, #selector(soundChanged)), (ThemeSelection.didChange, #selector(styleChanged)),
        ] { center.addObserver(self, selector: action, name: name, object: nil) }
    }

    private func isMine(_ note: Notification) -> Bool { (note.object as? UIScene).map { $0 === viewIfLoaded?.window?.windowScene } ?? true }

    /// The question of who is there takes the scene away for a moment, which is no reason to stop.
    @objc private func sceneWillDeactivate(_ note: Notification) {
        if isMine(note), !gateInFlight { suspend() }
    }

    @objc private func sceneDidEnterBackground(_ note: Notification) {
        if isMine(note) { suspend() }
    }

    @objc private func sceneDidActivate(_ note: Notification) {
        guard isMine(note), viewIfLoaded?.window != nil else { return }
        resume()
        becomeFirstResponder()
    }

    @objc private func styleChanged() { restyle() }

    @objc private func soundChanged() { furnish() }
}
