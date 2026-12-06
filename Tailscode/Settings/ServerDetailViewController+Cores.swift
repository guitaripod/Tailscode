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
}
