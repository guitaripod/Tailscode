import Foundation

/// How the model inside a device stands, which is what somebody who has never heard of one needs to be told:
/// it writes, or one switch, one update or a little patience away.
public enum BuiltInModel: Sendable, Equatable {
    case ready
    /// Apple Intelligence is switched off.
    case off
    /// The system is still fetching it.
    case gettingReady
    /// It does not speak the app's language.
    case language
    /// The device could run it on a newer system.
    case needsUpdate
    /// The device has none and never will.
    case none

    /// What a device can have by its model number ("iPhone17,2"), for one whose system is too old to be asked:
    /// an iPhone 15 Pro or any from 16 on, an iPad with an M chip or an A17 Pro, every Mac with an M chip.
    public static func canRun(_ identifier: String) -> Bool {
        let digits = identifier.drop { !$0.isNumber }.split(separator: ",").compactMap { Int($0) }
        guard digits.count == 2 else { return false }
        let (family, number) = (digits[0], digits[1])
        if identifier.hasPrefix("iPhone") { return family >= 17 || (family == 16 && number <= 2) }
        guard identifier.hasPrefix("iPad") else { return false }
        switch family {
        case ..<13: return false
        case 13: return (4...11).contains(number) || (16...17).contains(number)
        case 14: return (3...6).contains(number) || (8...11).contains(number)
        case 15: return number <= 6
        default: return true
        }
    }
}

/// The kind of device a page is read on.
public enum ModelDevice: String, Sendable, Equatable {
    case iPhone, iPad, mac, linux

    /// How a sentence names it.
    public var this: String {
        switch self {
        case .iPhone: NeuralGistDeviceWords.thisIPhone
        case .iPad: NeuralGistDeviceWords.thisIPad
        case .mac: NeuralGistDeviceWords.thisMac
        case .linux: Localized.text("this computer")
        }
    }

    /// The same as a heading.
    public var heading: String {
        switch self {
        case .iPhone: Localized.text("This iPhone")
        case .iPad: Localized.text("This iPad")
        case .mac: Localized.text("This Mac")
        case .linux: YourModelWords.thisDevice
        }
    }
}

/// The Your model page as it stands, for somebody who does not know what a model is: who writes for them now,
/// what it costs and where it runs, and the one thing to press where something is missing. Every client draws
/// the same value, so the three say the same.
public struct YourModelPage: Sendable, Equatable {
    /// What a page is made from.
    public struct Situation: Sendable, Equatable {
        public var device: ModelDevice
        public var builtIn: BuiltInModel
        public var filed: ImageGenHelper?
        /// The filed model as the last look found it.
        public var found: YourModelCandidate?
        /// Whether a look has come back since the page opened.
        public var hasLooked: Bool
        /// Tailscode's own model, on a computer that can have it.
        public var own: OwnModelState?
        /// What setting it up fetches, in bytes.
        public var ownSize: Int64

        public init(
            device: ModelDevice, builtIn: BuiltInModel, filed: ImageGenHelper?, found: YourModelCandidate? = nil,
            hasLooked: Bool = false, own: OwnModelState? = nil, ownSize: Int64 = 0
        ) {
            self.device = device
            self.builtIn = builtIn
            self.filed = filed
            self.found = found
            self.hasLooked = hasLooked
            self.own = own
            self.ownSize = ownSize
        }

        /// Whether the model inside the device writes first.
        var deviceWrites: Bool { builtIn == .ready && DeviceLead.leads(over: filed) }
    }

    public enum Tone: Sendable, Equatable {
        /// Somebody writes.
        case ready
        /// Something is under way and needs nobody.
        case working
        /// One thing to do.
        case waiting
    }

    /// What the page's one button does.
    public enum Action: Sendable, Equatable {
        case openSettings
        case setUpOwn
        case pause
        case resume
        case openSetup
        case load
        case look
    }

    /// The page's one button.
    public struct Press: Sendable, Equatable {
        public let kind: Action
        public let title: String

        init(_ kind: Action, _ title: String) {
            self.kind = kind
            self.title = title
        }
    }

    /// A short true thing beside a drawing of it.
    public struct Fact: Sendable, Equatable, Identifiable {
        public enum Kind: String, Sendable, Equatable {
            case free, stays, offline, rests, size, removable
        }

        public let kind: Kind
        public let text: String
        public var id: String { kind.rawValue }
    }

