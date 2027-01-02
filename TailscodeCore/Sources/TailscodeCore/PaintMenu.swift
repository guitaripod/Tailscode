import Foundation

/// What there is to paint with right now: the computer, the device and the cloud, each where there is one.
///
/// Every list, chip and pill that says who paints is made from this, so the phone, the Mac and the composer
/// cannot offer different things or call one of them by two names.
public struct PaintHand: Sendable {
    public struct Machine: Sendable, Equatable {
        public let name: String
        /// The last look at it. Nil where nobody has looked.
        public let sighting: ImageGenSighting?
        /// How it stands, in the words its pill has for it.
        public let fact: String?

        public init(name: String, sighting: ImageGenSighting?, fact: String? = nil) {
            self.name = name
            self.sighting = sighting
            self.fact = fact
        }

        /// Whether it is known not to answer. One nobody has looked at is tried, not refused.
        public var isAway: Bool { sighting?.reachable == false }
    }

    public struct Cloud: Sendable {
        /// What the person has left, once the server has said.
        public let standing: CloudStanding?

        public init(standing: CloudStanding?) { self.standing = standing }
    }

    public let slot: ImageGenSlot
    public let machine: Machine?
    /// Where the device stands. Nil where the client has no painter for it.
    public let device: DeviceStanding?
    public let cloud: Cloud?
    /// How long each has been taking.
    public let clock: ImageGenClock

    public init(
        slot: ImageGenSlot, machine: Machine?, device: DeviceStanding?, cloud: Cloud?,
        clock: ImageGenClock = ImageGenClock()
    ) {
        self.slot = slot
        self.machine = machine
        self.device = device
        self.cloud = cloud
        self.clock = clock
    }

    /// Whether the device has everything it paints with.
    public var hasDevice: Bool { device == .ready }

    /// Who would really paint a picture asked for now, in the order they are offered.
    public var ready: [PaintSource] {
        PaintSource.allCases.filter {
            switch $0 {
            case .machine: return machine.map { !$0.isAway } ?? false
            case .device: return hasDevice
            case .cloud: return cloud != nil
            }
        }
    }

    /// Who can stand in at home for a picture the cloud does not make: the computer, and the device where that
    /// is away or there is none. It never leaves the network.
    public func home(for ask: ImageGenAsk?) -> PaintSource? {
        guard ask?.isFinishing != true else { return nil }
        if ready.contains(.machine) { return .machine }
        if hasDevice, ask?.fitsDevice != false { return .device }
        return machine == nil ? nil : .machine
    }

    /// What one of them is called in a sentence.
    public func name(of source: PaintSource) -> String {
        switch source {
        case .machine: return machine?.name ?? ""
        case .device: return DeviceImageGen.name
        case .cloud: return CloudWords.name
        }
    }
}

/// The one list of who can paint, wherever somebody presses what names the painter. Every heading says what is
/// true of everything under it: that it is counted by nobody, that it needs no network, or that it leaves it.
public struct PaintMenu: Sendable, Equatable {
    public enum Act: Sendable, Hashable {
        case engine(ImageGenEngine)
        case device
        case cloud
        /// The device's own page: getting the model, how far that is, and being rid of it.
        case deviceSetup
        /// The computer's own page: how it stands, what it lacks, and another one in its place.
        case computer
        /// What it takes to have a computer paint, where there is none.
        case findComputer
        /// What is left in the cloud and what more costs.
        case balance
    }

    public struct Row: Sendable, Equatable, Identifiable {
        public let act: Act
        public let title: String
        public let detail: String?
        public let symbol: String?
        /// Whether it paints the next picture.
        public let isOn: Bool
        /// Whether it could not, as things stand, because something it needs is missing.
        public let isLacking: Bool
        /// Whether it never could here. It is listed so that people know of it, and cannot be pressed.
        public let isDimmed: Bool

        public var id: Act { act }

        init(
            _ act: Act, title: String, detail: String? = nil, symbol: String? = nil, isOn: Bool = false,
            isLacking: Bool = false, isDimmed: Bool = false
        ) {
            self.act = act
            self.title = title
            self.detail = detail
            self.symbol = symbol
            self.isOn = isOn
            self.isLacking = isLacking
            self.isDimmed = isDimmed
        }
    }

