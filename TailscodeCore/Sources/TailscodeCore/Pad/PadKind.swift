import Foundation

/// The family a controller belongs to, which decides what its buttons are called and look like.
public enum PadKind: String, CaseIterable, Sendable, Codable {
    case xbox, playStation, nintendo, steamDeck, kishi, generic

    /// What the hardware says it is, read from its name and, where they are known, the numbers its maker
    /// registered. The name goes first: a Kishi reports an Xbox pad's numbers on some hosts.
    public static func read(name: String, vendor: Int? = nil, product: Int? = nil) -> PadKind {
        let name = name.lowercased()
        func says(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        if says("kishi") { return .kishi }
        if says("steam deck") || vendor == 0x28DE && product == 0x1205 { return .steamDeck }
        if says("dualsense", "dualshock", "playstation", "ps5", "ps4") || vendor == 0x054C { return .playStation }
        if says("nintendo", "switch pro", "joy-con", "joycon") || vendor == 0x057E { return .nintendo }
        if says("xbox", "x-box") || vendor == 0x045E { return .xbox }
        return .generic
    }

    /// The letter printed on the face button that stands there. Nintendo prints them the other way round.
    public func letter(at place: PadPlace) -> PadButton {
        switch (place, self) {
        case (.south, .nintendo): return .b
        case (.east, .nintendo): return .a
        case (.west, .nintendo): return .y
        case (.north, .nintendo): return .x
        case (.south, _): return .a
        case (.east, _): return .b
        case (.west, _): return .x
        case (.north, _): return .y
        }
    }

    /// Where a face button stands on this pad, and nothing for any other button.
    public func place(of button: PadButton) -> PadPlace? { PadPlace.allCases.first { letter(at: $0) == button } }

    /// What is printed on the button or what the maker's own words call it.
    public func name(of button: PadButton) -> String {
        if let known = Self.names[self]?[button] { return known }
        switch button {
        case .a: return "A"
        case .b: return "B"
        case .x: return "X"
        case .y: return "Y"
        case .up: return Localized.text("Up")
        case .down: return Localized.text("Down")
        case .left: return Localized.text("Left")
        case .right: return Localized.text("Right")
        case .menu: return Localized.text("Menu")
        case .options: return Localized.text("View")
        case .share: return Localized.text("Share")
        case .p1: return "P1"
        case .p2: return "P2"
        case .p3: return "P3"
        case .p4: return "P4"
        default: return button.rawValue.uppercased()
        }
    }

    private static let names: [PadKind: [PadButton: String]] = [
        .xbox: [.l1: "LB", .r1: "RB", .l2: "LT", .r2: "RT", .l3: "LS", .r3: "RS"],
        .playStation: [
            .a: "Cross", .b: "Circle", .x: "Square", .y: "Triangle", .menu: "Options", .options: "Create",
            .share: "Mute",
        ],
        .nintendo: [
            .l1: "L", .r1: "R", .l2: "ZL", .r2: "ZR", .l3: "LS", .r3: "RS", .menu: "+", .options: "−",
            .share: "Capture",
        ],
        .steamDeck: [.p1: "R4", .p2: "L4", .p3: "R5", .p4: "L5", .share: "Quick Access"],
        .kishi: [.p1: "R4", .p2: "L4", .p3: "R5", .p4: "L5", .options: "Options"],
    ]

    /// What the family is called where a pad has no name of its own to show.
    public var title: String {
        switch self {
        case .xbox: return "Xbox"
        case .playStation: return "PlayStation"
        case .nintendo: return "Nintendo"
        case .steamDeck: return "Steam Deck"
        case .kishi: return "Razer Kishi"
        case .generic: return Localized.text("Controller")
        }
    }
}

/// How much is left in a controller's own battery.
public struct PadBattery: Equatable, Sendable {
    /// From 0 to 1.
    public let level: Double
    public let isCharging: Bool

    public init(level: Double, isCharging: Bool) {
        self.level = min(1, max(0, level))
        self.isCharging = isCharging
    }
}

/// One controller that is connected.
public struct PadIdentity: Equatable, Sendable, Identifiable {
    /// Its source's own name for it, which stays as long as it is connected.
    public let id: String
    public let name: String
    public let kind: PadKind
    /// The buttons it has. The live picture draws these and the map greys out the rest.
    public var buttons: PadButtons
    public var battery: PadBattery?
    public var canRumble: Bool

    public init(
        id: String, name: String, kind: PadKind, buttons: PadButtons = PadIdentity.usual, battery: PadBattery? = nil,
        canRumble: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.buttons = buttons
        self.battery = battery
        self.canRumble = canRumble
    }

    /// What every pad this app drives has: all of them but the small middle one and the paddles.
    public static let usual = PadButtons(PadButton.allCases.filter { ![.share, .p1, .p2, .p3, .p4].contains($0) })
}
