import Foundation

/// What a person presses to give an action a button, read as they would describe it: tapped, held, or pressed
/// while another is down.
public struct PadCapture: Sendable {
    /// What has been pressed so far, for the sheet that is waiting to show it.
    public private(set) var showing: PadPress?
    private var first: PadButton?
    private var isDone = false

    public init() {}

    /// What was pressed, once it is certain which of the three it is.
    public mutating func take(_ event: PadEvent) -> PadPress? {
        guard !isDone else { return nil }
        switch event.kind {
        case .pressed(let button):
            if let first, event.down.has(first), first != button { return finish(PadPress(button, with: first)) }
            first = button
            showing = PadPress(button)
        case .held(let button) where button == first: return finish(PadPress(button, isHeld: true))
        case .tapped(let button) where button == first: return finish(PadPress(button))
        case .released(let button, _) where button == first && event.isCut:
            first = nil
            showing = nil
        default: break
        }
        return nil
    }

    private mutating func finish(_ press: PadPress) -> PadPress {
        isDone = true
        showing = press
        return press
    }
}

/// Waits for the button a person wants something to come on. Every button of the pad is its own meanwhile, so
/// none of them does what it usually does, and it gives up by itself when nothing is pressed: a hand that has
/// only the pad has no other way out.
public struct PadRecording {
    public enum Step: Equatable, Sendable {
        /// Still waiting, with what has been pressed so far and how much of the time is left, from 1 to 0.
        case waiting(PadPress?, left: Double)
        /// That one cannot be had, and why. It goes on waiting.
        case refused(String)
        case offered(PadMapEditor.Offer)
        case lapsed
    }

    /// The action that is to get a button, and whether it keeps the ones it has.
    public let id: String
    public let keeps: Bool
    private let hub: PadHub
    private let claim: PadHub.Claim
    private var capture = PadCapture()
    private var mark: UInt64
    private var since: TimeInterval

    /// How long it waits for a press.
    public static let patience: TimeInterval = 8

    public init(for id: String, keeps: Bool = false, on hub: PadHub = .shared, at time: TimeInterval = PadClock.now) {
        self.id = id
        self.keeps = keeps
        self.hub = hub
        claim = hub.claim(PadButtons(PadButton.allCases), sticks: [.left, .right])
        mark = hub.now
        since = time
    }

    /// Asks what has become of it, once for every frame or so.
    public mutating func step(in map: PadMap, at time: TimeInterval = PadClock.now) -> Step {
        for event in hub.events(since: &mark) {
            since = time
            guard let press = capture.take(event) else { continue }
            capture = PadCapture()
            switch PadMapEditor.offer(press, to: id, in: map, keeps: keeps) {
            case .refused(let why): return .refused(why)
            case let offer: return .offered(offer)
            }
        }
        let left = 1 - (time - since) / Self.patience
        return left > 0 ? .waiting(capture.showing, left: left) : .lapsed
    }
}

/// The controller page's own reckoning, the same on every client: whether a press may be given to an action,
/// who has it now, and what the file has to say for it to be so.
public enum PadMapEditor {
    /// What giving a press to an action comes to. The changes are what the file is to be told.
    public enum Offer: Equatable, Sendable {
        case refused(String)
        case free(PadPress, [String: PadMapFile.Change])
        /// Others have it, and are named before they lose it.
        case taken(PadPress, from: [Conflict], [String: PadMapFile.Change])
    }

    public struct Conflict: Equatable, Sendable {
        public let id: String
        public let title: String
    }

    /// - Parameter keeps: whether the action keeps the buttons it has beside this one.
    public static func offer(_ press: PadPress, to id: String, in map: PadMap, keeps: Bool = true) -> Offer {
        guard let definition = PadRegistry.definition(id) else { return .refused(Localized.text("That action does not exist")) }
        if press.button.direction != nil, press.with == nil {
            return .refused(Localized.text("The cross moves the ring. Press it while you hold a shoulder button."))
        }
        if definition.action.isHeldDown, press.with != nil {
            return .refused(Localized.text("Talking lasts as long as one button is down."))
        }
        let press = definition.action.isHeldDown ? PadPress(press.button, isHeld: true) : press
        let losing = conflicts(press, for: id, in: map)
        let changes = adding(press, to: id, in: map, keeps: keeps)
        if let left = stranded(by: changes, in: map) {
            return .refused(Localized.text("“%@” needs that button. Give it another one first.", left.title))
        }
        return losing.isEmpty ? .free(press, changes) : .taken(press, from: losing, changes)
    }

