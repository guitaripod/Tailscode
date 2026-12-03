import Foundation

/// A picture in one press: a named set of modules, a price choice and the words for its button.
/// A preset is content, not shape — applying one rearranges what the picture says and leaves the
/// format and the look exactly where the person put them.
public struct SharePreset: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let tagline: String
    public let symbolName: String
    public let modules: [ShareModule]
    public let money: ShareMoney

    /// The month as a story rather than a bill: the one model it was made of, the hours it was
    /// worked in, and the records worth telling someone about.
    public static let wrapped = SharePreset(
        id: "wrapped", title: Localized.text("Wrapped"),
        tagline: Localized.text("The model, the hours, the records"),
        symbolName: "gift", modules: [.signature, .hours, .records, .insights], money: .hidden)

    /// Which model did the work and when, beside the list of every model it beat.
    public static let models = SharePreset(
        id: "models", title: Localized.text("Models"),
        tagline: Localized.text("Which model did the work, and when"),
        symbolName: "cpu", modules: [.signature, .models, .hours, .tokens], money: .hidden)

    /// The month a machine the person owns carried: its work, its model and its records.
    public static let local = SharePreset(
        id: "local", title: Localized.text("Local"),
        tagline: Localized.text("Your own hardware, what it ran and how fast"),
        symbolName: "desktopcomputer", modules: [.local, .signature, .records, .insights],
        money: .hidden)

    /// What the window came to at API list prices, for the person who does want to share it.
    public static let spend = SharePreset(
        id: "spend", title: Localized.text("What it cost"),
        tagline: Localized.text("What the window came to, at API rates"),
        symbolName: "dollarsign.circle", modules: [.activity, .daily, .providers, .tokens],
        money: .shown)

    /// Every module the picture can hold, in the order it is drawn.
    public static let everything = SharePreset(
        id: "everything", title: Localized.text("Everything"),
        tagline: Localized.text("Every module the picture can hold"),
        symbolName: "square.grid.2x2", modules: ShareModule.selectable, money: .shown)

    /// The presets in the order they are offered: the story first, the accountant last.
    public static let all: [SharePreset] = [wrapped, models, local, spend, everything]

    public static func named(_ id: String) -> SharePreset? {
        all.first { $0.id == id }
    }

    /// A preset that names the person's own machine is only on offer where something ran on it;
    /// every other preset works on any account, drawing whatever of its modules the account has.
    public func isAvailable(in analytics: UsageAnalytics) -> Bool {
        id != Self.local.id || analytics.localWork != nil
    }

    /// The preset's modules for a format: only what the account can fill, in the one canonical
    /// order, and, where the format holds fewer than the preset names, the ones that rank last
    /// by ``ShareModule/priority(for:)`` left out.
    public func modules(for format: ShareFormat, in analytics: UsageAnalytics) -> [ShareModule] {
        let available = modules.filter { $0.isSelectable && $0.isAvailable(in: analytics) }
        return ShareSelection.trimmed(
            ShareSelection.canonical(available), for: format, in: analytics)
    }
}

/// The dice beside the presets: a set of modules and a price choice drawn from the account's own
/// available ones, the same for the same seed on every desk, and never the set already on screen
/// while another combination exists.
public enum ShareSurprise {
    /// The word on the control and the sentence under it, in one home so the three clients cannot
    /// drift apart.
    public static var title: String { Localized.text("Surprise me") }
    public static var hint: String { Localized.text("Draw a different set of modules") }

    /// Draws a picture for an account and a format. `current` is what the picture holds now, so
    /// a roll always changes something a person can see; without it the format's curated set is
    /// taken as the current one.
    public static func roll(
        for analytics: UsageAnalytics, format: ShareFormat, seed: UInt64,
        current: [ShareModule]? = nil
    ) -> (modules: [ShareModule], money: ShareMoney) {
        let pool = ShareModule.selectable.filter { $0.isAvailable(in: analytics) }
        guard !pool.isEmpty else { return ([], .shown) }
        var random = SeededRandom(seed: seed)
        let least: Int
        let most: Int
        if let capacity = format.capacity {
            least = min(pool.count, capacity)
            most = least
        } else {
            least = min(pool.count, 4)
            most = min(pool.count, 7)
        }
        let count = least + (most > least ? random.below(most - least + 1) : 0)
        var shuffled = pool
        random.shuffle(&shuffled)
        var picked = Array(shuffled.prefix(count))
        let asked = ShareSelection.canonical(current ?? format.curated(for: analytics))
        if Set(picked) == Set(asked) {
            if let spare = shuffled.first(where: { !picked.contains($0) }) {
                picked[picked.count - 1] = spare
            } else if picked.count > 1 {
                picked.removeLast()
            }
        }
        let modules = ShareSelection.canonical(picked)
        let money: ShareMoney = random.below(3) == 0 ? .shown : .hidden
        return (modules, money)
    }

    /// SplitMix64: a small, fixed generator so a seed words the same picture on every client and
    /// every build, with no dependence on the platform's own hashing.
    private struct SeededRandom: Sendable {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed
        }

        mutating func next() -> UInt64 {
            state = state &+ 0x9E37_79B9_7F4A_7C15
            var value = state
            value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
            value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
            return value ^ (value >> 31)
        }

        mutating func below(_ bound: Int) -> Int {
            guard bound > 1 else { return 0 }
            return Int(next() % UInt64(bound))
        }

        mutating func shuffle<T>(_ items: inout [T]) {
            guard items.count > 1 else { return }
            for index in stride(from: items.count - 1, to: 0, by: -1) {
                items.swapAt(index, below(index + 1))
            }
        }
    }
}
