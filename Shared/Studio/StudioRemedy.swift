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
    /// What can be done about one the cloud did not make.
    case cloud(CloudAct, machine: String)
    /// Has the picture the computer did not answer for painted in the cloud, this one alone.
    case inCloud(uses: Int, left: Int?)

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
        case .cloud(let act, let machine): return act.title(machine: machine)
        case .inCloud: return CloudWords.thisOne
        }
    }

    /// What a press on it costs, said before it.
    var detail: String? {
        guard case .inCloud(let uses, let left) = self else { return nil }
        return CloudWords.thisOneDetail(uses, left: left)
    }
}

/// A picture that is not coming, as the card over the stage tells it.
struct StudioTrouble: Equatable {
    enum Tone: Equatable {
        /// Something failed.
        case failure
        /// Nothing is broken: a rule, or a wait.
        case notice
        case waiting
    }

    var symbol: String?
    var tone = Tone.failure
    let title: String
    let detail: String
    let remedies: [StudioRemedy]
}

extension ImageStudio {
    /// What stands on the stage about a picture that did not arrive.
    func trouble(with job: ImageGenJob) -> StudioTrouble {
        if let refusal = job.refusal { return trouble(refusal) }
        let title = job.failure ?? job.line()
        guard offersCloud, sighting?.reachable == false, !job.endpoint.isCloud, CloudDesk.shared.model != nil else {
            return StudioTrouble(title: title, detail: job.ask.prompt, remedies: StudioRemedy.failed)
        }
        return StudioTrouble(
            symbol: "exclamationmark.triangle", tone: .waiting, title: title, detail: CloudWords.machineAway,
            remedies: [
                .retry, .inCloud(uses: CloudDesk.shared.takes(CloudDesk.shared.firstSize), left: CloudDesk.shared.left),
            ])
    }

    /// The same for a press that was not sent.
    func troubleSending(_ reason: String) -> StudioTrouble {
        if let refusal = cloudRefusal { return trouble(refusal) }
        return StudioTrouble(
            title: reason, detail: StudioWords.nothingSent,
            remedies: StudioRemedy.refused(engine: refused?.ask.engine ?? slot.engine, sighting: sighting))
    }

    private func trouble(_ refusal: CloudRefusal) -> StudioTrouble {
        StudioTrouble(
            symbol: refusal.symbol, tone: refusal.isWait ? .waiting : .notice, title: refusal.title,
            detail: refusal.sentence(left: CloudDesk.shared.standing?.left),
            remedies: acts(for: refusal).map { .cloud($0, machine: endpoint.shortName) })
    }
}
