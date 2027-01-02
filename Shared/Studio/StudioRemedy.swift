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
    case cloud(CloudAct, home: String)
    /// Has the picture somebody else did not make painted by another of them, this one alone.
    case instead(StudioOtherPainter)

    /// For a picture that did not arrive: the same again, and another painter where there is one. A computer that
    /// is the only one may have been the wrong one.
    static func failed(by source: PaintSource = .machine, others: [StudioOtherPainter] = []) -> [StudioRemedy] {
        guard let other = others.first else { return [.retry, .putAway] + (source == .machine ? [.machine] : []) }
        return [.retry, .instead(other), .putAway]
    }

    /// For one that was not sent, because the machine lacks what `engine` needs: the engine it does
    /// have, the list of what is missing, and another look. Another painter, where there is one, is the second.
    static func refused(
        engine: ImageGenEngine, sighting: ImageGenSighting?, others: [StudioOtherPainter] = []
    ) -> [StudioRemedy] {
        let ready = sighting?.readyEngines.first { $0 != engine }
        let own = [ready.map(StudioRemedy.useEngine), .missing].compactMap { $0 }
        return own.prefix(1) + others.prefix(1).map(StudioRemedy.instead) + own.dropFirst() + [.wake]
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
        case .cloud(let act, let home): return act.title(machine: home)
        case .instead(let other): return other.title
        }
    }

    /// What a press on it costs, said before it.
    var detail: String? {
        guard case .instead(let other) = self else { return nil }
        return other.detail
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
        let others = others(for: job)
        guard job.ask.source == .machine, !others.isEmpty, sighting?.reachable == false else {
            return StudioTrouble(
                title: title, detail: job.ask.prompt,
                remedies: StudioRemedy.failed(by: job.ask.source, others: others))
        }
        return StudioTrouble(
            symbol: "exclamationmark.triangle", tone: .waiting, title: title,
            detail: PaintWords.machineAway(others: others.map(\.source)),
            remedies: [.retry] + others.map(StudioRemedy.instead))
    }

    /// The same for a press that was not sent.
    func troubleSending(_ reason: String) -> StudioTrouble {
        if let refusal = cloudRefusal { return trouble(refusal, of: refused?.ask) }
        return StudioTrouble(
            title: reason, detail: StudioWords.nothingSent,
            remedies: StudioRemedy.refused(
                engine: refused?.ask.engine ?? slot.engine, sighting: sighting,
                others: refused.map { others(for: $0.ask) } ?? []))
    }

    private func trouble(_ refusal: CloudRefusal, of ask: ImageGenAsk?) -> StudioTrouble {
        let hand = self.hand
        let home = hand.home(for: ask).map(hand.name) ?? ""
        return StudioTrouble(
            symbol: refusal.symbol, tone: refusal.isWait ? .waiting : .notice, title: refusal.title,
            detail: refusal.sentence(left: CloudDesk.shared.standing?.left),
            remedies: acts(for: refusal, of: ask).map { .cloud($0, home: home) })
    }
}
