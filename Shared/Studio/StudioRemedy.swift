import TailscodeCore

/// The things a card over the stage offers about what went wrong, the first of them the one worth a
/// press without reading the rest: chosen from what is known about the machine rather than from the
/// words of the failure.
enum StudioRemedy: Equatable {
    case retry
    case wake
    case useEngine(ImageGenEngine)
    case machine
    case missing
    case putAway
    case reuse

    /// For a picture that did not arrive.
    static let failed: [StudioRemedy] = [.retry, .putAway, .machine]

    /// For one that was not sent, because the machine lacks what `engine` needs: the engine it does
    /// have, the list of what is missing, and another look.
    static func refused(engine: ImageGenEngine, sighting: ImageGenSighting?) -> [StudioRemedy] {
        let other = sighting?.readyEngines.first { $0 != engine }
        return [other.map(StudioRemedy.useEngine), .missing, .wake].compactMap { $0 }
    }

    var title: String {
        switch self {
        case .retry: return ImageGenJobWords.tryAgain
        case .wake: return ImageGenMachineWords.checkAgain
        case .useEngine(let engine): return Localized.text("Paint with %@", engine.label)
        case .machine: return ImageGenMachineWords.change
        case .missing: return Localized.text("See what is missing")
        case .putAway: return ImageGenJobWords.putAway
        case .reuse: return ForgeWords.reuseTitle
        }
    }
}
