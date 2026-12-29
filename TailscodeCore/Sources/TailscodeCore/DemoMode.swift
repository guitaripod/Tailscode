import Foundation

/// Whether this device is currently living in the scripted demo world. One defaults key on every
/// client, so first-run "Try the demo" and leaving when a real server is saved speak the same
/// fact. A demo asked for on the command line is not that fact: it lasts as long as the process
/// that was asked, and leaves nothing behind for the next launch to find.
public enum DemoMode {
    public static let defaultsKey = "tailscode.demoMode"

    nonisolated(unsafe) private static var thisLaunch = false
    private static let flag = HeldFlag(defaultsKey)

    public static var isActive: Bool {
        get { thisLaunch || flag.isOn }
        set {
            UserDefaults.standard.set(newValue, forKey: defaultsKey)
            flag.turned(to: newValue)
            MarkLookStore.demoDidChange()
        }
    }

    public static func enter() {
        DemoNudge.reset()
        isActive = true
        QuotaUnitForm.stage()
    }

    /// `--demo`: the world for this one launch. A screenshot, a recording or a check run with the
    /// flag shares its defaults with the app the person actually uses, so writing the choice down
    /// would put that app into the demo on its next launch, and every launch after.
    public static func enterForThisLaunch() {
        thisLaunch = true
        MarkLookStore.demoDidChange()
        QuotaUnitForm.stage()
    }

    public static func leave() {
        thisLaunch = false
        isActive = false
    }

    /// Whether a machine is one of a demo's that is over. Its chats open nowhere any more, so what a listing or an
    /// arrangement kept of them is left out when it is read again.
    public static func isOver(for profileID: String) -> Bool {
        profileID.hasPrefix(DemoWorld.profilePrefix) && !isActive
    }
}
