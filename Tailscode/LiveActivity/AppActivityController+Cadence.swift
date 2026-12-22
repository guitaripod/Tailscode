import Foundation
import MidgarCore
import TailscodeCore
import UIKit

/// A working card is written at most once every `LiveActivityCadence.progressGap` while its work
/// only moves on, because every write wakes the widget extension to draw every presentation of the
/// card again. A card that starts, comes to need the person or stops needing them, or settles is
/// written at once. A row is held by its board instead (`BoardDeck`), which says every busy row of
/// its server in one write.
extension AppActivityController {
    /// Whether nobody can see a card: the app is in front, where iOS shows none, and no dashboard
    /// shows them beside it.
    var isUnseen: Bool { inFront && !isDriving }

    /// Tells the servers and the boards that somebody can see the cards again, or no longer can.
    func seenChanged() {
        reregisterAll()
        BoardDeck.shared.setUnseen(isUnseen)
        if !isUnseen { writeEveryHeld() }
    }

    static func observeLeaving() {
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { shared.writeEveryHeld() }
        }
    }

    /// Whether the change from what the card shows to `state` cannot wait: the turn came to need
    /// the person, or stopped needing them.
    static func turnsOnPerson(_ state: State, from shown: State) -> Bool {
        LiveActivityCadence.isUrgent(
            from: shown.detail.flatMap(LiveActivityDetail.init(rawValue:)),
            to: state.detail.flatMap(LiveActivityDetail.init(rawValue:)))
    }

    /// Whether the change to `state` waits out the gap since the card's last write. A change that
    /// waits is kept with the entry and written as it stands once the gap has passed; a later
    /// change replaces it.
    func holds(_ entry: Entry, _ sessionID: String, _ state: State, urgent: Bool) -> Bool {
        guard !urgent, !entry.activity.isRow else { return false }
        let now = Date()
        let due = LiveActivityCadence.writeAt(urgent: false, lastWrite: entry.pushedAt, now: now, unseen: isUnseen)
        guard due > now else { return false }
        var entry = entry
        defer { entries[sessionID] = entry }
        entry.held = state
        if entry.heldWrite == nil {
            let wait = due.timeIntervalSince(now)
            entry.heldWrite = Task { [weak self] in
                guard (try? await Task.sleep(for: .seconds(wait))) != nil else { return }
                self?.writeHeld(sessionID)
            }
        }
        return true
    }

    /// The newest the card has to say: what waits out the gap, or what it shows.
    func latest(_ sessionID: String, _ entry: Entry) -> State {
        entry.held ?? current(sessionID, entry)
    }

    /// Forgets what waited, because a write is saying the card as it stands now.
    func dropHeld(_ sessionID: String) {
        guard entries[sessionID]?.held != nil || entries[sessionID]?.heldWrite != nil else { return }
        entries[sessionID]?.heldWrite?.cancel()
        entries[sessionID]?.heldWrite = nil
        entries[sessionID]?.held = nil
    }

    /// Writes what waited, unless the card already says it: a push may have brought it meanwhile,
    /// and a card that settled says the ending instead.
    private func writeHeld(_ sessionID: String) {
        entries[sessionID]?.heldWrite = nil
        guard isTracking(sessionID), var entry = entries[sessionID], let held = entry.held else { return }
        entry.held = nil
        let shown = current(sessionID, entry)
        guard !shown.isSettled, !Self.sameFacts(held, shown) || Self.movedOn(held, from: shown) else {
            entries[sessionID] = entry
            return
        }
        entry.state = held
        entry.pushedAt = Date()
        entries[sessionID] = entry
        write(sessionID, entry.activity, held, progress: true)
    }

    /// Says everything that waits as the app leaves the screen, so the card the person sees next is
    /// never behind the turn it follows.
    func writeEveryHeld() {
        let waiting = entries.compactMap { $0.value.held == nil ? nil : $0.key }
        for sessionID in waiting { writeHeld(sessionID) }
        Task.detached { await BoardDeck.shared.writeEveryHeld() }
        if !waiting.isEmpty {
            MidgarLog.info("Live Activity wrote \(waiting.count) held as the app left", category: .chat)
        }
    }
}
