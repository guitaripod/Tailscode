import Foundation

/// The model that ships inside the device, where the device has one: on Apple's platforms the one
/// Apple Intelligence runs. It leads wherever there is one (`DeviceLead`), so a turn is told on a
/// phone that has no server to ask and nothing set up.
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
    /// How it stands where it cannot answer, which is what somebody is told to do about it.
    var standing: BuiltInModel { get }
    /// Whether it may work this moment: available, the app in front, the device neither hot nor
    /// saving power. Asked only when a telling is due, so a telling already held stays shown
    /// while the device rests.
    var mayTell: Bool { get }
    /// Whether the device is warmer than it is at rest, though not yet hot: it then rests longer
    /// between tellings (`NeuralGistDevicePolicy.rest`).
    var isWarm: Bool { get }
    /// Whether it rests between tellings at all. A phone or an iPad always does; a Mac holds its
    /// speed and rests only once it is hot (`NeuralGistDevicePolicy.needsRest`).
    var needsRest: Bool { get }
    /// Writes a telling from an ask it fits to its own context: `make` builds the ask from at most
    /// that many characters of the log. Gives back the ask that was answered with the model's
    /// words, or nil when it wrote nothing that could be read.
    func tell(fitting make: @escaping @Sendable (Int) -> NeuralGistAsk?) async -> (ask: NeuralGistAsk, text: String)?
}

extension NeuralGistDeviceModel {
    public var needsRest: Bool { true }
    public var standing: BuiltInModel { isAvailable ? .ready : .none }
}

/// A model small enough that a turn's log is cut into parts for it and it only names them, which is how the
/// device's own is asked. One of two billion parameters asked to find the stages itself lost the shape of its
/// answer in 5 of 40 long turns; given the parts it told all 40, and wrote half as much. A larger one cuts the
/// turn better than the app does.
public enum SmallModel {
    static let under = 9.0

    public static func isGivenParts(_ helper: ImageGenHelper) -> Bool {
        if helper.model == OwnModel.alias { return true }
        return PlainModelScout.parameters(in: [helper.model, helper.label ?? ""]).map { $0 < under } ?? false
    }
}

/// Who writes first where the device has a model of its own and another is filed.
///
/// The device's own leads: it is there without a download or a server, it works where no network reaches,
/// the system keeps it cool and betters it with every update, and nothing it reads leaves the device. A
/// model somebody picked by hand goes before it, because they picked it. One the app filed by itself
/// stands in while the device may not write (hot, saving power, at rest) or wrote nothing.
public enum DeviceLead {
    public static func leads(over filed: ImageGenHelper?) -> Bool { filed?.isChosenByHand != true }
}

/// How the device's own model is paced. It shares the phone with everything else the phone does,
/// so it works at most a third of the time: after a telling that took some seconds it rests twice
/// as long before it writes another, whichever turn that is for. A warm device rests as long as a
/// running turn waits between its tellings, so it works at most a ninth of the time: an iPhone Air
/// told turns a third of the time went from warm to hot in two and a half minutes, and stops there.
///
/// A Mac is not paced for its heat until it is hot. One with agents at work on it reads as warm all
/// day without a telling having warmed it, and paced as a phone it wrote for seven seconds and
/// rested for fifty-seven, so a turn read in two stretches was not told within a minute. It told
/// twelve turns back to back in 56 seconds and stood where it had started.
public enum NeuralGistDevicePolicy {
    /// Whether the device may write at a thermal state (`ProcessInfo.ThermalState`, 0 at rest to 3
    /// critical): a phone or an iPad stops where it is serious, a Mac where it is critical.
    public static func mayWork(heat: Int, isMac: Bool) -> Bool { heat < (isMac ? 3 : 2) }

    /// Whether the device rests the longer time between tellings.
    public static func isWarm(heat: Int, isMac: Bool) -> Bool { heat >= (isMac ? 2 : 1) }

    /// Whether the device rests between tellings at all.
    public static func needsRest(heat: Int, isMac: Bool) -> Bool { !isMac || heat >= 2 }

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