    public struct Section: Sendable, Equatable {
        public let title: String?
        public let rows: [Row]
        /// Whether its rows open a page rather than choose who paints, which a client draws smaller.
        public var isPages: Bool { title == nil }
    }

    public let sections: [Section]

    public init(_ hand: PaintHand) {
        sections = [Self.machine(hand), Self.device(hand), Self.cloud(hand), Self.pages(hand)].compactMap { $0 }
    }

    private static func machine(_ hand: PaintHand) -> Section? {
        guard let machine = hand.machine else { return nil }
        let heading =
            machine.isAway
            ? ImageGenJobWords.notAnswering(machine: machine.name)
            : hand.cloud == nil ? PaintWords.on(machine.name) : CloudWords.onMachine(machine.name)
        return Section(
            title: heading,
            rows: ImageGenEngine.allCases.map { engine in
                let missing = machine.isAway ? 0 : machine.sighting?.missing(for: engine).count ?? 0
                return Row(
                    .engine(engine), title: engine.short,
                    detail: missing > 0
                        ? ImageGenWords.engineUnavailable(engine, missing: missing) : PaintWords.detail(engine, hand),
                    symbol: missing > 0 ? "exclamationmark.triangle" : PaintSource.machine.symbol,
                    isOn: hand.slot.source == .machine && hand.slot.engine == engine, isLacking: missing > 0)
            })
    }

    private static func device(_ hand: PaintHand) -> Section? {
        guard let standing = hand.device else { return nil }
        return Section(
            title: Localized.text("%@ · %@", PaintWords.offline, BetaFeature.deviceImages.stage.label),
            rows: [deviceRow(standing, hand)])
    }

    /// The device where it paints, its setup where it could, and a dimmed line with the reason where it never will.
    private static func deviceRow(_ standing: DeviceStanding, _ hand: PaintHand) -> Row {
        switch standing {
        case .ready:
            return Row(
                .device, title: DeviceImageGen.title, detail: PaintWords.deviceDetail(hand),
                symbol: PaintSource.device.symbol, isOn: hand.slot.paintsOnDevice)
        case .absent:
            return Row(
                .deviceSetup, title: DeviceSetupWords.row, detail: DeviceSetupWords.rowDetail, symbol: "arrow.down.circle")
        case .arriving(let fraction):
            return Row(
                .deviceSetup, title: DeviceImageGen.title, detail: DeviceSetupWords.arriving(fraction),
                symbol: "arrow.down.circle.dotted")
        case .stopped:
            return Row(
                .deviceSetup, title: DeviceSetupWords.row, detail: DeviceSetupWords.title(of: .unreachable),
                symbol: "exclamationmark.triangle", isLacking: true)
        case .unable(let lack):
            return Row(
                .device, title: DeviceImageGen.title, detail: lack.sentence, symbol: PaintSource.device.symbol,
                isDimmed: true)
        }
    }

    private static func cloud(_ hand: PaintHand) -> Section? {
        guard let cloud = hand.cloud else { return nil }
        return Section(
            title: CloudWords.leaves,
            rows: [
                Row(
                    .cloud, title: CloudWords.name, detail: PaintWords.cloudDetail(cloud.standing),
                    symbol: PaintSource.cloud.symbol, isOn: hand.slot.paintsInCloud)
            ])
    }

    /// The pages behind the painters, at the foot, where they are out of the way of choosing one.
    private static func pages(_ hand: PaintHand) -> Section? {
        var rows = [
            hand.machine.map {
                Row(.computer, title: $0.name, detail: $0.fact, symbol: PaintSource.machine.symbol)
            } ?? Row(.findComputer, title: CloudWords.useComputer, symbol: PaintSource.machine.symbol)
        ]
        if hand.hasDevice { rows.append(Row(.deviceSetup, title: DeviceImageGen.title, symbol: PaintSource.device.symbol)) }
        if hand.cloud != nil {
            rows.append(Row(.balance, title: CloudWords.balanceTitle, symbol: "square.stack"))
        }
        return Section(title: nil, rows: rows)
    }
}

/// The painter as the first chip of the brief wears it.
public struct PaintChip: Sendable, Equatable {
    public let source: PaintSource
    public let symbol: String
    public let value: String
    /// The same with the computer's name before its engine, for a row with room and no other place that says it.
    public let named: String
    /// Whether the chosen engine lacks files on the computer.
    public let isLacking: Bool
    /// Whether the computer it is to paint on did not answer.
    public let isAway: Bool
    /// What a screen reader says it is, and what is to be known about it.
    public let label: String
    public let note: String?

