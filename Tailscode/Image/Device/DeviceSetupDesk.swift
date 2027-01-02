import MidgarCore
import TailscodeCore
import UIKit

/// Gets the model onto this device and takes it off again, once for every screen that shows it.
///
/// It is fetched by the system, whether the app is open or not, and put together and made ready for the chip here.
/// One that was on its way when the app was ended is gone on with at the next launch.
@MainActor
final class DeviceSetupDesk {
    static let shared = DeviceSetupDesk()
    /// Posted whenever it came further, about twice a second while the model comes.
    static let changed = Notification.Name("DeviceSetupDesk.changed")
    private static let wantedKey = "tailscode.image.device.wanted"
    private static let beat: TimeInterval = 0.5
    private static let attempts = 4

    /// What has to be free for it. The system unpacks what it fetches as it comes and the model is made of the same
    /// bytes, so it is hardly more than the model takes in the end.
    private static let needed = DeviceModelPack.room + 600_000_000

    private(set) var setup = DeviceSetup(isReady: false)
    private var engine: (any DeviceImageEngine)?
    private var courier: (any DeviceModelCourier)?
    private var chip = ""
    private var work: Task<Void, Never>?
    private var spoke = Date.distantPast
    private var isWanted: Bool {
        get { UserDefaults.standard.bool(forKey: Self.wantedKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.wantedKey) }
    }

    private init() {}

    /// Takes in what paints on this device and who brings its model. Called once, where the device can have it.
    func install(_ engine: any DeviceImageEngine, courier: any DeviceModelCourier, chip: String) {
        self.engine = engine
        self.courier = courier
        self.chip = chip
        DeviceModelPack.sweep(beside: DeviceImageGen.folder)
        setup = DeviceSetup(isReady: engine.isReady)
        publish()
        if isWanted { engine.isReady ? isWanted = false : begin() }
    }

    func begin() {
        guard !setup.isUnderWay, setup.stage != .ready, let engine, let courier else { return }
        let free = DownloadCenter.freeSpace
        setup.begin()
        guard free >= Self.needed else {
            setup.stop(.room(free: free, needed: Self.needed))
            return publish()
        }
        MidgarLog.info("device setup: begun, \(free) bytes free", category: .deviceImage)
        isWanted = true
        DeviceSetupTask.shared.begin { [weak self] in self?.halt() }
        publish()
        work = Task { [weak self] in await self?.run(engine, courier) }
    }

    /// Calls it off. What came so far is let go of.
    func stop() {
        guard setup.isUnderWay else { return }
        end()
        setup.clear()
        publish()
        Task { [courier] in await courier?.letGo() }
    }

    /// Frees what the model takes. The pictures it painted stay.
    func remove() {
        guard setup.stage == .ready, let engine else { return }
        setup.clear()
        publish()
        MidgarLog.info("device setup: the model is removed", category: .deviceImage)
        Task { [courier] in
            await engine.forget()
            await Task.detached { try? FileManager.default.removeItem(at: DeviceImageGen.folder) }.value
            await courier?.letGo()
            self.publish()
        }
    }

    /// The system's own card was stopped, or the system wanted the time back. It goes on with one press.
    private func halt() {
        guard setup.stage == .fetching else { return }
        end()
        setup.stop(.halted)
        publish()
    }

    private func end() {
        work?.cancel()
        work = nil
        isWanted = false
        DeviceSetupTask.shared.end(well: false)
    }

    private func run(_ engine: any DeviceImageEngine, _ courier: any DeviceModelCourier) async {
        do {
            let pack = try await courier.bring { [weak self] fraction, total in
                DispatchQueue.main.async { MainThread.call { self?.heard(fraction, total) } }
            }
            let chip = chip
            try await Task.detached(priority: .userInitiated) {
                try DeviceModelPack.unpack(pack, for: chip, to: DeviceImageGen.folder)
            }.value
            try Task.checkCancellation()
            setup.arrived()
            isWanted = false
            DeviceSetupTask.shared.end(well: true)
            publish()
            await courier.letGo()
            try await prepare(engine)
            try Task.checkCancellation()
            finish()
        } catch {
            guard !Task.isCancelled else { return }
            MidgarLog.error("device setup: \(setup.stage) stopped by \(error)", category: .deviceImage)
            let isBroken = error is DeviceModelPack.Failure || error is DeviceImageError
            if isBroken { try? FileManager.default.removeItem(at: DeviceImageGen.folder) }
            end()
            setup.stop(Self.trouble(error, isBroken: isBroken))
            publish()
        }
    }

    private static func trouble(_ error: any Error, isBroken: Bool) -> DeviceSetup.Trouble {
        if DownloadTransfer.isFull(error) { return .room(free: DownloadCenter.freeSpace, needed: needed) }
        return isBroken ? .broken : .unreachable
    }

    /// Has the system prepare the model while the app is in front, which is the only time it may. An app that was left
    /// in the middle of it goes on when it is back, and one short of memory leaves it to the first picture.
    private func prepare(_ engine: any DeviceImageEngine) async throws {
        for _ in 0..<Self.attempts {
            await Self.untilInFront()
            do {
                return try await engine.prepare { [weak self] fraction in
                    DispatchQueue.main.async { MainThread.call { self?.prepared(fraction) } }
                }
            } catch DeviceImageError.noRoom {
                return
            } catch is CancellationError {
                try Task.checkCancellation()
                try await Task.sleep(for: .seconds(1))
            }
        }
    }

    private static func untilInFront() async {
        guard UIApplication.shared.applicationState == .background else { return }
        for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) { return }
    }

    private func heard(_ fraction: Double, _ total: Int?) {
        guard setup.stage == .fetching else { return }
        setup.heard(fraction, of: total)
        guard Date().timeIntervalSince(spoke) >= Self.beat else { return }
        spoke = Date()
        DeviceSetupTask.shared.show(setup)
        publish()
    }

    private func prepared(_ fraction: Double) {
        setup.prepared(fraction)
        publish()
    }

    private func finish() {
        work = nil
        setup.finish()
        MidgarLog.info("device setup: done", category: .deviceImage)
        publish()
        guard !DeviceSetupViewController.isInView else { return }
        StudioNotices.shared.tell(DeviceSetupWords.done)
    }

    private func publish() {
        DeviceImageGen.setStanding(setup.standing)
        ImageStudio.shared.followDevice()
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    #if DEBUG
        /// Puts a stage on it that no device had to reach: `absent`, `starting`, `fetching`, `preparing`,
        /// `unreachable`, `halted`, `room`, `broken` or `ready`.
        func pose(_ name: String) {
            var posed = DeviceSetup(isReady: name == "ready")
            let start = Date(timeIntervalSinceNow: -60)
            if name != "absent" { posed.begin(now: start) }
            if !["absent", "starting", "room"].contains(name) {
                for second in 1...60 { posed.heard(Double(second) / 140, now: start.addingTimeInterval(Double(second))) }
            }
            switch name {
            case "preparing": posed.arrived(); posed.prepared(0.4)
            case "unreachable": posed.stop(.unreachable)
            case "halted": posed.stop(.halted)
            case "room": posed.stop(.room(free: 3_100_000_000, needed: Self.needed))
            case "broken": posed.stop(.broken)
            default: break
            }
            setup = posed
            NotificationCenter.default.post(name: Self.changed, object: nil)
        }
    #endif
}
