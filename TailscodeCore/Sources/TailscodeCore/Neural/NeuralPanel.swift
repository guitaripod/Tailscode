import Foundation

/// A part of an Ironwit a person can size and take away by itself.
///
/// Each panel is drawn in points of its own: a desk lays a panel out as if it were at its normal
/// size and magnifies the whole of it, rows, glyphs, padding and words together, so a panel at
/// half again its size is the same panel seen closer and nothing in it is cut or crowded.
///
/// The raw names are what devices hold in their settings and are never renamed.
public enum NeuralPanel: String, CaseIterable, Sendable {
    case card
    case head
    case steps
    case story
    case detail
    case controls

    /// Whether the panel can be taken away. The card is what a closed Ironwit is, and the story is
    /// what an open one is for.
    public var canHide: Bool { self != .card && self != .story }

    /// The area of the chat's own type the panel follows until it is given a size, nil for the
    /// head, which is a picture and follows the window's zoom alone.
    public var chatArea: TypeArea? {
        switch self {
        case .card, .steps, .controls: return .chrome
        case .head: return nil
        case .story: return .answer
        case .detail: return .mono
        }
    }

    public var title: String {
        switch self {
        case .card: return Localized.text("Closed card")
        case .head: return Localized.text("Head")
        case .steps: return Localized.text("Step list")
        case .story: return Localized.text("What it said")
        case .detail: return Localized.text("Step detail")
        case .controls: return Localized.text("Replay and buttons")
        }
    }

    /// What the panel holds, said by the things a person points at, and for a panel that can go,
    /// where its work is done without it.
    public var detail: String {
        switch self {
        case .card: return Localized.text("The line a turn rests as: its picture, counts and buttons")
        case .head: return Localized.text("The picture with its names and numbers. Without it, Ironwit opens at once and draws no 3D")
        case .steps: return Localized.text("The zone chips, the search and every step")
        case .story: return Localized.text("In short, the notes and the result")
        case .detail: return Localized.text("The step you picked, beside the story in a wide window. Without it, a step opens under its own line")
        case .controls: return Localized.text("Replay, the words of the answer, Rows, Share and Close. Without them, Esc closes Ironwit")
        }
    }
}

/// How a person set up their Ironwit: a size for all of it, a size for any panel of it, the panels
/// they took away, and the side the head and the steps stand on.
///
/// Sizes cascade. A panel's own size stands; without one it takes the size of the whole, and
/// without that it follows the part of the chat it is most like (`NeuralPanel.chatArea`), so a
/// person who never opened this page sees type that agrees with the rest of their window.
public struct NeuralPanelSetup: Equatable, Sendable {
    /// The side of the open Ironwit the head and the steps stand on.
    public enum ColumnSide: String, CaseIterable, Sendable {
        case left
        case right

        public var title: String {
            switch self {
            case .left: return Localized.text("Left")
            case .right: return Localized.text("Right")
            }
        }
    }

    /// Where a panel's size comes from, which a settings row says beside the number.
    public enum Source: Equatable, Sendable {
        case own
        case whole
        case chat
    }

    /// The size of the whole Ironwit; nil follows the chat.
    public private(set) var whole: Double?
    private var sizes: [NeuralPanel: Double]
    public private(set) var hidden: Set<NeuralPanel>
    public var columnSide: ColumnSide

    public init(
        whole: Double? = nil, sizes: [NeuralPanel: Double] = [:], hidden: Set<NeuralPanel> = [],
        columnSide: ColumnSide = .left
    ) {
        self.whole = whole.map(TypeScale.snapped)
        self.sizes = sizes.mapValues(TypeScale.snapped)
        self.hidden = hidden.filter(\.canHide)
        self.columnSide = columnSide
    }

    public static let standard = NeuralPanelSetup()
    public var isStandard: Bool { self == .standard }

    /// The panel's own size, nil while it takes another's.
    public func size(of panel: NeuralPanel) -> Double? { sizes[panel] }