    /// One row of what runs where.
    public struct Place: Sendable, Equatable, Identifiable {
        public enum Kind: String, Sendable, Equatable, CaseIterable {
            case iPhone, iPad, mac, linux, older
        }

        public let kind: Kind
        public let title: String
        public let detail: String
        public let isThis: Bool
        public var id: String { kind.rawValue }
    }

    public let tone: Tone
    public let title: String
    public let body: String
    public let facts: [Fact]
    public let action: Press?
    /// How far a setup has come, while one runs.
    public let progress: Double?
    public let places: [Place]

    public static func make(_ now: Situation) -> YourModelPage {
        let hero = hero(now)
        return YourModelPage(
            tone: hero.tone, title: hero.title, body: hero.body, facts: hero.facts, action: hero.action,
            progress: hero.progress, places: places(now))
    }

    private struct Hero {
        var tone: Tone
        var title: String
        var body: String
        var facts: [Fact] = []
        var action: Press?
        var progress: Double?
    }

    private static func hero(_ now: Situation) -> Hero {
        typealias W = YourModelPageWords
        if now.deviceWrites {
            return Hero(
                tone: .ready, title: W.writes(NeuralGistDeviceWords.appleIntelligence), body: W.builtIn(now.device.this),
                facts: [W.free, W.stays(now.device.this), W.offline, W.rests(now.device)])
        }
        if let own = now.own, now.filed.map(OwnModel.isHere) ?? true, let hero = self.own(own, now) { return hero }
        if let filed = now.filed { return self.filed(filed, now) }
        switch now.builtIn {
        case .off:
            return Hero(
                tone: .waiting, title: W.offTitle, body: W.offBody(now.device.this),
                facts: [W.free, W.stays(now.device.this)], action: Press(.openSettings, W.openSettings))
        case .gettingReady:
            return Hero(tone: .working, title: W.gettingReadyTitle, body: W.gettingReadyBody(now.device.this))
        case .needsUpdate:
            return Hero(tone: .waiting, title: W.updateTitle(now.device.this), body: W.updateBody(now.device))
        case .ready, .language, .none: break
        }
        guard now.hasLooked else { return Hero(tone: .working, title: W.lookingTitle, body: W.lookingBody) }
        return Hero(
            tone: .waiting, title: W.noneTitle,
            body: (now.builtIn == .language ? W.languageBody + " " : "") + W.borrowBody(now.device.this),
            action: Press(.openSetup, W.openSetup))
    }

    private static func filed(_ filed: ImageGenHelper, _ now: Situation) -> Hero {
        typealias W = YourModelPageWords
        let name = filed.label ?? filed.model
        let isHere = PlainModel.isHere(filed.address)
        let machine = YourModelWords.machine(of: filed)
        let facts =
            YourModelStore.isPrivate(filed)
            ? [W.free, isHere ? W.stays(now.device.this) : W.staysOn(machine)] : []
        if now.hasLooked, now.found == nil {
            return Hero(
                tone: .waiting, title: W.silentTitle(name), body: W.silentBody(isHere ? now.device.this : machine),
                action: Press(.look, YourModelWords.lookAgain))
        }
        if let found = now.found, !YourModelPick.asksOnItsOwn(found) {
            return Hero(
                tone: .waiting, title: W.asleepTitle(name), body: YourModelWords.caution(found) ?? W.silentBody(machine),
                facts: facts, action: Press(.load, W.load))
        }
        let place = isHere ? W.runsOn(now.device.this) : W.runsElsewhere(machine)
        return Hero(
            tone: .ready, title: W.writes(name),
            body: YourModelStore.isPrivate(filed) ? place : YourModelWords.privacy(filed), facts: facts)
    }

