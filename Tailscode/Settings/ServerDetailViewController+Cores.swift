import MidgarCore
import CodingAgentKit
import TailscodeCore
import UIKit

extension ServerDetailViewController {
    /// The setting is the machine's, so the card is drawn from what the machine answers, and a
    /// press nobody answered puts the switch back where the machine last said it was.
    func setCoreYield(_ enabled: Bool) {
        guard let backend = backend as? any CoreYieldingBackend else { return }
        Task { [weak self] in
            let updated = try? await backend.setCoreYield(enabled)
            guard let self else { return }
            if let updated { self.cores = updated }
            self.coresFailed = updated == nil
            self.reconfigure([.cores])
        }
    }

    func setCoreAway(_ edit: MachineCoresView.AwayEdit) {
        guard let backend = backend as? any CoreYieldingBackend else { return }
        Task { [weak self] in
            let updated = try? await backend.setCoreAway(
                enabled: edit.enabled, after: edit.after, onLock: edit.onLock, holds: edit.holds)
            guard let self else { return }
            if let updated { self.cores = updated }
            self.coresFailed = updated == nil
            self.reconfigure([.cores])
        }
    }

    func setCoreGame(_ enabled: Bool) {
        guard let backend = backend as? any CoreYieldingBackend else { return }
        Task { [weak self] in
            let updated = try? await backend.setCoreGame(enabled)
            guard let self else { return }
            if let updated { self.cores = updated }
            self.coresFailed = updated == nil
            self.reconfigure([.cores])
        }
    }

    func setCoreLend(_ count: Int) {
        guard let backend = backend as? any CoreYieldingBackend else { return }
        Task { [weak self] in
            let updated = try? await backend.setCoreLend(count)
            guard let self else { return }
            if let updated { self.cores = updated }
            self.coresFailed = updated == nil
            self.reconfigure([.cores])
        }
    }

    /// While the page is on screen and something can change on the machine by itself (the person
    /// stepping away, a game starting or ending), asks again every few seconds, so it shows up here
    /// as it happens.
    func followCores() {
        guard coresFollow == nil, let backend = backend as? any CoreYieldingBackend else { return }
        coresFollow = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: MachineCoresReading.awayRefresh)
                guard let self, !Task.isCancelled else { return }
                guard let cores = self.cores, MachineCoresReading.follows(cores), !self.coresMeasuring
                else { continue }
                guard let updated = try? await backend.machineCores(), updated != self.cores else { continue }
                self.cores = updated
                self.reconfigure([.cores])
            }
        }
    }

    func measureCores() {
        guard let backend = backend as? any CoreYieldingBackend, !coresMeasuring else { return }
        coresMeasuring = true
        coresFailed = false
        reconfigure([.cores])
        Task { [weak self] in
            let updated = try? await backend.probeCores()
            guard let self else { return }
            self.coresMeasuring = false
            if let updated { self.cores = updated }
            self.coresFailed = updated == nil
            self.reconfigure([.cores])
            MidgarLog.info(
                "cores measured on \(self.profile.name): \(updated?.efficientShare.map { String(format: "%.2f", $0) } ?? "no answer")",
                category: .connection)
        }
    }

    #if DEBUG
        /// `TAILSCODE_CORES_DRIVE=away:on,after:60,lock:off,holds:off,lend:2` presses the card's controls in order, two
        /// seconds apart, so a device run walks the switch and the time with no hand on the phone.
        func driveCores(_ drive: String) async {
            for step in drive.split(separator: ",").map(String.init) {
                try? await Task.sleep(for: .seconds(2))
                guard let indexPath = dataSource.indexPath(for: .cores),
                    let cell = collectionView.cellForItem(at: indexPath) as? MachineCoresCardCell
                else { continue }
                MidgarLog.info("cores drive: \(step)", category: .connection)
                cell.coresView.debugPress(step)
            }
        }
    #endif
}
