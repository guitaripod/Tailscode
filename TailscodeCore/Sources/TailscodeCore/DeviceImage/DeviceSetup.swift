import Foundation

/// Getting the model onto the device and ready to paint, from the press to the first picture.
///
/// It is a value, as the computer's own setup is, and is drawn on the same page (``FirstPicture``). Who fetches
/// the model and who prepares it is the client's.
public struct DeviceSetup: Sendable, Equatable {
    public enum Trouble: Sendable, Equatable {
        case unreachable
        /// It was stopped from outside the app, on the system's own card, by the person or by the system.
        case halted
        /// There is less storage free than it takes, both in bytes.
        case room(free: Int, needed: Int)
        /// It came, and is not what it should be.
        case broken

        /// Whether nothing is wrong with what came so far.
        var goesOn: Bool { self == .unreachable || self == .halted }
    }

    public enum Stage: Sendable, Equatable {
        case absent
        case fetching
        /// It is here, and the system makes it ready for the chip, once.
        case preparing
        case stopped(Trouble)
        case ready
    }

    public private(set) var stage: Stage
    /// The bytes that come, as far as they are known.
    public private(set) var size: Int
    private var received = 0
    private var prepared = 0.0
    private var meter = DownloadMeter()
    private var left: TimeInterval?

    /// How much of the whole the download is. What follows takes seconds.
    private static let fetchShare = 0.94

    public init(isReady: Bool, size: Int = DeviceModelPack.size) {
        stage = isReady ? .ready : .absent
        self.size = size
    }

    public var isUnderWay: Bool { stage == .fetching || stage == .preparing }

    public mutating func begin(now: Date = Date()) {
        guard !isUnderWay, stage != .ready else { return }
        stage = .fetching
        received = 0
        prepared = 0
        left = nil
        meter = DownloadMeter(now: now)
    }

    /// - Parameter total: how many bytes come in all, once whoever brings them has said.
    public mutating func heard(_ fraction: Double, of total: Int? = nil, now: Date = Date()) {
        guard stage == .fetching else { return }
        if let total, total > 0 { size = total }
        received = max(received, Int(min(max(fraction, 0), 1) * Double(size)))
        meter.note(received, now: now)
        left = meter.left(of: size, now: now)
    }

    public mutating func arrived() {
        guard stage == .fetching else { return }
        received = size
        stage = .preparing
    }

    public mutating func prepared(_ fraction: Double) {
        guard stage == .preparing else { return }
        prepared = max(prepared, min(max(fraction, 0), 1))
    }

    public mutating func stop(_ trouble: Trouble) {
        guard isUnderWay else { return }
        stage = .stopped(trouble)
    }

    public mutating func finish() { stage = .ready }

    /// It was called off or taken away again.
    public mutating func clear() { self = DeviceSetup(isReady: false, size: size) }

    /// From 0 to 1, the preparing with it.
    public var fraction: Double {
        switch stage {
        case .absent: return 0
        case .ready: return 1
        case .fetching, .preparing, .stopped:
            return Self.fetchShare * Double(received) / Double(max(size, 1)) + (1 - Self.fetchShare) * prepared
        }
    }

    public var standing: DeviceStanding {
        switch stage {
        case .absent: return .absent
        case .fetching, .preparing: return .arriving(fraction)
        case .stopped: return .stopped
        case .ready: return .ready
        }
    }

    /// How far it is, in words: `1.6 GB of 3.59 GB, about 4 minutes left`.
    public func measure(locale: Locale = .current) -> String? {
        switch stage {
        case .fetching where received == 0: return Localized.text("Starting")
        case .fetching:
            let amount = DownloadWords.amount(received: received, total: size)
            guard let left else { return amount }
            return Localized.text("%1$@, %2$@ left", amount, SetupFormat.duration(seconds: left, locale: locale))
        case .preparing: return Localized.text("Getting it ready for this chip, which happens once")
        case .absent, .stopped, .ready: return nil
        }
    }

    /// The page it is drawn on.
    ///
    /// - Parameters:
    ///   - price: what a picture costs this copy.
    ///   - hasAsked: whether something to paint waits in the box.
    public func face(
        price: FirstPicture.Reader.Price = .free, hasAsked: Bool = false, locale: Locale = .current
    ) -> FirstPicture {
        var face: FirstPicture
        switch stage {
        case .absent: face = offer(price, locale)
        case .fetching, .preparing:
            face = FirstPicture(
                phase: .working, title: Localized.text("Setting up %@", DeviceImageGen.name),
                body: stage == .preparing
                    ? DeviceSetupWords.almost : Localized.text("You can leave the app. It goes on without you."))
            face.measure = measure(locale: locale)
            face.note = stage == .preparing ? DeviceSetupWords.limits : FirstPictureWords.lesson(at: min(fraction, 0.9))
            face.fraction = fraction
            face.canStop = stage == .fetching
        case .stopped(let trouble):
            face = FirstPicture(
                phase: .trouble, title: DeviceSetupWords.title(of: trouble), body: DeviceSetupWords.advice(for: trouble),
                button: .init(
                    title: trouble.goesOn ? FirstPictureWords.goOn : Localized.text("Try Again"), act: .setUp))
            face.fraction = trouble.goesOn && received > 0 ? fraction : nil
        case .ready:
            face = FirstPicture(
                phase: .ready, title: DeviceSetupWords.ready, body: DeviceSetupWords.readyBody,
                facts: [
                    .init(symbol: "lock", words: DeviceSetupWords.stays),
                    .init(symbol: "internaldrive", words: DeviceSetupWords.takes),
                ],
                button: .init(title: hasAsked ? DeviceSetupWords.paintIt : DeviceSetupWords.start, act: .device))
            face.aside = .init(title: DeviceSetupWords.remove, act: .removeDevice)
        }
        face.isDevice = true
        return face
    }

