import MidgarCore
import TailscodeCore
import UIKit

/// What a press in the Colosseum leads to: an approval given by a held button and the device's own
/// word for who holds it, a refusal, a closer look at one agent, or its chat.
extension ColosseumViewController {
    /// How long a closer look stays with nobody touching it.
    private static let lookLasts: TimeInterval = 20

    func press(_ control: ColosseumControl) {
        switch control.kind {
        case .agent: look(at: control.agent, beside: control.rect.rect)
        case .approve: approve(control.agent, ask: control.ask)
        case .deny: deny(control.agent, ask: control.ask)
        case .answer: openChat(control.agent)
        case .chip:
            if feed.news.board.row(control.agent) != nil { look(at: control.agent, beside: control.rect.rect) } else { openChat(control.agent) }
        case .close: leave()
        case .more: break
        case .room(let room): go(to: room)
        case .sound(let isOn): AppPreferences.raidSound.enabled = !isOn
        }
    }

    /// Calls the raid's army on. False in the other room, where nobody would come.
    @discardableResult
    func rally() -> Bool {
        guard style.room == .raid, passage.hasEntered, !passage.isLeaving else { return false }
        Theme.Haptics.tap()
        world.rally()
        return true
    }

    /// Goes over to the other room, which is the one the portal opens on from then on.
    func go(to room: ColosseumRoom) {
        guard style.room != room else { return }
        Theme.Haptics.tap()
        MidgarLog.info("colosseum goes to the \(room.rawValue)", category: .ui)
        world.stir()
        var chosen = style
        chosen.room = room
        ColosseumStyleStore.save(chosen)
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    /// Allows the command an agent waits on, through the steering gate and the device's own
    /// confirmation; whatever is not a command goes to its chat. `shown` is the request the button was
    /// for, and the only one it ever answers.
    func approve(_ id: String, ask shown: String?) {
        guard let tile = feed.news.tile(id), let ask = tile.ask, ask.id == shown else { return }
        guard ask.isApproval, style.approvals == .hold else { return openChat(id) }
        guard feed.news.answers[id]?.isBusy != true,
            SteerGate.steer(from: self, lead: .decision(ask.object ?? ask.lead, isCommand: true), { [weak self] in self?.approve(id, ask: shown) })
        else { return }
        answer(.sending(allow: true), for: id, ask: ask.id)
        gateInFlight = true
        Task { [weak self] in
            let outcome = await AgentsApprovalGate.confirm(reason: String(localized: "Approve a command for “\(tile.title)”"))
            guard let self else { return }
            self.gateInFlight = false
            switch outcome {
            case .allowed: self.settle(await AgentsHub.shared.approve(id, ask: ask.id, allow: true), allow: true, for: id, ask: ask.id)
            case .cancelled: self.answer(nil, for: id, ask: ask.id)
            case .refused(let why): self.fail(why, for: id, ask: ask.id)
            }
        }
    }

    func deny(_ id: String, ask shown: String?) {
        guard let ask = feed.news.tile(id)?.ask, ask.isApproval, ask.id == shown, feed.news.answers[id]?.isBusy != true else { return }
        answer(.sending(allow: false), for: id, ask: ask.id)
        Task { [weak self] in
            let reply = await AgentsHub.shared.approve(id, ask: ask.id, allow: false)
            self?.settle(reply, allow: false, for: id, ask: ask.id)
        }
    }

    private func settle(_ reply: AgentTower.Reply, allow: Bool, for id: String, ask: String) {
        switch reply {
        case .sent:
            Theme.Haptics.success()
            answer(.sent(allow: allow), for: id, ask: ask)
        case .needsChat:
            answer(nil, for: id, ask: ask)
            openChat(id)
        case .failed(let why):
            MidgarLog.error("colosseum answer failed", category: .session)
            fail(why, for: id, ask: ask)
        }
    }

    private func fail(_ why: String, for id: String, ask: String) {
        Theme.Haptics.error()
        answer(.failed(why), for: id, ask: ask)
    }

    func answer(_ answer: ColosseumAnswer?, for id: String, ask: String?) {
        feed.news.say(answer, for: id, ask: ask, now: Date())
        show()
    }

    func openChat(_ id: String) {
        if let session = feed.news.session(id) { openChat(session: session) }
    }

    /// The chat is put in place underneath first, so the globe draws back to show it already there;
    /// one that takes too long to be found is not waited for.
    func openChat(session id: String) {
        guard let url = SceneRouting.sessionURL(AgentDemo.chat(behind: id) ?? id) else { return }
        Theme.Haptics.tap()
        MidgarLog.info("colosseum opens chat", category: .session)
        PendingRoute.deliver(url)
        guard !standalone else { return ColosseumWindow.activateApp() }
        presentedViewController?.dismiss(animated: true)
        Task { [weak self] in
            try? await Task.sleep(for: MidgarFilmPace.stretched(.milliseconds(350)))
            self?.leave()
        }
    }

    /// A closer look at one agent: what the tower knows of it when it is watched, what the listing
    /// says when it is not. It stands beside the agent on an iPad and rises from the foot of a phone.
    func look(at id: String, beside rect: CGRect?) {
        guard peek == nil, presentedViewController == nil else { return }
        let board = feed.news.board
        guard let target = feed.news.tile(id).map({ AgentsPeekTarget(tile: $0, board: board) }) ?? board.row(id).map({ AgentsPeekTarget(row: $0) })
        else { return }
        Theme.Haptics.tap()
        let sheet = AgentPeekViewController(target: target, hub: AgentsHub.shared)
        sheet.overrideUserInterfaceStyle = .dark
        sheet.onOpenChat = { [weak self] _, session in self?.openChat(session: session) }
        sheet.onDismiss = { [weak self] in self?.peekWatch?.cancel() }
        if let rect, traitCollection.userInterfaceIdiom == .pad, traitCollection.horizontalSizeClass == .regular {
            sheet.modalPresentationStyle = .popover
            sheet.preferredContentSize = CGSize(width: AgentPeekViewController.popover.width, height: 300)
            sheet.popoverPresentationController?.sourceView = buttons
            sheet.popoverPresentationController?.sourceRect = rect
        } else {
            sheet.modalPresentationStyle = .pageSheet
            sheet.sheetPresentationController?.detents = [.medium(), .large()]
            sheet.sheetPresentationController?.prefersGrabberVisible = true
            sheet.sheetPresentationController?.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        peek = sheet
        touchedAt = Date()
        sheet.view.addGestureRecognizer(TouchSpy { [weak self] in self?.touchedAt = Date() })
        present(sheet, animated: true)
        watch(sheet)
    }

    /// Goes back to the world by itself once nobody has touched it for a while and nothing is being
    /// typed in it.
    private func watch(_ sheet: AgentPeekViewController) {
        peekWatch?.cancel()
        peekWatch = Task { [weak self, weak sheet] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, let sheet else { return }
                if sheet.nudgeField.isFirstResponder { self.touchedAt = Date() }
                if Date().timeIntervalSince(self.touchedAt) >= Self.lookLasts { return sheet.dismiss(animated: true) }
            }
        }
    }
}
