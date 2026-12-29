import CodingAgentKit
import TailscodeCore
import UIKit

extension SessionListViewModel {
    /// Sends a nudge to every chosen chat at once, straight to its server on the model and level
    /// its row names, then lists the servers again, because the chats it reached have just begun
    /// a turn and their rows should say so.
    func sendNudge(_ nudge: ChatNudge, to entries: [SessionEntry]) async -> ChatNudgeOutcome {
        var backends: [String: any CodingAgentBackend] = [:]
        for entry in entries where backends[entry.profileID] == nil {
            backends[entry.profileID] = backend(for: entry)
        }
        let resolved = backends
        let outcome = await ChatNudgeRun.send(nudge, to: entries) { resolved[$0.profileID] }
        if outcome.sent > 0 { await load(fresh: true) }
        return outcome
    }

    /// One menu item for each nudge a listed chat can take now, none while its turn is out.
    func nudgeActions(
        for entry: SessionEntry, report: @escaping @MainActor (ChatNudgeOutcome) -> Void
    ) -> [UIAction] {
        guard !ChatNudge.turnOpen(entry) else { return [] }
        return ChatNudge.all.map { nudge in
            UIAction(
                title: nudge.title, subtitle: nudge.hint, image: UIImage(systemName: nudge.symbol)
            ) { [weak self] _ in
                Theme.Haptics.send()
                Task { [weak self] in
                    guard let self else { return }
                    report(await self.sendNudge(nudge, to: [entry]))
                }
            }
        }
    }

    /// The menu item that ends the work a listed chat carries between turns, nil where there is
    /// none or its server cannot end it.
    func backgroundStopAction(
        for entry: SessionEntry, in state: SessionRowState?, stop: @escaping @MainActor (SessionEntry) -> Void
    ) -> UIAction? {
        guard state?.carriesBackgroundWork == true, supportsBackgroundStop(entry) else { return nil }
        return BackgroundStop.action { stop(entry) }
    }

    /// What can be done about a listed chat that waits for memory: go on now, or let the turn go.
    /// None where it does not wait.
    func pendingActions(for entry: SessionEntry, in state: SessionRowState?) -> [UIAction] {
        guard state?.isPending == true, backend(for: entry) != nil else { return [] }
        return [
            UIAction(
                title: PendingReading.resumeTitle, subtitle: String(localized: "Without waiting for more memory"),
                image: UIImage(systemName: "play.fill")
            ) { [weak self] _ in
                Theme.Haptics.send()
                Task { [weak self] in await self?.settlePending(entry) { try await $0.resumeInterruption(sessionID: $1) } }
            },
            UIAction(
                title: PendingReading.dismissTitle,
                subtitle: String(localized: "Nothing more happens until you write"), image: UIImage(systemName: "xmark")
            ) { [weak self] _ in
                Theme.Haptics.selection()
                Task { [weak self] in await self?.settlePending(entry) { try await $0.dismissInterruption(sessionID: $1) } }
            },
        ]
    }

    /// Tells the chat's server what to do with the turn it set aside, then lists again so the row
    /// says what came of it.
    private func settlePending(
        _ entry: SessionEntry, _ answer: (any CodingAgentBackend, String) async throws -> Void
    ) async {
        guard let backend = backend(for: entry) else { return }
        do {
            try await answer(backend, entry.session.id)
        } catch {
            onError?(Self.readable(error))
        }
        await load(fresh: true)
    }
}
