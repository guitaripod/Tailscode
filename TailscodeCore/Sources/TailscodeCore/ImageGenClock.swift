import Foundation

/// How long a picture takes on the machine that paints it, learned from the ones it has painted.
///
/// The machine says how long each run took, so a wait in line or a slow upload never counts as
/// painting. Only pictures alike in everything that changes the cost are compared, and the middle of
/// the last few is what is said, the quicker one where two share the middle: one morning that loaded
/// the model cold moves an average for days, and this not at all from the second picture on.
/// Remembered between launches, because the first render of the day is the one whose wait a person
/// knows least about.
public struct ImageGenClock: Sendable, Equatable, Codable {
    /// How many of the most recent are kept for each kind of picture.
    static let window = 5
    /// How many kinds are kept at all, the longest unused going first.
    static let kinds = 120

    private struct Record: Sendable, Equatable, Codable {
        var seconds: [Double]
        var at: Date
        var work: Double
    }

    private var records: [String: Record] = [:]

    public init() {}

    public mutating func learn(
        _ ask: ImageGenAsk, on machine: ImageGenEndpoint, seconds: Double, at moment: Date = Date()
    ) {
        guard seconds > 0, seconds.isFinite else { return }
        let key = Self.key(ask, machine)
        var record = records[key] ?? Record(seconds: [], at: moment, work: Self.work(ask))
        record.seconds = Array((record.seconds + [seconds]).suffix(Self.window))
        record.at = moment
        records[key] = record
        guard records.count > Self.kinds else { return }
        let oldest = records.min { $0.value.at < $1.value.at }?.key
        if let oldest { records[oldest] = nil }
    }

    /// What a picture like this one has been taking, or nil until one has been painted. This is the
    /// figure that is said out loud, so nothing is ever put in its place.
    public func measured(_ ask: ImageGenAsk, on machine: ImageGenEndpoint) -> TimeInterval? {
        records[Self.key(ask, machine)].map { Self.middle($0.seconds) }
    }

    /// The best that can be done for planning rather than for saying: measured where it was, else
    /// scaled from what the same engine did there at another size or length.
    public func guess(_ ask: ImageGenAsk, on machine: ImageGenEndpoint) -> TimeInterval? {
        if let measured = measured(ask, on: machine) { return measured }
        let family = Self.family(ask.engine, machine)
        let nearest = records.filter { $0.key.hasPrefix(family) && $0.value.work > 0 }
            .max { $0.value.at < $1.value.at }?.value
        return nearest.map { Self.middle($0.seconds) * Self.work(ask) / $0.work }
    }

    /// The quiet line beside the Generate control, for one picture or for several one after the
    /// other, or nil while there is nothing measured to say.
    public func line(_ ask: ImageGenAsk, on machine: ImageGenEndpoint, count: Int = 1) -> String? {
        measured(ask, on: machine).map {
            if machine.isCloud { return CloudWords.takes($0 * Double(max(1, count))) }
            return Localized.text(
                "about %@ on %@", ForgeClock.words($0 * Double(max(1, count))), machine.shortName)
        }
    }

    private static func middle(_ seconds: [Double]) -> Double {
        seconds.isEmpty ? 0 : seconds.sorted()[(seconds.count - 1) / 2]
    }

    /// Megapixels times sampler steps, twice over when an avoid list makes the sampler look both
    /// ways. It only ever compares one ask with another on the same engine.
    private static func work(_ ask: ImageGenAsk) -> Double {
        let recipe = ask.recipe(seed: 0)
        let megapixels = ask.mode == .edit ? 1 : ask.size.megapixels
        return megapixels * Double(recipe.steps) * (recipe.guidance > 1 ? 2 : 1)
    }

    private static func family(_ engine: ImageGenEngine, _ machine: ImageGenEndpoint) -> String {
        machine.displayHost + "|" + engine.rawValue + "|"
    }

    /// An edit is painted at the size of what it starts from, so the size asked for says nothing
    /// about it, and one with four pictures reads four pictures first. The device has one size and one
    /// number of steps, so only what it starts from counts.
    private static func key(_ ask: ImageGenAsk, _ machine: ImageGenEndpoint) -> String {
        if let size = ask.cloud { return machine.displayHost + "|\(size.rawValue)|\(ask.references.count)" }
        if machine.isDevice { return machine.displayHost + "|\(ask.references.count)" }
        let recipe = ask.recipe(seed: 0)
        let frame =
            ask.mode == .edit ? "edit\(ask.references.count)" : ask.size.rawValue
        return family(ask.engine, machine)
            + [frame, "\(recipe.steps)", recipe.guidance > 1 ? "guided" : "plain"]
            .joined(separator: "|")
    }
}
