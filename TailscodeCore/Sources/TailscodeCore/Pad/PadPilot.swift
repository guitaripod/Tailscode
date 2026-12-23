import Foundation

/// What a client says about the moment a button is pressed in: where the person is, what the ring is on and
/// what there is to do. The hints are made of the same answer, so none of them names a thing that would do
/// nothing.
public struct PadScene: Equatable, Sendable {
    /// What pressing what the ring is on takes.
    public enum Ground: Equatable, Sendable {
        /// The ring is on nothing.
        case nothing
        case plain
        /// It counts only once it has been held, such as an approval.
        case held
        /// The same, and the control itself knows for how long.
        case holdsItself
    }

    public var context: PadContext
    public var ground: Ground
    /// Every action that would do something now.
    public var can: Set<PadAction>
    /// Better words for what an action does here, such as what the button under the ring reads.
    public var words: [PadAction: String]

    public init(_ context: PadContext, ground: Ground = .nothing, can: Set<PadAction> = [], words: [PadAction: String] = [:]) {
        self.context = context
        self.ground = ground
        self.can = ground == .nothing ? can.subtracting([.press]) : can.union([.press])
        self.words = words
    }
}

/// What a client is to do about what a hand did.
public enum PadOrder: Equatable, Sendable {
    /// Move the ring that way. `step` counts the moves of one push.
    case move(PadDirection, step: Int)
    case run(PadAction)
    /// The button of something that lasts went down, and came up again. `isCut` says the hand did not let go:
    /// the pad left, or another button was pressed.
    case begin(PadAction)
    case end(PadAction, isCut: Bool)
    /// It would have counted had it been held.
    case tooShort(PadAction)
}

/// Decides what each thing a hand does on a pad means where the person is. Every client flies by it, so a
/// button means the same on a phone, a Mac and a Deck.
public struct PadPilot: Sendable {
    /// A button that is holding something down.
    public struct Grip: Equatable, Sendable {
        public let action: PadAction
        public let button: PadButton
        public let since: TimeInterval
        /// How long it has to be held to count, where the pilot is the one who counts.
        public let needs: TimeInterval?

        /// How much of that has passed, from 0 to 1.
        public func share(at time: TimeInterval) -> Double {
            guard let needs, needs > 0 else { return 0 }
            return min(1, max(0, (time - since) / needs))
        }
    }

    public var map: PadMap
    public private(set) var grip: Grip?
    /// The buttons that have done what they do in this press of them, and the context each went down in: a
    /// button that opened something says nothing in it when it comes up.
    private var spent: PadButtons = []
    private var repeating: [PadButton: PadAction] = [:]
    private var pressedIn: [PadButton: PadContext] = [:]
    private var movesSpent = false

    /// How long an approval is held on every client.
    public static let approval = ColosseumWorld.holds

    public init(map: PadMap = .standard) { self.map = map }

    public mutating func take(_ event: PadEvent, in scene: PadScene) -> [PadOrder] {
        switch event.kind {
        case .pressed(let button): return press(button, event, scene)
        case .held(let button): return hold(button, event, scene)
        case .tapped(let button): return tap(button, scene)
        case .repeated(let button, _):
            guard let action = repeating[button], scene.can.contains(action), pressedIn[button] == scene.context else { return [] }
            return [.run(action)]
        case .released(let button, _): return release(button, isCut: event.isCut)
        case .moved(let way, let step): return movesSpent ? [] : letGo(isCut: true) + [.move(way, step: step)]
        case .pushed, .arrived, .left: return []
        }
    }

    /// Lets a grip come to its end by itself.
    public mutating func tick(at time: TimeInterval) -> [PadOrder] {
        guard let grip, let needs = grip.needs, time - grip.since >= needs else { return [] }
        self.grip = nil
        return [.run(grip.action)]
    }

    /// Lets go of whatever is held, for a scene that has changed under it.
    public mutating func letGo(isCut: Bool = true) -> [PadOrder] {
        guard let grip else { return [] }
        self.grip = nil
        return [.end(grip.action, isCut: isCut)]
    }

