import Foundation

/// The model that ships inside the device, where the device has one: on Apple's platforms the one
/// Apple Intelligence runs. It tells a turn when the person filed no model of their own, or theirs
/// is not in memory, so a turn is told on a phone that has no server of its own to ask.
///
/// It is a seam rather than a type here because the framework that runs it is not on every
/// platform: the clients that can link it hand the desk one (`NeuralGistDesk.useDevice`), and a
/// check hands it one that answers without a model.
public protocol NeuralGistDeviceModel: Sendable {
    /// Who wrote a telling, as a person reads it beside the words ("Apple Intelligence").
    var name: String { get }
    /// Where it was written, as the sentence beside the words says it ("on this iPhone").
    var place: String { get }
    /// Whether the device has the model, switched on and ready for the language the app speaks.
    /// Read often and from any thread, so it answers from what it last read and never asks the
    /// system on the caller's thread.
    var isAvailable: Bool { get }
    /// Whether it may work this moment: available, the app in front, the device neither hot nor
    /// saving power. Asked only when a telling is due, so a telling already held stays shown
    /// while the device rests.
    var mayTell: Bool { get }
    /// Whether the device is warmer than it is at rest, though not yet hot: it then rests longer
    /// between tellings (`NeuralGistDevicePolicy.rest`).
    var isWarm: Bool { get }
    /// Writes a telling from an ask it fits to its own context: `make` builds the ask from at most
    /// that many characters of the log. Gives back the ask that was answered with the model's
    /// words, or nil when it wrote nothing that could be read.
    func tell(fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?) async -> (ask: NeuralGistAsk, text: String)?
}

/// How the device's own model is paced. It shares the phone with everything else the phone does,
/// so it works at most a third of the time: after a telling that took some seconds it rests twice
/// as long before it writes another, whichever turn that is for. A warm device rests as long as a
/// running turn waits between its tellings, so it works at most a ninth of the time: an iPhone Air
/// told turns a third of the time went from warm to hot in two and a half minutes, and stops there.
public enum NeuralGistDevicePolicy {
    public static let restPerSecondTaken = 2.0
    public static let warmRestPerSecondTaken = NeuralGistPolicy.waitPerSecondTaken
    /// The longest a telling may take before it is given up: a model that slow is a device
    /// working too hard.
    public static let longest: TimeInterval = 45

    public static func rest(afterTaking seconds: TimeInterval, warm: Bool = false) -> TimeInterval {
        max(0, seconds) * (warm ? warmRestPerSecondTaken : restPerSecondTaken)
    }
}

/// The words a telling by the device's own model wears.
public enum NeuralGistDeviceWords {
    /// A product's name, never translated.
    public static let appleIntelligence = "Apple Intelligence"
    public static var thisIPhone: String { Localized.text("this iPhone") }
    public static var thisIPad: String { Localized.text("this iPad") }
    public static var thisMac: String { Localized.text("this Mac") }
}
