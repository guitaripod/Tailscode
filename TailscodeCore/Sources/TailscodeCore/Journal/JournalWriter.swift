import Foundation

/// Why nobody writes on a page. The page is whole without it: everything counted is there, in the
/// chats' own words, with one line that says why there are no sentences and what can be done.
public enum JournalSilence: Sendable, Hashable {
    /// This device has no such model.
    case missing
    /// It has one that does not write the language the app speaks.
    case foreign
    /// Apple Intelligence is switched off in the system's settings.
    case off
    /// The system is still fetching the model.
    case fetching
    case hot
    case lowPower
    /// The app is behind another one.
    case behind
    /// The system asked to be left alone for a while.
    case heldBack
    case failed
    /// A check or a bench is running.
    case muted

    /// Whether the page is written on by itself once this has passed.
    public var passes: Bool {
        switch self {
        case .hot, .lowPower, .behind, .fetching: true
        case .missing, .foreign, .off, .heldBack, .failed, .muted: false
        }
    }
}

/// What arrives while the model writes one ask.
public enum JournalStroke: Sendable, Equatable {
    case kind(JournalKind)
    /// The whole sentence so far.
    case text(String)
    case names([String])
    /// What the ask read and wrote, in tokens.
    case usage(read: Int, written: Int)
}

public enum JournalFailure: Error, Sendable, Equatable {
    /// It would not write about this. The next ask may well be answered.
    case refused
    case heldBack
    case unavailable
    case broken(String)
}

/// The model inside the device, as the Journal asks it. A seam rather than a type here, because the
/// framework that runs it is on Apple's platforms only: a client that can link it hands the desk one
/// (``JournalDesk/use(_:)``), and a check or a demo hands it one that answers without a model.
public protocol JournalWriter: Sendable {
    /// Who writes, as the foot of the page says it ("Apple Intelligence").
    var name: String { get }
    /// Where, as the same line says it ("this iPhone").
    var place: String { get }
    /// Why it may not write this moment, and nil while it may. Read often and from any thread, so
    /// it answers from what it last read.
    var silence: JournalSilence? { get }
    /// The language it writes in, by its English name; nil for English.
    var language: String? { get }
    /// Reads the rules of what will be asked first, while the page is still being counted, so the
    /// first word comes as soon as there is something to write about.
    func warm(_ rules: String)
    func write(_ ask: JournalAsk) -> AsyncThrowingStream<JournalStroke, any Error>
}
