import Foundation

/// Whether this device is currently living in the scripted demo world. One defaults key on every
/// client, so first-run "Try the demo" and leaving when a real server is saved speak the same
/// fact. A demo asked for on the command line is not that fact: it lasts as long as the process
/// that was asked, and leaves nothing behind for the next launch to find.
public enum DemoMode {
    public static let defaultsKey = "tailscode.demoMode"

    nonisolated(unsafe) static var thisLaunch = false
    static let flag = HeldFlag(defaultsKey)

    public static var isActive: Bool { thisLaunch || flag.isOn }
}
