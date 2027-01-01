import CodingAgentKit
import CodingAgentKitApple
import Foundation

/// A chat with the model that ships inside the device (Apple Intelligence on Apple's platforms),
/// answered here with no server, no network and no account.
///
/// It is one more machine in every list rather than a screen of its own, so a chat with it is
/// pinned, searched, saved, renamed and carried to another model like any other. It is never among
/// the servers: no price counts it, nothing asks it for an update and no address leads to it.
public enum DeviceChat {
    public static let profileID = "device-model"
    /// The scheme of an address no request can be made to, which tells it from a server wherever
    /// only its profile is at hand.
    static let scheme = "on-device"
    /// The agent its conversations are with, and the door its one model is filed under.
    public static let agentID = "apple-intelligence"
    /// A product's name, never translated.
    public static let agentName = NeuralGistDeviceWords.appleIntelligence
    public static let modelID = DeviceModel.id
    /// The message that is the line above which the model no longer reads.
    public static let seamID = "device-chat-seam"

    public static let selection = ModelSelection(providerID: agentID, modelID: modelID)

    public static let profile = ConnectionProfile(
        id: profileID, name: agentName, backend: .claudeCode, baseURL: URL(string: "\(scheme)://localhost")!,
        username: ProbeSweep.bridgeUsername)

    /// Whether a machine's chats were promised to stay on this device: no model elsewhere reads
    /// them by itself, and nothing one names is fetched from the web by itself.
    public static func staysHere(profileID: String) -> Bool { profileID == Self.profileID }
}

extension ModelSource {
    /// The model a chat here is on when none was picked and there is no server to have a default: the
    /// device's own, the only one it has.
    var onlyModel: ModelSelection? { profileID == DeviceChat.profileID ? DeviceChat.selection : nil }
}

extension ConnectionProfile {
    /// Whether this is the model inside the device (``DeviceChat``) and no server.
    public var isDeviceChat: Bool { baseURL.scheme == DeviceChat.scheme }

    /// Whether this names a server that can be asked for something: neither this computer's folder
    /// of chats nor the model inside the device.
    public var isServer: Bool { !isLocalChats && !isDeviceChat }
}