    /// Who loses this press if the action gets it: whoever has it anywhere the action means something.
    static func conflicts(_ press: PadPress, for id: String, in map: PadMap) -> [Conflict] {
        guard let definition = PadRegistry.definition(id) else { return [] }
        let owners = Set(definition.contexts.compactMap { map.action(for: press, in: $0) }).subtracting([definition.action])
        return PadRegistry.all.filter { owners.contains($0.action) }.map { Conflict(id: $0.id, title: $0.title) }
    }

    /// Gives a press to an action, and takes it from whoever has it where the two meet.
    static func adding(_ press: PadPress, to id: String, in map: PadMap, keeps: Bool = true) -> [String: PadMapFile.Change] {
        guard let definition = PadRegistry.definition(id) else { return [:] }
        var changes: [String: PadMapFile.Change] = [:]
        for conflict in conflicts(press, for: id, in: map) {
            guard let other = PadRegistry.definition(conflict.id) else { continue }
            let left = (map.specs[other.id] ?? []).flatMap { spec -> [String] in
                guard let read = PadPress.parse(spec), read.press == press else { return [spec] }
                let kept = (read.contexts ?? other.contexts).intersection(other.contexts).subtracting(definition.contexts)
                return kept.isEmpty ? [] : [PadMap.spec(press, in: kept, of: other)]
            }
            changes[other.id] = change(to: left, of: other)
        }
        let kept = keeps ? (map.specs[id] ?? []).filter { PadPress.parse($0)?.press != press } : []
        changes[id] = change(to: kept + [press.spec], of: definition)
        return changes
    }

    /// Takes a button away from an action. The last way to press and the last way back cannot be taken: a
    /// person who has only the pad in hand could not give them back.
    public static func removing(_ spec: String, from id: String, in map: PadMap) -> [String: PadMapFile.Change]? {
        guard let definition = PadRegistry.definition(id) else { return nil }
        let changes = [id: change(to: (map.specs[id] ?? []).filter { $0 != spec }, of: definition)]
        return stranded(by: changes, in: map) == nil ? changes : nil
    }

    /// Leaves an action without any button, where the pad can do without it.
    public static func clearing(_ id: String, in map: PadMap) -> [String: PadMapFile.Change]? {
        guard let definition = PadRegistry.definition(id), map.specs[id]?.isEmpty == false else { return nil }
        let changes = [id: change(to: [], of: definition)]
        return stranded(by: changes, in: map) == nil ? changes : nil
    }

    /// The map as it is once the file says this too.
    public static func after(_ changes: [String: PadMapFile.Change], in map: PadMap) -> PadMap {
        var specs = map.specs
        for (id, change) in changes {
            switch change {
            case .restoreDefault: specs[id] = PadRegistry.definition(id)?.defaults
            case .bind(let own): specs[id] = own
            }
        }
        return PadMap.build(overrides: specs)
    }

    /// What would be left somewhere without a button that no pad can do without.
    private static func stranded(by changes: [String: PadMapFile.Change], in map: PadMap) -> PadDefinition? {
        let after = after(changes, in: map)
        return [PadAction.press, .back].compactMap(PadRegistry.definition(of:)).first { definition in
            definition.contexts.contains { after.presses(for: definition.action, in: $0).isEmpty }
        }
    }

    public static func isCustomized(_ id: String, in map: PadMap) -> Bool {
        PadRegistry.definition(id).map { (map.specs[id] ?? []) != $0.defaults } ?? false
    }

    private static func change(to specs: [String], of definition: PadDefinition) -> PadMapFile.Change {
        specs == definition.defaults ? .restoreDefault : .bind(specs)
    }

    /// The page's sections, in the order they are read.
    public static func sections() -> [(group: PadGroup, definitions: [PadDefinition])] {
        PadGroup.allCases.compactMap { group in
            let own = PadRegistry.all.filter { $0.group == group && !PadMap.unavailable.contains($0.action) }
            return own.isEmpty ? nil : (group, own)
        }
    }
}