    /// Setting Tailscode's own model up, from the offer to the day it writes. Nil where the page is about
    /// another model.
    private static func own(_ state: OwnModelState, _ now: Situation) -> Hero? {
        typealias W = YourModelPageWords
        let size = W.size(now.ownSize)
        switch state {
        case .unknown:
            return now.filed == nil ? Hero(tone: .working, title: W.lookingTitle, body: W.lookingBody) : nil
        case .absent:
            guard now.filed == nil else { return nil }
            return Hero(
                tone: .waiting, title: W.ownOfferTitle, body: W.ownOfferBody,
                facts: [W.sizeFact(size), W.free, W.stays(now.device.this), W.removable], action: Press(.setUpOwn, W.setUpOwn))
        case .fetching(let download):
            return Hero(
                tone: .working, title: W.fetchingTitle, body: W.fetchingBody(download), action: Press(.pause, W.pause),
                progress: download.fraction)
        case .paused(let download):
            return Hero(
                tone: .waiting, title: W.pausedTitle, body: W.pausedBody(download), action: Press(.resume, W.resume),
                progress: download.fraction)
        case .preparing:
            return Hero(tone: .working, title: W.preparingTitle, body: W.preparingBody)
        case .failed(let why):
            return Hero(
                tone: .waiting, title: W.failedTitle(why), body: W.failedBody(why), action: Press(.setUpOwn, W.tryAgain))
        case .unfit(let why):
            guard now.filed == nil else { return nil }
            return Hero(
                tone: .waiting, title: W.unfitTitle, body: W.unfitBody(why), action: Press(.openSetup, W.openSetup))
        case .ready(let ready):
            guard let filed = now.filed, OwnModel.isOwn(filed) else {
                return now.filed == nil
                    ? Hero(tone: .waiting, title: W.ownReadyTitle, body: W.ownBody(ready), action: Press(.setUpOwn, W.useOwn)) : nil
            }
            return Hero(
                tone: .ready, title: W.writes(OwnModel.name), body: W.ownBody(ready),
                facts: [W.free, W.stays(now.device.this), W.offline, W.rests(.linux)])
        }
    }

    private static func places(_ now: Situation) -> [Place] {
        typealias W = YourModelPageWords
        let here: Place.Kind =
            switch (now.device, now.builtIn) {
            case (.linux, _): .linux
            case (_, .none): .older
            case (.iPhone, _): .iPhone
            case (.iPad, _): .iPad
            case (.mac, _): .mac
            }
        return Place.Kind.allCases.map { Place(kind: $0, title: W.place($0), detail: W.placeDetail($0), isThis: $0 == here) }
    }
}

/// Every word the page says. They are for somebody who has never run a model: no servers, tokens or
/// parameters before the fold that is for whoever asks.
public enum YourModelPageWords {
    public static func writes(_ name: String) -> String { Localized.text("%@ writes for you", name) }

    static func builtIn(_ device: String) -> String {
        Localized.text("It is built into %@, so there is nothing to download, set up or pay for.", device)
    }

    static func runsOn(_ device: String) -> String { Localized.text("It runs on %@.", device) }

    static func runsElsewhere(_ machine: String) -> String {
        Localized.text("It runs on %@, one of your own computers.", machine)
    }

    static func ownBody(_ ready: OwnModelReady) -> String {
        if let graphics = ready.graphics {
            return Localized.text("It runs on this computer's graphics card, the %@, and gives the memory back when nobody asks.", graphics)
        }
        return Localized.text("It runs on this computer's processor. Nothing waits for it: a short version appears when it is ready.")
    }

    static var free: YourModelPage.Fact { .init(kind: .free, text: Localized.text("Costs nothing")) }

    static func stays(_ device: String) -> YourModelPage.Fact {
        .init(kind: .stays, text: Localized.text("Nothing it reads leaves %@", device))
    }

    static func staysOn(_ machine: String) -> YourModelPage.Fact {
        .init(kind: .stays, text: Localized.text("What it reads goes to %@ and nowhere else", machine))
    }

    static var offline: YourModelPage.Fact { .init(kind: .offline, text: Localized.text("Works without internet")) }

    static func rests(_ device: ModelDevice) -> YourModelPage.Fact {
        let text =
            device == .linux
            ? Localized.text("Waits while you play or save power")
            : Localized.text("Rests when %@ gets warm", device.this)
        return .init(kind: .rests, text: text)
    }

    static func sizeFact(_ size: String) -> YourModelPage.Fact {
        .init(kind: .size, text: Localized.text("%@ to download, once", size))
    }

    static var removable: YourModelPage.Fact { .init(kind: .removable, text: Localized.text("One press removes it")) }

    static func size(_ bytes: Int64) -> String {
        let format = ByteCountFormatter()
        format.countStyle = .file
        format.allowedUnits = bytes >= 1_000_000_000 ? .useGB : .useMB
        return format.string(fromByteCount: bytes)
    }

