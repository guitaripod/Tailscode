import Foundation

/// What a device says about a clip when nobody is looking at the Studio: the words that made it,
/// and what it took or why there is none.
///
/// Nothing is said about a render that somebody stopped, or that is still out.
public struct ForgeArrival: Sendable, Equatable {
    public let id: String
    public let title: String
    public let body: String
    /// The clip, or nil when there is none.
    public let asset: ForgeAsset?

    public init?(_ job: ForgeJob, on machine: String?) {
        switch job.phase {
        case .done(let landed):
            asset = landed
            body = Self.cost(job, on: machine)
        case .failed(let reason):
            asset = nil
            body = reason
        case .drafting, .submitting, .queued, .running, .cancelled:
            return nil
        }
        id = Self.id(of: job)
        title = Self.title(of: job)
    }

    public static func id(of job: ForgeJob) -> String { "clip-" + (job.handle ?? "last") }

    static func title(of job: ForgeJob) -> String {
        let words = job.recipe.prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        return words.isEmpty ? ForgeEntryPoint.title : words.ellipsized(to: 72)
    }

    /// A render found again after the app was closed has a clock that ran while nobody watched, so
    /// what it took is not claimed.
    private static func cost(_ job: ForgeJob, on machine: String?) -> String {
        guard let seconds = job.worked, let machine else {
            return Localized.text("The clip is here")
        }
        return Localized.text("Rendered in %@ on %@", ForgeClock.words(seconds), machine)
    }
}

/// Which endings of a clip are news.
///
/// A device tells each of them once: when it lands, or when a render that ended while the app was
/// closed is found again. Losing touch with a machine leaves the render to be looked for at every
/// return to the app, and hearing the same thing from every look is not news either.
public struct ForgeEndings: Sendable {
    private struct Ending: Equatable {
        let id: String
        let startedAt: Date?
        let asset: ForgeAsset?
        let reason: String?
    }

    private var told: Ending?

    public init() {}

    /// What to say about the clip as it now stands, or nil when there is nothing new to say. `light`
    /// is what the way in to clips wears, which goes dark once somebody has seen how it ended.
    public mutating func hear(
        _ job: ForgeJob, light: ForgeLight, on machine: String?
    ) -> ForgeArrival? {
        guard light == .landed || light == .failed, let arrival = ForgeArrival(job, on: machine) else {
            return nil
        }
        let ending = Ending(
            id: arrival.id, startedAt: job.startedAt, asset: arrival.asset,
            reason: arrival.asset == nil ? arrival.body : nil)
        guard ending != told else { return nil }
        told = ending
        return arrival
    }
}
