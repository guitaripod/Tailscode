import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// A server's cores in its own expander: read when the row is built or refreshed, the switch and
/// Measure sent to the machine, and every answer painted whole, since the setting is the
/// machine's and the answer is what it now is.
extension ServerManager {
    func checkCores(_ profile: ConnectionProfile) {
        let id = profile.id
        Task { [weak self] in
            guard let backend = await ServerDirectory.shared.backend(for: profile) as? any CoreYieldingBackend
            else { return }
            let cores = await Self.within(15, { try? await backend.machineCores() })
            Gtk.onMain { [weak self] in self?.renderCores(cores, profileID: id) }
        }
    }

    func renderCores(_ cores: MachineCores?, profileID: String) {
        guard let slots = rows[profileID], let wrapper = slots.coresWrapper, let box = slots.coresBox else { return }
        guard let cores, MachineCoresReading.isShown(cores) else {
            gtk_widget_set_visible(wrapper, 0)
            return
        }
        box.apply(cores)
        gtk_widget_set_visible(wrapper, 1)
        if MachineCoresReading.measuresOnFirstLook(cores), rows[profileID]?.coresMeasured != true {
            rows[profileID]?.coresMeasured = true
            measureCores(profileID: profileID)
        }
        if MachineCoresReading.follows(cores) { follow(profileID: profileID) }
    }

    /// While this window is open and something can change on the machine by itself (the person
    /// stepping away, a game starting or ending), reads it again every few seconds, so that shows
    /// up here without a refresh. A read nobody answered (a server restarting) asks again rather
    /// than leaving the card standing still.
    private func follow(profileID: String) {
        guard let slots = rows[profileID], !slots.coresPolling,
            let profile = profiles.first(where: { $0.id == profileID })
        else { return }
        rows[profileID]?.coresPolling = true
        Task { [weak self] in
            try? await Task.sleep(for: MachineCoresReading.awayRefresh)
            let backend = await ServerDirectory.shared.backend(for: profile) as? any CoreYieldingBackend
            let cores = await Self.within(10, { try? await backend?.machineCores() })
            Gtk.onMain { [weak self] in
                guard let self, self.rows[profileID] != nil else { return }
                self.rows[profileID]?.coresPolling = false
                if let cores {
                    self.renderCores(cores, profileID: profileID)
                } else {
                    self.follow(profileID: profileID)
                }
            }
        }
    }

    func setCoreYield(_ enabled: Bool, profileID: String) {
        coresCall(profileID: profileID, seconds: 15) { try? await $0.setCoreYield(enabled) }
    }

    func setCoreAway(_ change: CoreAwayChange, profileID: String) {
        coresCall(profileID: profileID, seconds: 15) {
            try? await $0.setCoreAway(
                enabled: change.enabled, after: change.after, onLock: change.onLock, holds: change.holds)
        }
    }

    func setCoreGame(_ enabled: Bool, profileID: String) {
        coresCall(profileID: profileID, seconds: 15) { try? await $0.setCoreGame(enabled) }
    }

    func setCoreLend(_ count: Int, profileID: String) {
        coresCall(profileID: profileID, seconds: 15) { try? await $0.setCoreLend(count) }
    }

    func measureCores(profileID: String) {
        rows[profileID]?.coresBox?.beginMeasuring()
        coresCall(profileID: profileID, seconds: 60) { try? await $0.probeCores() }
    }

    /// Sends one press and paints what the machine answers; no answer leaves the last picture
    /// standing with a line that says so.
    private func coresCall(
        profileID: String, seconds: Int,
        _ call: @escaping @Sendable (any CoreYieldingBackend) async -> MachineCores?
    ) {
        guard let profile = profiles.first(where: { $0.id == profileID }) else { return }
        Task { [weak self] in
            guard let backend = await ServerDirectory.shared.backend(for: profile) as? any CoreYieldingBackend
            else { return }
            let cores = await Self.within(seconds, { await call(backend) })
            Gtk.onMain { [weak self] in
                guard let cores else {
                    self?.rows[profileID]?.coresBox?.showFailed()
                    return
                }
                self?.renderCores(cores, profileID: profileID)
            }
        }
    }
}
