import CodingAgentKit
import TailscodeCore
import UIKit

/// What a hold on a slot and the keys do, so everything arranging the party offers is one slot at a
/// time away without turning Edit on.
extension ModelPickerViewController {
    /// A hold on a tile: the model's own facts from the server that runs it, and one slot's worth
    /// of Edit as a menu.
    func partyMenu(for tile: PartyTileView) -> UIContextMenuConfiguration? {
        let slot = tile.slot
        guard filling == nil, let card = partyCard(slot) else { return nil }
        let peek = PartyReading.peek(
            card, sources: order.sources, selected: order.party?.model, effort: dial?.effort,
            agentOptions: order.party?.agentOptions ?? [], contextTokens: dial?.contextTokens,
            quotas: UsageWidgetStore.cachedQuotas())
        let hue = card.chip.map { Theme.Color.modelIdentity($0) } ?? Theme.Color.tertiaryLabel
        return UIContextMenuConfiguration.offering(
            identifier: slot as NSNumber,
            previewProvider: peek.map { reading in
                { ModelPeekViewController(reading: reading, hue: hue) }
            },
            actionProvider: { [weak self] _ in self?.actions(for: slot) })
    }

    private func actions(for slot: Int) -> UIMenu? {
        guard let card = partyCard(slot) else { return nil }
        var primary: [UIMenuElement] = [
            UIAction(
                title: String(localized: "Use now"), image: UIImage(systemName: "checkmark.circle"),
                attributes: card.isAway ? .disabled : []
            ) { [weak self] _ in self?.partyTake(slot: slot) }
        ]
        if let levels = levelMenu(for: slot) { primary.append(levels) }
        if let routes = routesMenu(for: card) { primary.append(routes) }
        let arrange: [UIMenuElement] = [
            UIAction(
                title: String(localized: "Replace…"),
                image: UIImage(systemName: "arrow.triangle.2.circlepath")
            ) { [weak self] _ in self?.partyFill(slot: slot) },
            UIAction(title: String(localized: "Rename"), image: UIImage(systemName: "pencil")) {
                [weak self] _ in self?.partyLane.startRename(slot)
            },
            swapMenu(for: slot),
            UIAction(
                title: String(localized: "Copy model id"), image: UIImage(systemName: "doc.on.doc")
            ) { [weak self] _ in
                UIPasteboard.general.string = (card.resolved ?? card.preset)?.selection.modelID
                self?.say(String(localized: "Copied"))
            },
        ]
        let release = UIAction(
            title: String(localized: "Release"), image: UIImage(systemName: "xmark"),
            attributes: .destructive
        ) { _ in
            Theme.Haptics.selection()
            ModelParty.release(slot: slot)
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: primary),
            UIMenu(options: .displayInline, children: arrange),
            UIMenu(options: .displayInline, children: [release]),
        ])
    }

    /// Every level the slot's model takes, hottest first, the one it holds ticked: a level is
    /// chosen, never stepped to.
    private func levelMenu(for slot: Int) -> UIMenu? {
        guard let held = ModelParty.slot(slot) else { return nil }
        let rungs = ModelDial.rungs(options: partyLevels(of: slot))
        guard !partyLevels(of: slot).isEmpty, !rungs.isEmpty else { return nil }
        let children = rungs.map { rung -> UIAction in
            let chosen = rung.level.map(PresetEffort.level) ?? .server
            return UIAction(
                title: rung.title, subtitle: rung.caption,
                state: Self.holds(held.preset.effort, rung: rung) ? .on : .off
            ) { _ in
                ModelParty.setEffort(slot: slot, chosen)
                Theme.Haptics.notch()
            }
        }
        return UIMenu(
            title: String(localized: "Level"), image: UIImage(systemName: "slider.horizontal.3"),
            children: children)
    }

    /// Every server that runs the slot's model, each with the door it goes through and how much
    /// it has been used, the one the slot is filed on ticked; then the answer that files it
    /// nowhere and lets it follow where the model is used. This is how a person tells one
    /// agent's model from the same model on another agent that happens to offer it.
    private func routesMenu(for card: PartyCard) -> UIMenu? {
        guard card.hasRoutes else { return nil }
        let slot = card.slot
        let servers = card.routes.map { route -> UIAction in
            UIAction(
                title: route.server,
                subtitle: card.runsNow(on: route)
                    ? route.detail + " · " + String(localized: "now") : route.detail,
                state: card.isFiled(on: route) ? .on : .off
            ) { _ in
                ModelParty.setHome(slot: slot, route.profileID)
                Theme.Haptics.notch()
            }
        }
        let follow = UIAction(
            title: String(localized: "Wherever I use it most"),
            subtitle: String(localized: "follows your chats, and stays in this chat when it can"),
            state: card.home == nil ? .on : .off
        ) { _ in
            ModelParty.setHome(slot: slot, nil)
            Theme.Haptics.notch()
        }
        return UIMenu(
            title: String(localized: "Runs on"), image: UIImage(systemName: "server.rack"),
            children: [
                UIMenu(options: .displayInline, children: servers),
                UIMenu(options: .displayInline, children: [follow]),
            ])
    }

    private static func holds(_ effort: PresetEffort, rung: EffortRung) -> Bool {
        switch effort {
        case .keep: return false
        case .server: return rung.level == nil
        case .level(let level): return EffortVocabulary.same(level, rung.level)
        }
    }

    private func swapMenu(for slot: Int) -> UIMenu {
        let others = (0..<ModelParty.size).filter { $0 != slot }.map { other -> UIAction in
            let title =
                partyCard(other).map { String(localized: "Slot \(other + 1) · \($0.title)") }
                ?? String(localized: "Slot \(other + 1) · empty")
            return UIAction(title: title) { _ in
                ModelParty.swap(slot, other)
                Theme.Haptics.success()
            }
        }
        return UIMenu(
            title: String(localized: "Move to slot"),
            image: UIImage(systemName: "arrow.left.arrow.right"), children: others)
    }

    /// The party's own keys, while nobody is typing in the search field: a number takes its slot,
    /// ⌘E arranges, and Escape steps back out of whichever of the two is on before it closes the
    /// list.
    var partyKeys: [UIKeyCommand] {
        guard order.party != nil, !search.isActive, !partyLane.isHidden else { return [] }
        var commands: [UIKeyCommand] = []
        if partyLane.mode == .standing {
            commands = (1...ModelParty.size).map { number in
                UIKeyCommand(
                    title: String(localized: "Use slot \(number)"), action: #selector(slotKey(_:)),
                    input: "\(number)", discoverabilityTitle: String(localized: "Use slot \(number)"))
            }
        }
        let arrange = isArranging ? String(localized: "Done") : String(localized: "Edit party")
        commands.append(
            UIKeyCommand(
                title: arrange, action: #selector(arrangeKey), input: "e", modifierFlags: .command,
                discoverabilityTitle: arrange))
        commands.append(
            UIKeyCommand(
                title: String(localized: "Close"), action: #selector(backKey), input: UIKeyCommand.inputEscape,
                discoverabilityTitle: String(localized: "Close")))
        return commands
    }

    @objc private func slotKey(_ command: UIKeyCommand) {
        guard let input = command.input, let number = Int(input) else { return }
        partyCard(number - 1) == nil ? partyFill(slot: number - 1) : partyTake(slot: number - 1)
    }

    @objc private func arrangeKey() {
        guard filling == nil else { return partyCancelFill() }
        partyLane.endNaming()
        partyArrange(!isArranging)
    }

    @objc private func backKey() {
        if filling != nil {
            partyCancelFill()
        } else if isArranging {
            arrangeKey()
        } else {
            close()
        }
    }
}