    static var offTitle: String { Localized.text("Apple Intelligence is switched off") }

    static func offBody(_ device: String) -> String {
        Localized.text("A model is built into %@. In Settings, open Apple Intelligence & Siri and switch it on.", device)
    }

    static var openSettings: String { Localized.text("Open Settings") }
    static var gettingReadyTitle: String { Localized.text("Apple Intelligence is getting ready") }

    static func gettingReadyBody(_ device: String) -> String {
        Localized.text("The system is still fetching it to %@. It starts writing by itself when that is done.", device)
    }

    static func updateTitle(_ device: String) -> String { Localized.text("Update %@ and it can write for you", device) }

    static func updateBody(_ device: ModelDevice) -> String {
        let system =
            switch device {
            case .iPhone: "iOS 26"
            case .iPad: "iPadOS 26"
            case .mac, .linux: "macOS 26"
            }
        return Localized.text("Apple Intelligence is inside. Tailscode can use it from %@ on.", system)
    }

    static var languageBody: String { Localized.text("Apple Intelligence does not speak your language yet.") }
    static var lookingTitle: String { Localized.text("Looking for a model") }
    static var lookingBody: String { Localized.text("On this device and on the computers your agents run on.") }
    static var noneTitle: String { Localized.text("Nothing writes for you yet") }

    static func borrowBody(_ device: String) -> String {
        Localized.text(
            "There is no model inside %@, so it borrows one. Open Tailscode on a Linux computer of yours and press Set it up under Your model. This page then finds it by itself.",
            device)
    }

    public static var openSetup: String { Localized.text("Other ways to get one") }
    public static var openSetupBody: String { Localized.text("With Ollama, or by the address of one you run.") }
    static func silentTitle(_ name: String) -> String { Localized.text("%@ does not answer", name) }

    static func silentBody(_ machine: String) -> String {
        Localized.text("%@ may be off or asleep. Turns show their outline until it is back.", machine.prefix(1).uppercased() + machine.dropFirst())
    }

    static func asleepTitle(_ name: String) -> String { Localized.text("%@ is not loaded", name) }
    static var load: String { Localized.text("Load it") }

    public static var ownOfferTitle: String { Localized.text("A small AI for this computer") }

    public static var ownOfferBody: String {
        Localized.text(
            "It reads what your agents did and tells you in a few words. Press once and go on working while it arrives.")
    }

    public static var setUpOwn: String { Localized.text("Set it up") }
    static var useOwn: String { Localized.text("Use it") }
    static var ownReadyTitle: String { Localized.text("Tailscode's model is set up here") }
    static var fetchingTitle: String { Localized.text("Setting up your AI") }

    static func fetchingBody(_ download: OwnModelDownload) -> String {
        let sofar = YourModelSetupWords.fetchProgress(done: Double(download.done), total: Double(download.total))
        guard let seconds = download.secondsLeft else { return sofar }
        let minutes = Int((seconds / 60).rounded(.up))
        let left = minutes <= 1 ? Localized.text("about a minute left") : Localized.text("about %lld minutes left", minutes)
        return sofar + ", " + left
    }

    public static var pause: String { Localized.text("Pause") }
    public static var resume: String { Localized.text("Go on") }
    static var pausedTitle: String { Localized.text("Paused") }

    static func pausedBody(_ download: OwnModelDownload) -> String {
        Localized.text(
            "%@ is here and stays. It goes on from there.",
            YourModelSetupWords.fetchProgress(done: Double(download.done), total: Double(download.total)))
    }

    static var preparingTitle: String { Localized.text("Almost there") }
    static var preparingBody: String { Localized.text("Checking what arrived and starting it. The first start takes up to a minute.") }
    static var tryAgain: String { YourModelSetupWords.tryAgain }

    static func failedTitle(_ why: OwnModelFailure) -> String {
        why == .offline ? Localized.text("The internet went away") : Localized.text("It could not be set up")
    }

    static func failedBody(_ why: OwnModelFailure) -> String {
        switch why {
        case .offline: Localized.text("What has arrived is kept. Try again when you are back online.")
        case .disk: Localized.text("The disk would not take it. Make some room and try again.")
        case .damaged: Localized.text("The download was not what was published, so it was thrown away. Try again.")
        case .engine: Localized.text("The program that runs the model does not start on this computer.")
        case .silent: Localized.text("It started and never answered. Try again, or restart the computer first.")
        }
    }

