import Foundation

/// Where somebody who came in through the first setup has got to, from a machine that answers to a picture and
/// one change to it. Nobody else is ever on these steps, so a Studio that was in use before them says nothing new.
///
/// Settled is written down as a word and never as nothing: what is taken out of the defaults comes back on Linux.
public enum FirstPictureSteps {
    enum Step: String {
        /// The machine is there and has painted nothing yet.
        case words
        /// The first picture is there and nothing has been asked of it.
        case change
        case over
    }

    /// Where it is written down, which a check gives a place of its own.
    struct Shelf: @unchecked Sendable { let defaults: UserDefaults }

    @TaskLocal static var shelf = Shelf(defaults: .standard)
    private static var defaults: UserDefaults { shelf.defaults }
    private static let stepKey = "tailscode.image.first.step"
    private static let pictureKey = "tailscode.image.first.picture"
    private static let ownKey = "tailscode.image.first.own"

    static var step: Step { defaults.string(forKey: stepKey).flatMap(Step.init(rawValue:)) ?? .over }

    /// The words of the person's own that are asked for first.
    static var ownWords: String? { defaults.string(forKey: ownKey).flatMap { $0.isEmpty ? nil : $0 } }

    /// Files what is asked for while the machine is set up, or takes it back.
    public static func ask(_ ask: FirstPictureAsk?) { set(ask?.own ?? "", ownKey) }

    /// The machine the first setup made has answered.
    public static func begin() { move(to: .words) }

    /// Whether the next picture is the first there ever was here.
    public static var awaitsFirst: Bool { step == .words }

    /// Takes in a picture that landed, and says whether it was the first.
    public static func landed(_ picture: String) -> Bool {
        guard step == .words else { return false }
        set(picture, pictureKey)
        set("", ownKey)
        move(to: .change)
        return true
    }

    /// What to try on a picture, for the first one and until something else has been asked for.
    public static func change(for picture: String, words: String) -> FirstPictureChange? {
        guard step == .change, defaults.string(forKey: pictureKey) == picture else { return nil }
        return .of(words)
    }

    /// Something was asked for. The first picture is on its way or behind them, and from there they know how.
    public static func asked() {
        guard step == .change else { return }
        move(to: .over)
    }

    private static func move(to step: Step) { set(step.rawValue, stepKey) }

    private static func set(_ value: String, _ key: String) {
        guard defaults.string(forKey: key) ?? "" != value else { return }
        defaults.set(value, forKey: key)
        StoreNotice.post(ImageGenStore.didChange)
    }
}

extension ImageGenBrief {
    /// What an empty stage offers to start from: something worth looking at until there is a first picture, and
    /// from then on what the models can be trusted with.
    public static var starters: [Example] {
        FirstPictureSteps.awaitsFirst ? FirstPictureIdea.all.map(\.example) : Array(examples.prefix(4))
    }

    /// Those of them that whoever is to paint can make.
    public static func starters(for slot: ImageGenSlot) -> [Example] {
        starters.filter { $0.id != "cutout" || slot.cutoutApplies }
    }
}