    public func source(of panel: NeuralPanel) -> Source {
        if sizes[panel] != nil { return .own }
        return whole == nil ? .chat : .whole
    }

    /// The size the panel is drawn at, before the window's zoom.
    public func scale(of panel: NeuralPanel, chat: (TypeArea) -> Double) -> Double {
        sizes[panel] ?? whole ?? panel.chatArea.map(chat) ?? TypeScale.standard
    }

    /// The size the slider of the whole stands at: its own, or the chat's answers it follows.
    public func wholeScale(chat: (TypeArea) -> Double) -> Double { whole ?? chat(.answer) }

    public func shows(_ panel: NeuralPanel) -> Bool { !hidden.contains(panel) }

    public func sizing(_ panel: NeuralPanel, to scale: Double?) -> NeuralPanelSetup {
        var next = self
        next.sizes[panel] = scale.map(TypeScale.snapped)
        return next
    }

    public func sizingWhole(to scale: Double?) -> NeuralPanelSetup {
        var next = self
        next.whole = scale.map(TypeScale.snapped)
        return next
    }

    public func showing(_ panel: NeuralPanel, _ shown: Bool) -> NeuralPanelSetup {
        guard panel.canHide else { return self }
        var next = self
        if shown { next.hidden.remove(panel) } else { next.hidden.insert(panel) }
        return next
    }

    public func standing(_ side: ColumnSide) -> NeuralPanelSetup {
        var next = self
        next.columnSide = side
        return next
    }

    /// The setup worked out for a window: every panel's size with the zoom on it.
    public func resolved(zoom: Double, chat: (TypeArea) -> Double) -> NeuralPanels {
        NeuralPanels(
            scales: Dictionary(
                uniqueKeysWithValues: NeuralPanel.allCases.map { ($0, scale(of: $0, chat: chat) * zoom) }),
            hidden: hidden, columnSide: columnSide)
    }
}

/// What `NeuralStageMetrics` lays a row out for: how much each panel is magnified, which are
/// there, and which side the column stands on.
public struct NeuralPanels: Equatable, Sendable {
    private let scales: [NeuralPanel: Double]
    public let hidden: Set<NeuralPanel>
    public let columnSide: NeuralPanelSetup.ColumnSide

    /// The least and the most a panel is ever magnified, the zoom included.
    public static let lowest = 0.4
    public static let highest = 5.0

    public init(
        scales: [NeuralPanel: Double] = [:], hidden: Set<NeuralPanel> = [],
        columnSide: NeuralPanelSetup.ColumnSide = .left
    ) {
        self.scales = scales.mapValues {
            $0.isFinite ? min(max($0, Self.lowest), Self.highest) : 1
        }.filter { $0.value != 1 }
        self.hidden = hidden.filter(\.canHide)
        self.columnSide = columnSide
    }

    /// Every panel, at its normal size, the column on the left: the design as it was drawn.
    public static let standard = NeuralPanels()

    public func scale(_ panel: NeuralPanel) -> Double { scales[panel] ?? 1 }
    public func shows(_ panel: NeuralPanel) -> Bool { !hidden.contains(panel) }
    /// Whether an open Ironwit has a column beside its story.
    public var hasColumn: Bool { shows(.head) || shows(.steps) }
}

/// Where the setup lives: one key a size, absent while it is not set, so a panel given back to the
/// chat leaves nothing behind. Read on every layout of every Ironwit, so the answer is held.
public enum NeuralPanelStore {
    public static let didChange = Notification.Name("tailscode.ironwit.didChange")
    /// What every key of the setup begins with.
    public static let keyPrefix = "tailscode.ironwit."

    static let wholeKey = keyPrefix + "size.all"
    static let hiddenKey = keyPrefix + "hidden"
    static let sideKey = keyPrefix + "column"
    static func sizeKey(_ panel: NeuralPanel) -> String { keyPrefix + "size.\(panel.rawValue)" }

    nonisolated(unsafe) private static let defaults = UserDefaults.standard
    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: NeuralPanelSetup?

