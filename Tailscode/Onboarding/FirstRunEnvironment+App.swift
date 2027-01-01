import MidgarCore
import TailscodeCore
import UIKit

extension FirstRunEnvironment {
    @MainActor
    static func app() -> FirstRunEnvironment {
        FirstRunEnvironment(
            offersDemo: !ConnectionController.shared.isDemoMode,
            profiles: {
                await MainActor.run {
                    ConnectionController.shared.profiles.filter {
                        !$0.id.hasPrefix(DemoWorld.profilePrefix)
                    }
                }
            },
            save: { profile, password in
                await MainActor.run {
                    do {
                        try ConnectionController.shared.save(profile, password: password)
                        SetupReminderDesk.cancel()
                        return .saved
                    } catch is ConnectionController.ProRequired {
                        return .needsPro
                    } catch {
                        return .failed(error.localizedDescription)
                    }
                }
            },
            move: { await BridgeMoveDesk.shared.accept($0) },
            log: { MidgarLog.info($0, category: .connection) })
    }
}

extension BridgeMoveDesk {
    /// Called once at launch, before the first listing. `TAILSCODE_MOVE_FIXTURE=<name>` in a
    /// debug build stands the desk on one state of `BridgeMoveFixtures` instead, so Home's card
    /// can be looked at with no machine to move, and `TAILSCODE_MOVING_DAY_FIXTURE=<name>` stands
    /// the moving day on one of `MovingDayFixtures`.
    @MainActor
    func startForApp() {
        #if DEBUG
            let staged = ProcessInfo.processInfo.environment
            if let day = staged["TAILSCODE_MOVING_DAY_FIXTURE"].flatMap(MovingDayFixtures.day) {
                MovingDayDesk.shared.stand(on: day)
            }
            if let board = staged["TAILSCODE_MOVE_FIXTURE"].flatMap(BridgeMoveFixtures.board) {
                return stand(on: board)
            }
        #endif
        start(.app(), profiles: ConnectionController.shared.savedProfiles)
    }
}

extension BridgeMoveEnvironment {
    /// The move to one server over this app's saved servers. A change to them reaches every
    /// screen the way any other does (`ConnectionController.didChange`); the board reaches Home
    /// through the machine desk.
    @MainActor
    static func app() -> BridgeMoveEnvironment {
        BridgeMoveEnvironment(
            servers: { await MainActor.run { ConnectionController.shared.moveServers } },
            password: { id in await MainActor.run { ConnectionController.shared.password(for: id) } },
            replace: { profile, password in
                try await MainActor.run {
                    try ConnectionController.shared.replace(profile, password: password)
                }
            },
            remove: { id, survivor in
                try await MainActor.run { try ConnectionController.shared.retire(id, survivor: survivor) }
            },
            update: BridgeMoveEnvironment.updating(through: UpdateMonitor.driver),
            changed: { _ in
                DispatchQueue.main.async { MachineDesk.shared.moveBoardChanged() }
            },
            moved: { move in
                DispatchQueue.main.async { MachineRouter.home?.reopen(after: move) }
            },
            log: { MidgarLog.info($0, category: .connection) })
    }
}

extension ConnectionController {
    /// Every saved server as the move to one server reads it.
    var moveServers: [BridgeMoveEnvironment.Server] {
        savedProfiles.map { BridgeMoveEnvironment.Server(profile: $0, resting: isResting($0.id)) }
    }
}

extension FirstRunPlatform {
    @MainActor
    static var current: FirstRunPlatform { DeviceWord.isPad ? .iPad : .iPhone }
}
