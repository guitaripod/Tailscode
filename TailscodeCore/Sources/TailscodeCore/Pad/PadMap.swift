import Foundation

/// A way to use a button: tapped, held, or pressed while another one is down.
public struct PadPress: Hashable, Sendable {
    public let button: PadButton
    /// Another button that is down when this one goes down.
    public let with: PadButton?
    public let isHeld: Bool

    public init(_ button: PadButton, with: PadButton? = nil, isHeld: Bool = false) {
        self.button = button
        self.with = with
        self.isHeld = isHeld && with == nil
    }

    func uses(_ buttons: PadButtons) -> Bool { buttons.has(button) || with.map(buttons.has) ?? false }

    /// As the file writes it: `a`, `hold+a`, `l1+a`.
    public var spec: String { (isHeld ? "hold+" : with.map { $0.rawValue + "+" } ?? "") + button.rawValue }

    /// Reads one, and the contexts it is kept to where it says so: `chat,asking:hold+y`.
    public static func parse(_ spec: String) -> (press: PadPress, contexts: Set<PadContext>?)? {
        var body = spec.lowercased().filter { !$0.isWhitespace }
        var contexts: Set<PadContext>?
        if let mark = body.firstIndex(of: ":") {
            let named = body[..<mark].split(separator: ",")
            let known = named.compactMap { PadContext(rawValue: String($0)) }
            guard !known.isEmpty, known.count == named.count else { return nil }
            contexts = Set(known)
            body = String(body[body.index(after: mark)...])
        }
        let parts = body.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        guard let last = parts.last, let button = PadButton(rawValue: last), parts.count <= 2 else { return nil }
        guard parts.count == 2 else { return (PadPress(button), contexts) }
        if parts[0] == "hold" { return (PadPress(button, isHeld: true), contexts) }
        guard let with = PadButton(rawValue: parts[0]), with != button else { return nil }
        return (PadPress(button, with: with), contexts)
    }
}

/// Every action with the buttons it is on once the person's file has had its say, and what each press comes
/// to in each context.
public struct PadMap: Equatable, Sendable {
    /// What each action ended up on, as the file would write it, by the action's name.
    public let specs: [String: [String]]
    private let actions: [PadContext: [PadPress: PadAction]]
    /// What is wrong with the file, in words for the person who wrote it.
    public let issues: [String]

    public static let standard = PadMap.build(overrides: [:])

    /// Actions this build cannot do at all, which are left out of the map and of the page. Set once at launch,
    /// before anything is read.
    nonisolated(unsafe) public static var unavailable: Set<PadAction> = []

    /// A button the app ships an action on steps aside, without a word, for one the person gave to something
    /// else, so an update never takes a button from a hand already using it.
    ///
    /// - Parameter said: what is already known to be wrong with the file the overrides were read from.
    public static func build(overrides: [String: [String]], said: [String] = []) -> PadMap {
        var specs: [String: [String]] = [:]
        var actions: [PadContext: [PadPress: PadAction]] = [:]
        var owners: [PadContext: [PadPress: String]] = [:]
        var issues = said
        let known = PadRegistry.all.filter { !unavailable.contains($0.action) }
        for definition in known.sorted(by: { overrides[$0.id] != nil && overrides[$1.id] == nil }) {
            let isChosen = overrides[definition.id] != nil
            var bound: [String] = []
            for spec in overrides[definition.id] ?? definition.defaults {
                guard let (press, contexts) = PadPress.parse(spec) else {
                    issues.append(Localized.text("cannot read \"%@\" for %@", spec, definition.id))
                    continue
                }
                let wanted = (contexts ?? definition.contexts).intersection(definition.contexts)
                let taken = wanted.filter { owners[$0]?[press] != nil }
                if isChosen, let other = taken.first.flatMap({ owners[$0]?[press] }) {
                    issues.append(Localized.text("%@ and %@ both want %@", other, definition.id, press.spec))
                }
                let free = wanted.subtracting(taken)
                guard !free.isEmpty else { continue }
                for context in free {
                    owners[context, default: [:]][press] = definition.id
                    actions[context, default: [:]][press] = definition.action
                }
                bound.append(taken.isEmpty ? spec : Self.spec(press, in: free, of: definition))
            }
            specs[definition.id] = bound
        }
        return PadMap(specs: specs, actions: actions, issues: issues)
    }

    static func spec(_ press: PadPress, in contexts: Set<PadContext>, of definition: PadDefinition) -> String {
        guard contexts != definition.contexts else { return press.spec }
        return PadContext.allCases.filter(contexts.contains).map(\.rawValue).joined(separator: ",") + ":" + press.spec
    }

    public func action(for press: PadPress, in context: PadContext) -> PadAction? { actions[context]?[press] }

    /// The ways to do this here, a plain press before a held one.
    public func presses(for action: PadAction, in context: PadContext) -> [PadPress] {
        (actions[context] ?? [:]).filter { $0.value == action }.map(\.key).sorted { Self.rank($0) < Self.rank($1) }
    }

    /// Whether this button is ever pressed together with another one here, and so waits to see whether it is.
    public func isPartner(_ button: PadButton, in context: PadContext) -> Bool {
        (actions[context] ?? [:]).keys.contains { $0.with == button }
    }

    private static func rank(_ press: PadPress) -> Int {
        (press.isHeld ? 100 : press.with == nil ? 0 : 200) + (PadButton.allCases.firstIndex(of: press.button) ?? 0)
    }
}