    static var unfitTitle: String { Localized.text("This computer cannot run a model") }

    static func unfitBody(_ why: OwnModelHost.Unfit) -> String {
        switch why {
        case .processor: Localized.text("It is made for Intel, AMD and 64-bit ARM processors. Another of your computers can lend you one.")
        case .memory: Localized.text("It needs 4 GB of memory. Another of your computers can lend you one.")
        case .disk(let needs): Localized.text("Free up %@ on the disk and open this page again.", size(needs))
        case .system: Localized.text("It needs a Linux from 2022 or later. Another of your computers can lend you one.")
        }
    }

    public static var placesTitle: String { Localized.text("What writes on your devices") }
    public static var thisOne: String { Localized.text("You are here") }

    static func place(_ kind: YourModelPage.Place.Kind) -> String {
        switch kind {
        case .iPhone: Localized.text("iPhone 15 Pro, iPhone 16 and later")
        case .iPad: Localized.text("iPad with an M chip, iPad mini with A17 Pro or later")
        case .mac: Localized.text("Mac with an M chip")
        case .linux: Localized.text("Linux computer")
        case .older: Localized.text("Older iPhone, iPad and Mac")
        }
    }

    static func placeDetail(_ kind: YourModelPage.Place.Kind) -> String {
        switch kind {
        case .iPhone, .iPad, .mac: Localized.text("Apple Intelligence, built in")
        case .linux: Localized.text("Tailscode's model, set up with one press")
        case .older: Localized.text("Borrows one from your computer")
        }
    }

    public static var showTitle: String { Localized.text("See what it does") }
    public static var showBefore: String { Localized.text("What an agent did") }

    public static func showTook(_ seconds: TimeInterval, steps: Int) -> String {
        Localized.text("%1$lld steps read in %2$@", steps, YourModelWords.seconds(seconds))
    }

    public static var showReading: String { Localized.text("Reading it now…") }
    public static var showExample: String { Localized.text("An example") }
    public static var showFailed: String { Localized.text("It did not answer just now. This is an example.") }
    public static var tellAgain: String { Localized.text("Tell it again") }

    public static var usesTitle: String { YourModelWords.usesTitle }
    public static var useInShort: String { NeuralGistWords.settingTitle }

    public static var useInShortBody: String {
        Localized.text("What an agent did and how it went, in a title and a sentence.")
    }

    public static var useClean: String { Localized.text("Tidy long replies") }

    public static var useCleanBody: String {
        Localized.text("The answer first, in fewer words. What the agent wrote is one press away.")
    }

    public static var useShipped: String { Localized.text("Find what was shipped") }

    public static var useShippedBody: String {
        Localized.text("Search for what changed in your own words, and the right one comes first.")
    }

    public static var useStudio: String { YourModelWords.studioTitle }

    public static var useStudioBody: String {
        Localized.text("A few words in the Studio become a full description to paint from.")
    }

    static var builtInRow: String { Localized.text("Built in. Gets better with every system update.") }
    static var standsIn: String { Localized.text("stands in while it rests") }

    public static var chooseTitle: String { Localized.text("Choose who writes") }

    public static var chooseBody: String {
        Localized.text("You need none of this. It is for anyone who runs a model of their own and likes it better.")
    }

    public static var curiousTitle: String { Localized.text("For the curious") }
    public static var curiousBody: String { Localized.text("Which model it is, where it runs and how fast.") }
    public static var speedTitle: String { Localized.text("How fast it writes") }
    public static var speedBody: String { Localized.text("Asks it for two sentences and times them.") }
    public static var speedAction: String { Localized.text("Time it") }
    public static var lookTitle: String { Localized.text("Models on your computers") }

    public static func models(_ count: Int) -> String {
        count == 1 ? Localized.text("1 model") : Localized.text("%lld models", count)
    }

    public static var lend: String { Localized.text("Let your other devices use it") }

    public static var lendBody: String {
        Localized.text("An older iPhone or iPad on your Tailscale network finds it by itself.")
    }

    public static var remove: String { Localized.text("Remove it from this computer") }

    public static var removeAction: String { Localized.text("Remove") }

    public static func removeBody(_ bytes: Int64) -> String {
        Localized.text("Frees %@. You can set it up again any time.", size(bytes))
    }
}
