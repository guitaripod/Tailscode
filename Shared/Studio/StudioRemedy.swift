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

    /// The same where the cloud could make this one: the computer is asked again first.
    static func failed(cloud: StudioRemedy?) -> [StudioRemedy] {
        cloud.map { [.retry, $0, .putAway] } ?? failed
    }

    /// For one that was not sent, because the machine lacks what `engine` needs: the engine it does
    /// have, the list of what is missing, and another look. The cloud, where it is offered, is the second.
    static func refused(
        engine: ImageGenEngine, sighting: ImageGenSighting?, cloud: StudioRemedy? = nil
    ) -> [StudioRemedy] {
        let other = sighting?.readyEngines.first { $0 != engine }
        let own = [other.map(StudioRemedy.useEngine), .missing].compactMap { $0 }
        return own.prefix(1) + [cloud].compactMap { $0 } + own.dropFirst() + [.wake]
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
        if let refusal = job.refusal { return trouble(refusal, of: job.ask) }
        let title = job.failure ?? job.line()
        let cloud = job.endpoint.isCloud || job.lacksRoomHere ? nil : cloudRemedy
        guard let cloud, sighting?.reachable == false else {
            return StudioTrouble(title: title, detail: job.ask.prompt, remedies: StudioRemedy.failed(cloud: cloud))
        }
        return StudioTrouble(
            symbol: "exclamationmark.triangle", tone: .waiting, title: title, detail: CloudWords.machineAway,
            remedies: [.retry, cloud])
    }

    /// The cloud for the one picture the computer did not make, where there is a cloud.
    private var cloudRemedy: StudioRemedy? {
        guard offersCloud, CloudDesk.shared.model != nil else { return nil }
        return .inCloud(uses: CloudDesk.shared.takes(CloudDesk.shared.firstSize), left: CloudDesk.shared.left)
    }

    /// The same for a press that was not sent.
    func troubleSending(_ reason: String) -> StudioTrouble {
        if let refusal = cloudRefusal { return trouble(refusal, of: refused?.ask) }
        return StudioTrouble(
            title: reason, detail: StudioWords.nothingSent,
            remedies: StudioRemedy.refused(engine: refused?.ask.engine ?? slot.engine, sighting: sighting,
                cloud: cloudRemedy))
    }

    private func trouble(_ refusal: CloudRefusal, of ask: ImageGenAsk?) -> StudioTrouble {
        StudioTrouble(
            symbol: refusal.symbol, tone: refusal.isWait ? .waiting : .notice, title: refusal.title,
            detail: refusal.sentence(left: CloudDesk.shared.standing?.left),
            remedies: acts(for: refusal, of: ask).map { .cloud($0, machine: endpoint.shortName) })
    }
}