    private func offer(_ price: FirstPicture.Reader.Price, _ locale: Locale) -> FirstPicture {
        FirstPicture(
            phase: .offer, title: DeviceSetupWords.title, body: DeviceSetupWords.body,
            facts: [
                .init(symbol: "lock", words: DeviceSetupWords.stays),
                .init(symbol: "arrow.down.circle", words: DeviceSetupWords.download(size, locale: locale)),
                .init(symbol: "tag", words: FirstPictureWords.price(price)),
            ],
            button: .init(title: Localized.text("Set Up"), act: .setUp), note: DeviceSetupWords.limits)
    }
}

/// Everything the device's own setup says.
public enum DeviceSetupWords {
    static var title: String { Localized.text("Paint on %@", DeviceImageGen.name) }
    static var body: String { Localized.text("Describe a picture and %@ paints it by itself, in seconds.", DeviceImageGen.name) }
    static var stays: String { Localized.text("Nothing leaves %@, and it works offline", DeviceImageGen.name) }
    static var almost: String { Localized.text("Almost there. Keep the app open for a moment.") }
    /// What it does not do, and how to be rid of it.
    static var limits: String {
        Localized.text(
            "%1$@, in beta. Squares of %2$@ pixels, painted while the app is open. You can remove it again at any time.",
            DeviceImageGen.modelName, "\(DeviceImageGen.side)")
    }
    static var ready: String { Localized.text("%@ is ready to paint", DeviceImageGen.title) }
    static var readyBody: String { Localized.text("Describe a picture, and it is painted right here.") }
    static var takes: String { Localized.text("The model takes %@ here", DownloadWords.size(DeviceModelPack.room)) }
    static var start: String { Localized.text("Start Painting") }
    static var paintIt: String { Localized.text("Paint It") }
    static var remove: String { Localized.text("Remove the Model") }

    public static var removeQuestion: String { Localized.text("Remove the model?") }
    public static var removeNote: String {
        Localized.text(
            "It frees %@. Your pictures stay, and you can set it up again.", DownloadWords.size(DeviceModelPack.room))
    }
    public static var removeNow: String { Localized.text("Remove") }
    /// Said where somebody is when it is done and its own page is not open.
    public static var done: String { Localized.text("%@ can paint now", DeviceImageGen.title) }
    /// What the system's own line about it is called.
    public static var task: String { Localized.text("Setting up pictures") }

    /// The row that opens it, and what is under that, in the list of those who paint.
    public static var row: String { Localized.text("Set Up %@", DeviceImageGen.name) }
    static var rowDetail: String { Localized.text("%@ download", DownloadWords.size(DeviceModelPack.size)) }
    /// The button that opens it while the model is on its way.
    static var show: String { Localized.text("Show the Setup") }
    static func arriving(_ fraction: Double) -> String { Localized.text("Setting up · %@", DownloadWords.percent(fraction)) }

    /// What the Studio's guide says of this device, where its client has a painter for any.
    static var guideLimits: [String] {
        switch DeviceImageGen.standing {
        case nil: return []
        case .unable(let lack):
            return [Localized.text("%1$@ cannot paint by itself. %2$@.", DeviceImageGen.title, lack.sentence)]
        case .ready, .absent, .arriving, .stopped:
            return [
                Localized.text(
                    "%1$@ can paint by itself, in squares of %2$@ pixels and only while the app is open.",
                    DeviceImageGen.title, "\(DeviceImageGen.side)")
            ]
        }
    }

    static func download(_ bytes: Int, locale: Locale) -> String {
        Localized.text(
            "%1$@ download, %2$@ at 100 Mbit/s", DownloadWords.size(bytes),
            SetupFormat.duration(seconds: Double(bytes) * 8 / 100_000_000, locale: locale))
    }

    static func title(of trouble: DeviceSetup.Trouble) -> String {
        switch trouble {
        case .unreachable, .halted: return Localized.text("The download stopped")
        case .room: return Localized.text("%@ is short of room", DeviceImageGen.title)
        case .broken: return Localized.text("The download was damaged")
        }
    }

    static func advice(for trouble: DeviceSetup.Trouble) -> String {
        switch trouble {
        case .unreachable: return Localized.text("Check the network, then go on.")
        case .halted: return Localized.text("It was stopped while you were away. Go on whenever you like.")
        case .room(let free, let needed):
            return Localized.text(
                "The model needs %1$@. Free another %2$@ and try again.", DownloadWords.size(needed),
                DownloadWords.size(max(needed - free, 0)))
        case .broken: return Localized.text("Nothing was kept of it. Try again and it comes anew.")
        }
    }
}