    public init(_ hand: PaintHand) {
        let slot = hand.slot
        source = slot.source
        symbol = slot.source.symbol
        value = slot.value(of: .engine)
        let missing = slot.engineAvailable(given: hand.machine?.sighting) == false
        isLacking = missing
        isAway = slot.source == .machine && hand.machine?.isAway == true
        named =
            slot.source == .machine
            ? hand.machine.map { Localized.text("%@ · %@", $0.name, slot.engine.short) } ?? slot.engine.short
            : slot.value(of: .engine)
        label = "\(PaintWords.title), \(named)"
        switch slot.source {
        case .machine:
            note = missing
                ? hand.machine?.sighting.map {
                    ImageGenWords.engineUnavailable(slot.engine, missing: $0.missing(for: slot.engine).count)
                } : isAway ? hand.machine.map { ImageGenJobWords.notAnswering(machine: $0.name) } : nil
        case .device: note = PaintWords.offline
        case .cloud: note = CloudWords.leaves
        }
    }
}

/// What is said about who paints, beyond what the cloud and a computer say of themselves.
public enum PaintWords {
    /// What the choice is called.
    public static var title: String { Localized.text("Painted by") }

    /// What is true of everything the device paints.
    public static var offline: String { Localized.text("Private and offline") }

    static func on(_ machine: String) -> String { Localized.text("On %@", machine) }

    /// The time it takes, which is what tells one engine from the next. Until one has been timed the number of its
    /// steps says as much as is known.
    static func detail(_ engine: ImageGenEngine, _ hand: PaintHand) -> String {
        var slot = hand.slot
        slot.setEngine(engine)
        let ask = ImageGenDesk(slot: slot).ask("")
        return hand.clock.measured(ask, on: slot.endpoint).map(ForgeClock.aboutLine)
            ?? Localized.text("%@ steps", "\(ask.recipe(seed: 0).steps)")
    }

    /// How large it paints, which is what the device gives up, and how long it takes.
    static func deviceDetail(_ hand: PaintHand) -> String {
        var slot = hand.slot
        slot.setDevice()
        let shape = "\(DeviceImageGen.side)×\(DeviceImageGen.side)"
        let takes = hand.clock.measured(ImageGenDesk(slot: slot).ask(""), on: DeviceImageGen.endpoint)
        return takes.map { Localized.text("%@ · %@", shape, ForgeClock.aboutLine($0)) } ?? shape
    }

    /// Who is behind the cloud, and how many are left once somebody has agreed to them, who has read it by then.
    static func cloudDetail(_ standing: CloudStanding?) -> String {
        guard let standing, standing.hasAgreed else { return CloudWords.modelLine(standing) }
        return CloudWords.left(standing)
    }

    /// The line an empty stage has while the device is to paint.
    public static var deviceEmptyBody: String {
        Localized.text("Describe a picture. %@ paints it, and nothing leaves it.", DeviceImageGen.title)
    }

    /// Where the work happens, until a picture has been timed.
    public static var deviceCostLine: String { Localized.text("Painted here. Nothing leaves %@.", DeviceImageGen.name) }

    /// What is said where more was held than the device can start from.
    public static var startsFromOne: String {
        Localized.text("%@ starts from one picture, so the first is kept", DeviceImageGen.title)
    }

    /// For one picture that waits for somebody else, or that they did not make.
    public static func instead(on name: String) -> String { Localized.text("Paint on %@ Instead", name) }

    /// What is said of a picture its computer is not there for, over the others who could paint it.
    public static func machineAway(others: [PaintSource]) -> String {
        others == [.cloud]
            ? CloudWords.machineAway
            : Localized.text("Your words are kept. Try again when it is back, or choose who paints this one.")
    }

    /// One press and a picture from everybody who can paint, with what it takes of what is counted.
    public static func oneFromEachDetail(_ names: [String], cost: String?) -> String {
        let painters = names.formatted(.list(type: .and, width: .narrow))
        return cost.map { Localized.text("%@ · %@", painters, $0) } ?? painters
    }
}
