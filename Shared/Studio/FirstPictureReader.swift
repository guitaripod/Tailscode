import TailscodeCore

extension FirstPicture.Reader {
    /// Whoever holds this device, by what the copy they run has been paid.
    @MainActor
    static func here(
        isTold: Bool = false, asks: FirstPictureAsk? = nil, device: DeviceStanding? = nil, wantsComputer: Bool = false
    ) -> FirstPicture.Reader {
        let isLocked = SteerGate.showsLock
        let isLent = !SteerGate.isOpen || (ProAccess.shared.sellsPro && !ProAccess.shared.isPro)
        return FirstPicture.Reader(
            price: isLocked ? .pro : isLent ? .week : .free, isTold: isTold, paintsFirst: asks != nil && !isLocked,
            cloud: CloudDesk.shared.teaser, device: device, wantsComputer: wantsComputer, hasAsked: asks != nil)
    }
}
