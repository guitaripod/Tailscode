import Foundation

extension FirstPicture {
    /// Who is looking at the page, which only the client knows: what making a picture costs this copy, whether
    /// the device is told when the machine is done, and whether something asked for is painted by itself then.
    public struct Reader: Sendable, Equatable {
        public enum Price: Sendable, Equatable {
            /// Pro is owned, or this copy sells nothing.
            case free
            /// The Pro week is running or has yet to start.
            case week
            case pro
        }

        public var price: Price
        public var isTold: Bool
        public var paintsFirst: Bool
        /// The cloud, where it is offered to them.
        public var cloud: CloudTeaser?
        /// Where the device stands. One that paints by itself has this page only ever be one they asked for.
        public var device: DeviceStanding?
        /// They asked to see what it takes on a computer, on a page the cloud would lead.
        public var wantsComputer: Bool
        /// Something to paint is asked for already.
        public var hasAsked: Bool

        public init(
            price: Price = .free, isTold: Bool = false, paintsFirst: Bool = false, cloud: CloudTeaser? = nil,
            device: DeviceStanding? = nil, wantsComputer: Bool = false, hasAsked: Bool = false
        ) {
            self.price = price
            self.isTold = isTold
            self.paintsFirst = paintsFirst
            self.cloud = cloud
            self.device = device
            self.wantsComputer = wantsComputer
            self.hasAsked = hasAsked
        }
    }

    /// The face as `reader` should see it. What a picture costs stands beside what the download costs, before
    /// anything is downloaded.
    public func read(by reader: Reader) -> FirstPicture {
        var next = self
        switch phase {
        case .offer: next.facts.append(Fact(symbol: "tag", words: FirstPictureWords.price(reader.price)))
        case .working where reader.isTold: next.body = FirstPictureWords.told
        case .ready where reader.paintsFirst: next.body = FirstPictureWords.readyAsked
        default: break
        }
        if reader.device == .ready { return next.besideDevice() }
        if let cloud = reader.cloud {
            next = next.beside(cloud, wantsComputer: reader.wantsComputer, hasAsked: reader.hasAsked)
        }
        guard let device = reader.device, device.canBeSetUp else { return next }
        return next.offeringDevice(device, wantsComputer: reader.wantsComputer)
    }

    /// The same page with the device's own setup on it, before the cloud and after a computer, as they stand in
    /// every list. Where no computer ever will and there is no cloud, it leads.
    private func offeringDevice(_ standing: DeviceStanding, wantsComputer: Bool) -> FirstPicture {
        guard phase == .offer || phase == .trouble || phase == .impossible else { return self }
        var next = self
        var setup = Button(title: DeviceSetupWords.row, act: .setUpDevice)
        var note = DeviceSetupWords.rowDetail
        if case .arriving(let fraction) = standing {
            setup = Button(title: DeviceSetupWords.show, act: .setUpDevice)
            note = DeviceSetupWords.arriving(fraction)
        }
        if phase == .impossible, second == nil, button?.act != .cloud, let obstacle, !wantsComputer {
            next.title = FirstPictureWords.cloudTitle
            next.body = DeviceSetupWords.body
            next.facts = [
                Fact(symbol: "lock", words: DeviceSetupWords.stays),
                Fact(symbol: "arrow.down.circle", words: note),
                Fact(symbol: "desktopcomputer", words: obstacle),
            ]
            next.button = setup
            next.aside = Button(title: FirstPictureWords.useComputer, act: .computer)
            return next
        }
        (next.third, next.thirdNote) = (second, secondNote)
        (next.second, next.secondNote) = (setup, note)
        return next
    }

    /// The same page with the way back to the device, which paints while a computer is looked for or set up.
    private func besideDevice() -> FirstPicture {
        guard phase != .looking, phase != .ready else { return self }
        var next = self
        next.second = Button(title: PaintWords.instead(on: DeviceImageGen.name), act: .device)
        next.secondNote = PaintWords.offline
        return next
    }

    /// The same page with the cloud on it: ahead of a computer that never will paint, and behind every other.
    /// While one is being set up it is there for the picture that was asked for and never before, because
    /// until then there is nothing it could paint.
    private func beside(_ cloud: CloudTeaser, wantsComputer: Bool, hasAsked: Bool) -> FirstPicture {
        var next = self
        switch phase {
        case .looking, .ready: return self
        case .impossible:
            guard let obstacle, !wantsComputer else { break }
            next.title = FirstPictureWords.cloudTitle
            next.body = FirstPictureWords.cloudBody
            next.facts = [
                Fact(symbol: cloud.isGift ? "gift" : "bolt", words: cloud.gift),
                Fact(symbol: CloudWords.symbol, words: CloudWords.paintedBy),
                Fact(symbol: "desktopcomputer", words: obstacle),
            ]
            next.button = Button(title: FirstPictureWords.cloudNow, act: .cloud)
            next.aside = Button(title: FirstPictureWords.useComputer, act: .computer)
            return next
        case .working:
            guard hasAsked else { return self }
            next.second = Button(title: FirstPictureWords.cloudMeanwhile, act: .cloud)
            next.secondNote = cloud.line
            return next
        case .offer, .trouble: break
        }
        next.second = Button(title: FirstPictureWords.cloudInstead, act: .cloud)
        next.secondNote = cloud.line
        return next
    }
}

/// The cloud as somebody sees it who has never made a picture: whether they have any to start with, and
/// nothing at all where it could not paint for them now.
public struct CloudTeaser: Sendable, Equatable {
    /// How many are left of the ones to start with. Nil where that is not known, because a number of free
    /// pictures is never promised before the server has said it.
    public let free: Int?
    /// Everything there is to paint with, where it is known.
    public let left: Int?
    /// Whether the one they start with is the free one in Max, and they have no other.
    public let isMaxFree: Bool

    public init(free: Int? = nil, left: Int? = nil, isMaxFree: Bool = false) {
        self.free = free
        self.left = left
        self.isMaxFree = isMaxFree
    }

    /// Whether anything at all is free, which is what the mark beside it says.
    var isGift: Bool { free != nil || isMaxFree }

    /// Nil where the cloud is not offered, or is closed for this person.
    public init?(_ catalog: CloudCatalog, _ standing: CloudStanding?, now: Date = Date()) {
        guard catalog.isOffered, standing?.open != false, standing?.closed?.isInForce(at: now) != true else {
            return nil
        }
        self.init(
            free: standing?.freeLeft, left: standing?.left, isMaxFree: standing?.hasOnlyFreeMax == true)
    }

    var gift: String {
        if let free { return CloudWords.freeNothingToInstall(free) }
        if isMaxFree { return CloudWords.freeInMax }
        return Localized.text("Nothing to install")
    }

    /// Under the button.
    public var line: String {
        if let free { return Localized.text("%@ free, painted by Google or OpenAI", "\(free)") }
        if isMaxFree { return Localized.text("1 free in the best quality, by Google or OpenAI") }
        if let left, left > 0 { return Localized.text("%@ left, painted by Google or OpenAI", "\(left)") }
        return CloudWords.paintedBy
    }
}
