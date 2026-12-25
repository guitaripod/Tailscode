import CodingAgentKit
import CodingAgentKitApple
import Foundation
import MidgarCore
import TailscodeCore
import UIKit

/// The model inside this device, beside the servers. What lists, opens, searches or moves a chat asks for the machines;
/// what counts, checks, updates or is billed for a server asks for the servers (`profiles`), which never hold it.
extension ConnectionController {
    /// Every machine whose chats this copy shows: the servers it connects and, last, the model inside the device.
    var machines: [ConnectionProfile] { profiles + (offersDeviceChat ? [DeviceChat.profile] : []) }

    func machine(_ id: String) -> ConnectionProfile? { machines.first { $0.id == id } }

    /// Whether the model inside the device stands among the machines. A newcomer with no server still meets the welcome,
    /// the demo world is all scripted, and a staged launch keeps the screens its pictures are compared with.
    var offersDeviceChat: Bool {
        guard hasConnection, !isDemoMode, !Self.isStaged else { return false }
        return DeviceChatDesk.shared.isOffered
    }

    /// Whether a new chat with it could be answered now, which is when it is offered as a place to start one.
    var answersOnDevice: Bool { offersDeviceChat && DeviceChatDesk.shared.readiness == .ready }

    /// A backend for every machine, for the lists that show the chats of all of them.
    func allMachines() -> [(profile: ConnectionProfile, backend: any CodingAgentBackend)] {
        machines.compactMap { profile in makeBackend(for: profile).map { (profile, $0) } }
    }

    /// `TAILSCODE_DEVICE_CHAT=1` lets a staged launch show it all the same.
    private static let isStaged: Bool = {
        #if DEBUG
            let environment = ProcessInfo.processInfo.environment
            guard environment["TAILSCODE_DEVICE_CHAT"] == nil else { return false }
            return environment.keys.contains { $0.hasPrefix("TAILSCODE_") }
                || ProcessInfo.processInfo.arguments.contains("--demo")
        #else
            return false
        #endif
    }()

    /// Rebuilds every screen when the model begins or stops being listed.
    func watchDeviceChat() {
        var offered = offersDeviceChat
        NotificationCenter.default.addObserver(
            forName: DeviceChatDesk.didChange, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let now = ConnectionController.shared.offersDeviceChat
                MidgarLog.info("device chat: \(DeviceChatDesk.shared.readiness), listed \(now)", category: .connection)
                guard now != offered else { return }
                offered = now
                ConnectionController.shared.machinesChanged()
            }
        }
    }
}

/// A machine's mark in a menu, a list or the side of the window: its agent's, and for the model inside the device the
/// device's own shape, since a row that only knows its machine by id has no profile to ask.
@MainActor
enum MachineMark {
    static func symbol(profileID: String, backend: AgentType) -> String {
        guard profileID == DeviceChat.profileID else { return backend.symbolName }
        return UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    static func color(profileID: String, backend: AgentType) -> UIColor {
        profileID == DeviceChat.profileID ? .systemMint : backend.brandColor
    }

    static func icon(_ profile: ConnectionProfile) -> UIImage? {
        UIImage(systemName: profile.symbolName)?.withTintColor(profile.brandColor, renderingMode: .alwaysOriginal)
    }
}

extension ConnectionProfile {
    @MainActor var symbolName: String { MachineMark.symbol(profileID: id, backend: backend) }
    @MainActor var brandColor: UIColor { MachineMark.color(profileID: id, backend: backend) }
}
