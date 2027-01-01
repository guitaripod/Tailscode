import Foundation

/// How a turn ended.
public enum TurnOutcome: Sendable, Equatable {
    case done
    case failed
    case stopped
    /// Ended while nobody here was watching, so how is not known.
    case unknown

    /// How a turn is remembered in a line: how long, how much, what it touched — or what went wrong.
    public func line(duration: TimeInterval?, tools: Int, files: Int, failure: String? = nil) -> String {
        switch self {
        case .failed:
            if let failure, !failure.isEmpty { return Localized.text("Failed: %@", failure) }
            return Localized.text("Something went wrong")
        case .stopped:
            return Localized.text("Stopped")
        case .unknown:
            return Localized.text("Finished")
        case .done:
            var parts = [Localized.text("Done")]
            if let duration, duration >= 1 { parts[0] = Localized.text("Done in %@", Elapsed.running(duration)) }
            if tools > 0 { parts.append(Localized.text("%lld tools", tools)) }
            if files > 0 {
                parts.append(
                    files == 1
                        ? Localized.text("edited 1 file") : Localized.text("edited %lld files", files))
            }
            return parts.joined(separator: " · ")
        }
    }
}
