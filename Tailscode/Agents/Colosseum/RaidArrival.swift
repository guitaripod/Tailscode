import Foundation
import MidgarCore
import TailscodeCore
import UIKit

/// The raid's art and score on their way to this device. They weigh as much as a quarter of the app, so it leaves them
/// out and fetches them the first time somebody goes to the raid (`RaidPack`). Until they are here the room that was
/// looked into before stays (`ColosseumStyleStore.shown`), and `RaidArrivalView` says how far they are.
@MainActor
final class RaidArrival {
    static let shared = RaidArrival()
    /// Posted when there is something new to say of it.
    static let didChange = Notification.Name("tailscode.raidArrival.didChange")

    private(set) var state = RaidPack.store.state(of: RaidPack.pack)
    private var hasPrepared = false
    private var stay = UIBackgroundTaskIdentifier.invalid

    /// Whether there is a raid to look into.
    var isHere: Bool { RaidArt.isThere }

    private init() {
        RaidPack.open()
        RaidPack.store.watch { [weak self] _, _ in Task { @MainActor in self?.read() } }
    }

    /// Somebody wants to look into the raid: fetches what it is made of, unless it is here or on its way.
    func fetch() {
        guard !isHere else { return }
        RaidPack.store.install(RaidPack.pack)
    }

    /// The raid is what the Colosseum opens on, which nobody has done yet: fetches it where that costs nothing, once a
    /// launch.
    func prepare() {
        guard !isHere, !hasPrepared, ColosseumStyleStore.current.room == .raid else { return }
        hasPrepared = true
        RaidPack.store.install(RaidPack.pack, quietly: true)
    }

    private func read() {
        let was = state
        state = RaidPack.store.state(of: RaidPack.pack)
        guard state != was else { return }
        if case .installing = state { finishAway() } else { rest() }
        switch state {
        case .installed:
            MidgarLog.info("raid art is here: \(RaidPack.open())", category: .ui)
            NotificationCenter.default.post(name: ColosseumStyleStore.didChange, object: nil)
        case .failed(let why): MidgarLog.notice("raid art did not come: \(why)", category: .ui)
        case .absent, .installing: break
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// Somebody who looks at another app while it comes finds it here when they are back.
    private func finishAway() {
        guard stay == .invalid else { return }
        stay = UIApplication.shared.beginBackgroundTask(withName: "raid art") { [weak self] in MainActor.assumeIsolated { self?.rest() } }
    }

    private func rest() {
        guard stay != .invalid else { return }
        UIApplication.shared.endBackgroundTask(stay)
        stay = .invalid
    }
}
