import AppKit
import CodingAgentKit
import TailscodeCore

extension PartyPanelView {
    /// Everything a person can change about one slot, on the card's own menu: the two ways to
    /// take it, its name, the level it asks for, which server runs it, where it sits among the
    /// six, and the two ways out. The servers are listed with how much each has been used, which
    /// is how a person tells one door's model from the same model on another agent that happens
    /// to offer it.
    func menu(for card: PartyCard) -> NSMenu? {
        guard mode == .party, !card.isHollow else { return nil }
        let slot = card.slot
        let menu = NSMenu()
        menu.autoenablesItems = false
        let take = ClosureMenuItem(
            title: card.isInUse
                ? Localized.text("In use")
                : (card.machine == nil
                    ? Localized.text("Switch to it") : Localized.text("Continue there"))
        ) { [weak self] in self?.press(slot) }
        take.isEnabled = !card.isInUse && !card.isAway
        menu.addItem(take)
        if let fresh = actions.fresh, let pick = Self.pick(of: card) {
            menu.addItem(
                ClosureMenuItem(title: Localized.text("New chat with it")) { [weak self] in
                    self?.onClose?()
                    fresh(pick)
                })
        }
        menu.addItem(.separator())
        let rename = ClosureMenuItem(title: Localized.text("Rename…")) { [weak self] in
            self?.cardViews.first { $0.card.slot == slot }?.focusRename()
        }
        menu.addItem(rename)
        let levels = inputs.levelChoices(for: card)
        if !levels.isEmpty {
            let item = NSMenuItem(title: Localized.text("Level"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            for choice in levels {
                let row = ClosureMenuItem(title: choice.title) {
                    ModelParty.setEffort(slot: slot, choice.effort)
                }
                row.state = choice.isOn ? .on : .off
                sub.addItem(row)
            }
            item.submenu = sub
            menu.addItem(item)
        }
        if card.hasRoutes {
            let item = NSMenuItem(title: Localized.text("Runs on"), action: nil, keyEquivalent: "")
            item.submenu = routesMenu(for: card)
            menu.addItem(item)
        }
        let move = NSMenuItem(title: Localized.text("Move to slot"), action: nil, keyEquivalent: "")
        let places = NSMenu()
        for place in 0..<ModelParty.size {
            let row = ClosureMenuItem(title: "\(place + 1)") {
                if place != slot { ModelParty.move(slot, to: place) }
            }
            row.state = place == slot ? .on : .off
            places.addItem(row)
        }
        move.submenu = places
        menu.addItem(move)
        menu.addItem(.separator())
        menu.addItem(
            ClosureMenuItem(title: Localized.text("Replace…")) { [weak self] in
                self?.beginFill(slot)
            })
        menu.addItem(
            ClosureMenuItem(title: Localized.text("Remove")) { ModelParty.release(slot: slot) })
        return menu
    }

    /// Every server that runs the slot's model, the one it is filed on checked, then the answer
    /// that files it nowhere and lets it follow where the model is used.
    private func routesMenu(for card: PartyCard) -> NSMenu {
        let slot = card.slot
        let sub = NSMenu()
        for route in card.routes {
            let filed = card.home != nil && route.profileID == card.profileID
            let taken = card.home == nil && route.profileID == card.profileID
            let home = route.profileID
            let row = ClosureMenuItem(title: route.server) {
                ModelParty.setHome(slot: slot, home)
            }
            row.subtitle = taken ? route.detail + " · " + Localized.text("now") : route.detail
            row.state = filed ? .on : .off
            sub.addItem(row)
        }
        sub.addItem(.separator())
        let follow = ClosureMenuItem(title: Localized.text("Wherever I use it most")) {
            ModelParty.setHome(slot: slot, nil)
        }
        follow.subtitle = Localized.text("follows your chats, and stays in this chat when it can")
        follow.state = card.home == nil ? .on : .off
        sub.addItem(follow)
        return sub
    }

    /// The card as the pick that opens a chat of its own on the server that runs it.
    private static func pick(of card: PartyCard) -> ModelPick? {
        guard let resolved = card.resolved, let profileID = card.profileID else { return nil }
        return ModelPick(
            profileID: profileID, selection: resolved.selection, isElsewhere: true,
            serverName: card.server ?? "", modelName: card.modelWord, preset: resolved)
    }

    func menu(for recent: PartyRecent) -> NSMenu? {
        guard mode == .party else { return nil }
        let menu = NSMenu()
        menu.addItem(
            ClosureMenuItem(title: Localized.text("Add to party")) { [weak self] in
                guard let self else { return }
                self.add(
                    self.inputs.preset(for: recent.selection, profileID: recent.profileID),
                    home: recent.profileID, title: recent.title)
            })
        if let fresh = actions.fresh {
            menu.addItem(
                ClosureMenuItem(title: Localized.text("New chat with it")) { [weak self] in
                    self?.onClose?()
                    fresh(recent.pick)
                })
        }
        return menu
    }

    /// The keys on a card. The arrows walk the six and Up from the top row goes back to the
    /// field; Return and Space take; F2 names the card; Delete puts it back in the box; Command
    /// with an arrow moves it; Control-Return opens its menu; and a letter goes to the field,
    /// because the field is where typing belongs wherever the focus is.
    func key(_ view: PartyCardView, _ event: NSEvent) -> Bool {
        let slot = view.card.slot
        let flags = event.modifierFlags.intersection([.command, .control, .option])
        if flags == .command, !view.card.isHollow, mode == .party {
            switch event.keyCode {
            case 123:
                if slot > 0 { moveCard(slot, to: slot - 1) }
                return true
            case 124:
                if slot < ModelParty.size - 1 { moveCard(slot, to: slot + 1) }
                return true
            default:
                return false
            }
        }
        if flags == .control, event.keyCode == 36, let menu = menu(for: view.card) {
            menu.popUp(
                positioning: nil, at: NSPoint(x: view.bounds.midX, y: view.bounds.midY), in: view)
            return true
        }
        guard flags.isEmpty else { return false }
        switch event.keyCode {
        case 123: return moveFocus(from: slot, column: -1, row: 0)
        case 124: return moveFocus(from: slot, column: 1, row: 0)
        case 125: return moveFocus(from: slot, column: 0, row: 1)
        case 126:
            if slot < 3 {
                window?.makeFirstResponder(search)
                return true
            }
            return moveFocus(from: slot, column: 0, row: -1)
        case 36, 76, 49:
            press(slot)
            return true
        case 53:
            escape()
            return true
        case 51, 117:
            guard mode == .party, !view.card.isHollow else { return false }
            ModelParty.release(slot: slot)
            return true
        case 120:
            if mode == .party, !view.card.isHollow { view.focusRename() }
            return true
        default:
            return typeIntoSearch(event)
        }
    }

    /// A letter or a digit typed on a card starts a search with it.
    private func typeIntoSearch(_ event: NSEvent) -> Bool {
        guard let typed = event.charactersIgnoringModifiers, typed.count == 1,
            let scalar = typed.unicodeScalars.first,
            CharacterSet.alphanumerics.contains(scalar)
        else { return false }
        window?.makeFirstResponder(search)
        let text = search.stringValue + (event.characters ?? typed)
        setQuery(text)
        search.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        return true
    }

    private func moveCard(_ slot: Int, to place: Int) {
        ModelParty.move(slot, to: place)
        reload()
        layoutSubtreeIfNeeded()
        window?.makeFirstResponder(cardViews[place])
    }

    private func moveFocus(from slot: Int, column: Int, row: Int) -> Bool {
        let next = slot + column + row * 3
        let sameRow = column == 0 || next / 3 == slot / 3
        guard cardViews.indices.contains(next), sameRow else { return true }
        window?.makeFirstResponder(cardViews[next])
        return true
    }

    func drag(_ view: PartyCardView, _ step: PartyDrag) {
        switch step {
        case .began(let start):
            dragged = view
            let point = grid.convert(start, from: nil)
            dragGrab = NSPoint(x: point.x - view.frame.minX, y: point.y - view.frame.minY)
            view.setLifted(true)
            grid.addSubview(view, positioned: .above, relativeTo: nil)
        case .moved(let location):
            let point = grid.convert(location, from: nil)
            view.setFrameOrigin(NSPoint(x: point.x - dragGrab.x, y: point.y - dragGrab.y))
            let over = card(under: point, excluding: view)
            if over !== dropTarget {
                dropTarget?.isDropTarget = false
                dropTarget = over
                dropTarget?.isDropTarget = true
            }
        case .ended(let location):
            let target = card(under: grid.convert(location, from: nil), excluding: view)
            dropTarget?.isDropTarget = false
            dropTarget = nil
            dragged = nil
            view.setLifted(false)
            grid.subviews = cardViews
            view.frame = slotFrame(view.card.slot)
            if let target { ModelParty.swap(view.card.slot, target.card.slot) }
        }
    }

    private func card(under point: NSPoint, excluding: PartyCardView) -> PartyCardView? {
        cardViews.first { $0 !== excluding && slotFrame($0.card.slot).contains(point) }
    }
}

extension PartyPanelView {
    /// Redraws the news strip alone, and the panel's size with it.
    func showNews() {
        refresh()
    }

    /// What a press on a news line does. A swap and a refill are dealt with once pressed, so the
    /// line goes; a take leaves it to the model being used, which retires it, so a move to
    /// another server that is cancelled keeps the news.
    func pressNews(_ line: ModelNewsLine, _ action: ModelNewsLine.Action) {
        switch action {
        case .take(let pick):
            onClose?()
            actions.pick(pick)
        case .swap(let slot, _, _):
            action.applyToParty()
            ModelNews.dismiss(line.id)
            announce(Localized.text("%@ is in slot %lld", line.title, slot + 1))
        case .place(let preset, let home):
            ModelNews.dismiss(line.id)
            add(preset, home: home, title: line.title)
        case .refill(let slot):
            ModelNews.dismiss(line.id)
            beginFill(slot)
        }
    }
}
