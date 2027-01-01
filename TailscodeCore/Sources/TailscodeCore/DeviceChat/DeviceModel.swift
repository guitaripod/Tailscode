import Foundation

/// The model inside the device (``DeviceChat``), as the rest of the app names it.
public enum DeviceModel {
    public static let id = "on-device"

    /// What it is called wherever a chat names the model it runs on.
    public static var name: String { Localized.text("On-device model") }
}
