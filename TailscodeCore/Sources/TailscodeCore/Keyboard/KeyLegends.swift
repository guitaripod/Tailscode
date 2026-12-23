import Foundation

/// The caps controls wear, worked out once for each place the keyboard can be: they are asked for on
/// every frame that shows them.
public final class KeyLegends {
    /// Everything about where the keyboard is that changes what a key does.
    public struct Ground: Equatable, Sendable {
        let context: KeyContext
        let vim: VimMode?
        let awaiting: Bool
        let claims: String
        let keys: Int

        /// `claims` names the keys the focused pane keeps for what it holds, and `keys` which reading
        /// of the person's own keys this is.
        public init(context: KeyContext, vim: VimMode?, awaiting: Bool, claims: String, keys: Int) {
            self.context = context
            self.vim = vim
            self.awaiting = awaiting
            self.claims = claims
            self.keys = keys
        }
    }

    private var ground: Ground?
    private var caps: [String: String?] = [:]

    public init() {}

    /// What a control's cap reads from here, or nothing when no key does it. `held` is the key of the
    /// platform's own menu bar, which every hand there knows: it goes before a bound key that has to be
    /// held as well, and after one that is only pressed.
    public func cap(
        for id: String, from ground: Ground, keys: ShortcutSet, held: () -> String? = { nil },
        reaches: ([KeyChord]) -> Bool
    ) -> String? {
        if ground != self.ground {
            self.ground = ground
            caps = [:]
        }
        if let known = caps[id] { return known }
        let cap = Self.choose(keys.quickest(id, reaches: reaches), KeySpec.display, held: held)
        caps[id] = .some(cap)
        return cap
    }

    /// One key to show out of the bound one and the menu bar's, as `write` spells it.
    public static func choose(
        _ bound: [KeyChord]?, _ write: ([KeyChord]) -> String, held: () -> String?
    ) -> String? {
        guard let bound else { return held() }
        let isPressed = bound.allSatisfy { !$0.control && !$0.alt }
        return isPressed ? write(bound) : held() ?? write(bound)
    }
}
