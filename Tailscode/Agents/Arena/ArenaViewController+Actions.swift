import MidgarCore
import TailscodeCore
import UIKit

extension ArenaViewController {
    private func tile(_ id: String) -> WallTile? { wall.tiles.first { $0.id == id } }

    /// Allows what a frozen fighter asks, through the steering gate and the device's own
    /// confirmation, as the wall does; a question goes to its chat.
    func approve(_ id: String) {
        guard let tile = tile(id), let ask = tile.ask else { return }
        guard ask.isApproval else {
            openChat(tile: id)
            return
        }
        guard !(actions[id]?.isBusy ?? false),
            SteerGate.steer(
                from: self, lead: .decision(ask.object ?? ask.lead, isCommand: true),
                { [weak self] in self?.approve(id) })
        else { return }
        settle(.busy(.approve), for: id)
        Task { [weak self] in
            guard let self else { return }
            self.gateInFlight = true
            let outcome = await AgentsApprovalGate.confirm(
                reason: String(localized: "Approve a command for “\(tile.title)”"))
            self.gateInFlight = false
            switch outcome {
            case .allowed:
                let reply = await AgentsHub.shared.approve(id, allow: true)
                self.settle(reply, kind: .approve, id: id)
            case .cancelled:
                self.settle(nil, for: id)
            case .refused(let why):
                Theme.Haptics.error()
                self.flash(.failed(why), for: id, lasts: .seconds(4))
            }
        }
    }

    func deny(_ id: String) {
        guard let tile = tile(id), tile.ask?.isApproval == true, !(actions[id]?.isBusy ?? false) else { return }
        settle(.busy(.deny), for: id)
        Task { [weak self] in
            guard let self else { return }
            let reply = await AgentsHub.shared.approve(id, allow: false)
            self.settle(reply, kind: .deny, id: id)
        }
    }

    private func settle(_ reply: AgentTower.Reply, kind: WatchAction.Kind, id: String) {
        switch reply {
        case .sent:
            Theme.Haptics.success()
            flash(.done(kind), for: id, lasts: .seconds(8))
        case .needsChat:
            settle(nil, for: id)
            openChat(tile: id)
        case .failed(let why):
            Theme.Haptics.error()
            MidgarLog.error("agents arena answer failed", category: .session)
            flash(.failed(why), for: id, lasts: .seconds(4))
        }
    }

    private func settle(_ action: WatchAction?, for id: String) {
        actions[id] = action
        roster.asks(wall.tiles, actions: actions)
    }

    private func flash(_ action: WatchAction, for id: String, lasts: Duration) {
        settle(action, for: id)
        Task { [weak self] in
            try? await Task.sleep(for: lasts)
            guard let self, self.actions[id] == action else { return }
            self.settle(nil, for: id)
        }
    }

    func openChat(tile id: String) {
        guard let tile = tile(id) else { return }
        openChat(sessionID: tile.sessionID)
    }

    func openChat(sessionID: String) {
        guard let url = SceneRouting.sessionURL(sessionID) else { return }
        Theme.Haptics.tap()
        MidgarLog.info("agents arena opens chat", category: .session)
        close { PendingRoute.deliver(url) }
    }

    /// The peek of a fighter or of an agent in the stands: the board's own row or card when the
    /// tower has one, the tile's words when it has not; a popover beside the fighter or the seat on
    /// an iPad, a sheet on a phone.
    func presentPeek(_ id: String) {
        guard peek == nil, presentedViewController == nil else { return }
        let target: AgentsPeekTarget
        let anchor: CGRect?
        if let tile = tile(id) {
            target = AgentsPeekTarget(tile: tile, board: feed.board)
            anchor = arena.hud.fighters.first { $0.id == id }.map {
                arena.convert(CGRect(x: $0.box.x, y: $0.box.y, width: $0.box.width, height: $0.box.height), to: view)
            }
        } else if let row = feed.board.row(id) {
            target = AgentsPeekTarget(row: row)
            anchor = roster.frame(of: id).map { roster.convert($0, to: view) }
        } else {
            return
        }
        let sheet = AgentPeekViewController(target: target, hub: AgentsHub.shared)
        sheet.onOpenChat = { [weak self] _, sessionID in self?.openChat(sessionID: sessionID) }
        if let anchor, traitCollection.userInterfaceIdiom == .pad, traitCollection.horizontalSizeClass == .regular {
            sheet.modalPresentationStyle = .popover
            sheet.preferredContentSize = CGSize(width: 420, height: 640)
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = anchor
            sheet.popoverPresentationController?.permittedArrowDirections = [.left, .right, .up, .down]
        } else {
            sheet.modalPresentationStyle = .pageSheet
            if let presentation = sheet.sheetPresentationController {
                presentation.detents = [.medium(), .large()]
                presentation.prefersGrabberVisible = true
                presentation.prefersScrollingExpandsWhenScrolledToEdge = true
            }
        }
        Theme.Haptics.tap()
        peek = sheet
        present(sheet, animated: true)
    }
}