    private mutating func press(_ button: PadButton, _ event: PadEvent, _ scene: PadScene) -> [PadOrder] {
        let dropped = letGo()
        pressedIn[button] = scene.context
        if button.direction != nil { movesSpent = false }
        for partner in event.down.buttons where partner != button {
            guard let action = map.action(for: PadPress(button, with: partner), in: scene.context), scene.can.contains(action)
            else { continue }
            spent.set(partner, true)
            spent.set(button, true)
            if button.direction != nil { movesSpent = true }
            return dropped + [.run(action)]
        }
        guard button.direction == nil else { return dropped }
        let plain = able(PadPress(button), scene)
        if plain == .press, scene.ground == .held || scene.ground == .holdsItself {
            spent.set(button, true)
            grip = Grip(action: .press, button: button, since: event.time, needs: scene.ground == .held ? Self.approval : nil)
            return dropped + [.begin(.press)]
        }
        guard let plain, able(PadPress(button, isHeld: true), scene) == nil, !map.isPartner(button, in: scene.context)
        else { return dropped }
        spent.set(button, true)
        if plain.repeats(in: scene.context) { repeating[button] = plain }
        return dropped + [.run(plain)]
    }

    private mutating func hold(_ button: PadButton, _ event: PadEvent, _ scene: PadScene) -> [PadOrder] {
        guard !spent.has(button), pressedIn[button] == scene.context, let action = able(PadPress(button, isHeld: true), scene)
        else { return [] }
        spent.set(button, true)
        guard action.isHeldDown else { return [.run(action)] }
        grip = Grip(action: action, button: button, since: event.time, needs: nil)
        return [.begin(action)]
    }

    private mutating func tap(_ button: PadButton, _ scene: PadScene) -> [PadOrder] {
        guard !spent.has(button), pressedIn[button] == scene.context, let action = able(PadPress(button), scene) else { return [] }
        spent.set(button, true)
        return [.run(action)]
    }

    private mutating func release(_ button: PadButton, isCut: Bool) -> [PadOrder] {
        spent.set(button, false)
        repeating[button] = nil
        pressedIn[button] = nil
        if button.direction != nil { movesSpent = false }
        guard let grip, grip.button == button else { return [] }
        let isShort = grip.needs != nil && !isCut
        return letGo(isCut: isCut) + (isShort ? [.tooShort(grip.action)] : [])
    }

    private func able(_ press: PadPress, _ scene: PadScene) -> PadAction? {
        map.action(for: press, in: scene.context).flatMap { scene.can.contains($0) ? $0 : nil }
    }
}

/// One thing the bar of hints says: the buttons to press, how, and what it does.
public struct PadHint: Equatable, Sendable, Identifiable {
    public let action: PadAction
    public let presses: [PadPress]
    public let words: String
    /// Whether it takes holding.
    public let isHeld: Bool

    public var id: PadAction { action }

    /// The hints of a scene, what matters most there first, no more than `most` of them.
    ///
    /// - Parameter taken: the buttons a scene has claimed for itself, which mean something else for as long.
    public static func line(for scene: PadScene, map: PadMap, taken: PadButtons = [], most: Int = 6) -> [PadHint] {
        var hints: [PadHint] = []
        let isArena = scene.context == .colosseum || scene.context == .raid
        for action in order where hints.count < most && !(isArena && action == .colosseum) {
            let together = action == .previous ? [.previous, .next] : [action]
            let presses = together.filter(scene.can.contains).compactMap { map.presses(for: $0, in: scene.context).first { !$0.uses(taken) } }
            guard let press = presses.first else { continue }
            let mustHold = action == .press && (scene.ground == .held || scene.ground == .holdsItself)
            hints.append(
                PadHint(
                    action: action, presses: presses, words: scene.words[action] ?? action.hint(in: scene.context),
                    isHeld: press.isHeld || mustHold))
        }
        return hints
    }

    /// Everything the pad does in a scene, for the card that is asked for by name.
    public static func all(for scene: PadScene, map: PadMap, taken: PadButtons = []) -> [(title: String, presses: [PadPress])] {
        PadRegistry.all.compactMap { definition in
            let presses = map.presses(for: definition.action, in: scene.context).filter { !$0.uses(taken) }
            return presses.isEmpty || !scene.can.contains(definition.action) ? nil : (definition.title, presses)
        }
    }

    private static let order: [PadAction] = [
        .press, .deny, .send, .enter, .interrupt, .rally, .openChat, .stop, .back, .itemMenu, .newChat, .write, .talk, .erase,
        .newest, .previous, .colosseum, .tab, .escape, .resetView, .sidebar, .search,
    ]
}
