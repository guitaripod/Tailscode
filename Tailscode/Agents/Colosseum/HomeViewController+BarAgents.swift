import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// The agents in the menu of Home's window into the Colosseum: each by its own character and in the board's own words,
/// and behind it what can be done about it from here.
extension HomeViewController {
    /// How many agents stand in the menu itself, whoever waits before whoever works, so all of it is seen at once; the
    /// rest are one step further in. How many that ended are listed.
    private static let inSight = 2
    private static let ended = 8
    /// How much of what is asked stands under an agent's name, in letters.
    private static let said = 110
    /// How large a character stands beside its agent's name.
    private static let side: CGFloat = 24

    /// Whoever waits for the person, all of them, and then whoever works.
    func barWindowAgents(_ news: ColosseumNews) -> UIMenu? {
        let waiting = news.board.needsYou.map { asking($0, news) }
        let rows = (news.board.working + news.board.background).map { working($0, news) }
        guard !waiting.isEmpty || !rows.isEmpty else { return nil }
        let most = max(1, Self.inSight - waiting.count)
        let shown = Array(rows.prefix(rows.count == most + 1 ? rows.count : most))
        let rest = Array(rows.dropFirst(shown.count))
        let more = UIMenu(title: String(localized: "+\(rest.count) more"), image: UIImage(systemName: "person.3"), children: rest)
        return UIMenu(options: .displayInline, children: waiting + shown + (rest.isEmpty ? [] : [more]))
    }

    /// What ended in the last hour, newest first, each a press from its chat, and everything read at its foot.
    func barWindowEnded(_ news: ColosseumNews) -> UIMenuElement? {
        let finished = news.board.finished
        guard !finished.isEmpty else { return hasNews ? readElement() : nil }
        let now = Date()
        let endings = finished.prefix(Self.ended).map { finish -> UIMenuElement in
            let said = [finish.unread ? String(localized: "unread") : nil, finish.line, AgentsWords.ago(finish.endedAt, now: now)]
            return UIAction(title: finish.title, subtitle: said.compactMap { $0 }.joined(separator: " · "), image: character(finish.crest)) { [weak self] _ in
                self?.openAgentChat(finish.sessionID)
            }
        }
        let unread = news.board.headline.unread
        return UIMenu(
            title: String(localized: "Recent"), subtitle: unread > 0 ? String(localized: "\(unread) unread") : nil,
            image: UIImage(systemName: "clock.arrow.circlepath"),
            children: endings + [UIMenu(options: .displayInline, children: [readElement()])])
    }

    private func asking(_ card: AgentAskCard, _ news: ColosseumNews) -> UIMenu {
        let words = [card.ask.lead, card.ask.object].compactMap { $0 }.joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var decisions: [UIMenuElement] = []
        if card.ask.isApproval, ColosseumStyleStore.current.approvals == .hold, !card.isAway {
            decisions = [
                UIAction(title: String(localized: "Approve"), image: UIImage(systemName: "checkmark.circle")) { [weak self] _ in self?.read(card) },
                UIAction(title: String(localized: "Deny"), image: UIImage(systemName: "xmark.circle"), attributes: .destructive) { [weak self] _ in
                    self?.settle(card, allow: false)
                },
            ]
        } else if !card.ask.isApproval, !card.isAway, takesAnswers(card.profileID) {
            decisions = card.ask.options.map { option in
                UIAction(title: option) { [weak self] _ in self?.answer(card, with: option) }
            }
        }
        return UIMenu(
            title: card.title, subtitle: words.count > Self.said ? words.prefix(Self.said) + "…" : words, image: character(card.crest, isWaiting: true),
            children: (decisions.isEmpty ? [] : [UIMenu(options: .displayInline, children: decisions)]) + [ways(to: AgentsPeekTarget(ask: card), news)])
    }

    private func working(_ row: AgentRow, _ news: ColosseumNews) -> UIMenu {
        let words = news.tile(row.id)?.words ?? row.plain?.text ?? row.line ?? String(localized: "Working")
        let target = AgentsPeekTarget(row: row)
        let stop = UIAction(title: String(localized: "Stop"), image: UIImage(systemName: "stop.fill"), attributes: .destructive) { [weak self] _ in
            self?.confirmStop(target)
        }
        let canStop = row.isWatched && row.tone == .live && !row.isAway
        return UIMenu(
            title: row.title, subtitle: words, image: character(row.crest),
            children: [ways(to: target, news)] + (canStop ? [UIMenu(options: .displayInline, children: [stop])] : []))
    }

    /// The ways to one agent, under the machine it is on where there is more than one it could be.
    private func ways(to target: AgentsPeekTarget, _ news: ColosseumNews) -> UIMenu {
        UIMenu(
            title: news.board.showsMachines ? target.machine : "", options: .displayInline,
            children: [
                UIAction(title: String(localized: "Open chat"), image: UIImage(systemName: "bubble.left")) { [weak self] _ in
                    self?.openAgentChat(target.sessionID)
                },
                UIAction(title: String(localized: "Look closer"), image: UIImage(systemName: "eye")) { [weak self] _ in self?.look(at: target) },
            ])
    }