    public static func current() -> NeuralPanelSetup {
        lock.lock()
        defer { lock.unlock() }
        if let held { return held }
        let read = readSetup()
        held = read
        return read
    }

    private static func readSetup() -> NeuralPanelSetup {
        func size(_ key: String) -> Double? {
            let stored = defaults.double(forKey: key)
            return stored > 0 ? stored : nil
        }
        var sizes: [NeuralPanel: Double] = [:]
        for panel in NeuralPanel.allCases { sizes[panel] = size(sizeKey(panel)) }
        let names = defaults.string(forKey: hiddenKey)?.split(separator: ",").map(String.init) ?? []
        return NeuralPanelSetup(
            whole: size(wholeKey), sizes: sizes, hidden: Set(names.compactMap(NeuralPanel.init(rawValue:))),
            columnSide: defaults.string(forKey: sideKey).flatMap(NeuralPanelSetup.ColumnSide.init) ?? .left)
    }

    /// Writes what changed and tells every open Ironwit. Nothing is posted for a write that
    /// changed nothing, so a slider dragged through one value costs the screens one pass.
    public static func set(_ next: NeuralPanelSetup) {
        guard next != current() else { return }
        write(next.whole, wholeKey)
        for panel in NeuralPanel.allCases { write(next.size(of: panel), sizeKey(panel)) }
        let names = NeuralPanel.allCases.filter(next.hidden.contains).map(\.rawValue)
        write(names.isEmpty ? nil : names.joined(separator: ","), hiddenKey)
        write(next.columnSide == .left ? nil : next.columnSide.rawValue, sideKey)
        lock.lock()
        held = next
        lock.unlock()
        StoreNotice.post(didChange)
    }

    public static func update(_ change: (NeuralPanelSetup) -> NeuralPanelSetup) { set(change(current())) }

    public static func reset() { set(.standard) }

    private static func write(_ value: Any?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    /// Lets go of the held answer after defaults were written some other way.
    public static func forget() {
        lock.lock()
        held = nil
        lock.unlock()
    }
}

/// The words of the Ironwit page of Settings, once for every desk.
public enum NeuralPanelWords {
    public static var pageTitle: String { Localized.text("Ironwit") }
    public static var sizesTitle: String { Localized.text("Panels") }
    public static var sizesFooter: String {
        Localized.text("Every panel has a size of its own and most can be taken away. An open Ironwit shows each change at once.")
    }
    public static var wholeTitle: String { Localized.text("All of Ironwit") }
    public static var wholeDetail: String { Localized.text("Every panel without a size of its own") }
    public static var sideTitle: String { Localized.text("Head and steps") }
    public static var sideDetail: String { Localized.text("The side of an open Ironwit they stand on, where the window is wide enough for two columns") }
    public static var resetTitle: String { Localized.text("Reset Ironwit") }
    public static var resetDetail: String { Localized.text("Every panel back, at the chat's own size, with the head on the left") }
    public static var giveBack: String { Localized.text("Stop sizing it on its own") }
    public static var readingTitle: String { Localized.text("Reading") }
    public static var previewLabel: String { Localized.text("How an open Ironwit is laid out") }

    public static func shows(_ panel: NeuralPanel) -> String { Localized.text("Show %@", panel.title) }

    /// Where a panel's size comes from, nil when it is its own. The head is a picture, so with no
    /// size to follow it stands at the size it was drawn for.
    public static func source(of panel: NeuralPanel, in setup: NeuralPanelSetup) -> String? {
        switch setup.source(of: panel) {
        case .own: return nil
        case .whole: return Localized.text("as all of Ironwit")
        case .chat: return panel.chatArea == nil ? Localized.text("normal size") : Localized.text("as the chat")
        }
    }

    /// Where the size of the whole comes from, nil when it was set.
    public static func wholeSource(_ setup: NeuralPanelSetup) -> String? { setup.whole == nil ? Localized.text("as the chat") : nil }
}
