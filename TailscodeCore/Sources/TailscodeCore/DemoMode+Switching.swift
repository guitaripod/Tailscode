import Foundation

extension DemoMode {
    /// Keeps whether this device lives in the demo world, for this launch and every one after.
    public static func turn(_ isOn: Bool) {
        UserDefaults.standard.set(isOn, forKey: defaultsKey)
        flag.turned(to: isOn)
        MarkLookStore.demoDidChange()
    }

    public static func enter() {
        DemoNudge.reset()
        turn(true)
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
        turn(false)
    }

    /// Whether a machine is one of a demo's that is over. Its chats open nowhere any more, so what a listing or an
    /// arrangement kept of them is left out when it is read again.
    public static func isOver(for profileID: String) -> Bool {
        profileID.hasPrefix(DemoWorld.profilePrefix) && !isActive
    }
}