    /// The agent's own character in its colour, with the attention's dot on its shoulder while it waits for the person.
    private func character(_ crest: AgentCrest?, isWaiting: Bool = false) -> UIImage? {
        guard let crest, let hero = crest.hero else { return UIImage(systemName: "person.crop.circle") }
        let look = MarkLook(hero, badge: crest.dress.corner == .automatic ? nil : crest.corner)
        let image =
            look.badge != nil
            ? BrandMarkImage.drawn(look, side: Self.side, in: traitCollection)
            : BrandMarkImage.template(hero, side: Self.side)
                .withTintColor(Theme.Color.crest(crest).resolvedColor(with: traitCollection))
        guard isWaiting else { return image.withRenderingMode(.alwaysOriginal) }
        let size = CGSize(width: Self.side + 4, height: Self.side + 4)
        return UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(at: CGPoint(x: 0, y: 4))
            ActivityTone.attention.color.resolvedColor(with: traitCollection).setFill()
            UIBezierPath(ovalIn: CGRect(x: size.width - 9, y: 0, width: 9, height: 9)).fill()
        }.withRenderingMode(.alwaysOriginal)
    }

    /// Whether one of a question's own options can be given from here. A server that takes an answer only as the next
    /// message has it given in the chat.
    private func takesAnswers(_ profileID: String) -> Bool {
        guard !AgentsHub.shared.isDemo else { return true }
        guard let able = viewModel.backend(forProfileID: profileID)?.capabilities else { return false }
        return able.supportsQuestions && !able.answersQuestionsByMessage && !able.watchesOnly
    }
}

/// What a choice in that menu does. Each holds the tower for as long as it takes, so an answer still finds its agent
/// where the window has let go of it meanwhile.
extension HomeViewController {
    func openAgentChat(_ session: String) { openSession(withID: AgentDemo.chat(behind: session) ?? session) }

    /// Opens the Colosseum in `room` out of the window, which from then on is the one it opens in.
    func presentAgents(in room: ColosseumRoom) {
        var style = ColosseumStyleStore.current
        style.room = room
        ColosseumStyleStore.save(style)
        presentAgents(out: barWindow.glimpse)
    }

    /// The whole command, which a menu may cut, before anything is allowed.
    private func read(_ card: AgentAskCard) {
        let alert = UIAlertController(
            title: String(localized: "Approve a command for “\(card.title)”"), message: card.ask.object ?? card.ask.lead, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        let approve = UIAlertAction(title: String(localized: "Approve"), style: .default) { [weak self] _ in self?.approve(card) }
        alert.addAction(approve)
        alert.preferredAction = approve
        present(alert, animated: true)
    }

    private func approve(_ card: AgentAskCard) {
        guard SteerGate.steer(from: self, lead: .decision(card.ask.object ?? card.ask.lead, isCommand: true), { [weak self] in self?.approve(card) })
        else { return }
        Task { [weak self] in
            switch await AgentsApprovalGate.confirm(reason: String(localized: "Approve a command for “\(card.title)”")) {
            case .allowed: self?.settle(card, allow: true)
            case .cancelled: break
            case .refused(let why): self?.refuse(why)
            }
        }
    }

    private func settle(_ card: AgentAskCard, allow: Bool) {
        act(on: card.sessionID, said: allow ? String(localized: "Approved") : String(localized: "Denied")) {
            await AgentsHub.shared.approve(card.id, ask: card.ask.id, allow: allow)
        }
    }

    private func answer(_ card: AgentAskCard, with option: String) {
        guard SteerGate.steer(from: self, lead: .decision(card.ask.lead, isCommand: false), { [weak self] in self?.answer(card, with: option) }) else { return }
        act(on: card.sessionID, said: String(localized: "Answered")) {
            await AgentsHub.shared.answer(card.id, ask: card.ask.id, option: option)
        }
    }

    private func confirmStop(_ target: AgentsPeekTarget) {
        let alert = UIAlertController(
            title: String(localized: "Stop “\(target.title)”?"), message: String(localized: "The agent ends the turn it is on."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: String(localized: "Stop"), style: .destructive) { [weak self] _ in
                self?.act(on: target.sessionID, said: String(localized: "Stop sent")) { await AgentsHub.shared.stop(target.key) }
            })
        present(alert, animated: true)
    }

    private func act(on session: String, said: String, _ work: @escaping @MainActor () async -> AgentTower.Reply) {
        let hub = AgentsHub.shared
        hub.acquire()
        Task { [weak self] in
            let reply = await work()
            hub.release()
            switch reply {
            case .sent:
                Theme.Haptics.success()
                self?.toast(said)
            case .needsChat: self?.openAgentChat(session)
            case .failed(let why): self?.refuse(why)
            }
        }
    }

    private func refuse(_ why: String) {
        MidgarLog.error("an agent could not be told from the window's menu", category: .session)
        Theme.Haptics.error()
        toast(why)
    }

    /// A closer look at one agent over Home, fed by the tower for as long as it is up.
    private func look(at target: AgentsPeekTarget) {
        let feed = ColosseumFeed()
        let sheet = AgentPeekViewController(target: target, hub: AgentsHub.shared)
        feed.onNews = { [weak sheet, weak feed] in
            if let sheet, let feed { sheet.update(board: feed.news.board) }
        }
        sheet.onOpenChat = { [weak self, weak sheet] _, session in
            sheet?.dismiss(animated: true) { self?.openAgentChat(session) }
        }
        sheet.onDismiss = { feed.suspend() }
        sheet.modalPresentationStyle = .pageSheet
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        sheet.sheetPresentationController?.prefersGrabberVisible = true
        feed.resume()
        present(sheet, animated: true)
    }
}
