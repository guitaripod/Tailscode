import Foundation

/// The queue's errand in the cloud. There is no line to join there and nothing to watch: one request is one
/// picture, it answers when the picture is there, and one is painted at a time for each person.
///
/// The name a picture is asked for under is what keeps it from being painted or counted twice. A request that
/// was cut off, by a lost connection or an app that was closed, is asked after by that name before it is ever
/// made again, and the picture waits on the server for a day.
extension ImageGenQueue {
    /// Says who paints in the cloud. Whatever was waiting for it goes on.
    ///
    /// - Parameter catalog: what it names, for how long one takes.
    public func paint(with painter: (any CloudPainter)?, catalog: CloudCatalog = .none) {
        locked { state in
            state.painter = painter
            var times: [CloudSize: TimeInterval] = [:]
            for size in catalog.model?.sizes ?? [] { times[size.size] = size.seconds }
            state.cloudTimes = times
        }
        guard painter != nil, everything.contains(where: { $0.endpoint.isCloud && $0.isOut }) else { return }
        send(on: .cloud)
    }

    private enum Turn {
        case paint(ImageGenJob, any CloudPainter)
        case wait(until: Date)
        case over
    }

    /// Paints what is asked of the cloud, one after another in the order it was asked for. Whatever waits for
    /// Cloud to open does not hold up the others.
    func paintAll(_ token: UUID) async {
        let address = ImageGenEndpoint.cloud.address
        while !Task.isCancelled {
            let turn = locked { state -> Turn in
                guard state.senders[address]?.token == token else { return .over }
                let mine = state.jobs.filter { $0.endpoint.isCloud && $0.isOut }
                if let painter = state.painter {
                    if let due = mine.first(where: { !$0.isPostponed() }) { return .paint(due, painter) }
                    if let next = mine.compactMap(\.notBefore).min() { return .wait(until: next) }
                }
                state.senders[address] = nil
                return .over
            }
            switch turn {
            case .paint(let job, let painter): await paint(job, with: painter)
            case .wait(let moment):
                await bell(address + "|send").wait(min(60, max(0.05, moment.timeIntervalSinceNow)))
            case .over: return
            }
        }
    }

    /// Follows one picture until it is here, is refused, or nothing has answered for as long as a machine
    /// would be given to wake.
    private func paint(_ job: ImageGenJob, with painter: any CloudPainter) async {
        let bell = bell(ImageGenEndpoint.cloud.address + "|send")
        var held = job
        var silentSince: Date?
        var tries = 0
        var posts = 0
        while !Task.isCancelled, let now = self.job(job.id), now.remoteID == job.remoteID, now.isOut,
            !now.isPostponed()
        {
            held = now
            let began = Date()
            let isFirst = !held.attempted
            guard
                let marked = change(held, {
                    $0.attempted = true
                    $0.phase = .painting
                    $0.startedAt = $0.startedAt ?? began
                })
            else { break }
            held = marked
            let answer = isFirst ? await painter.paint(held.cloudOrder) : await painter.collect(held.remoteID)
            guard !Task.isCancelled else { return }
            if isFirst { posts += 1 }
            if answer != .silent, answer != .unreached {
                silentSince = nil
                tries = 0
                change(held) { $0.silentSince = nil }
            }
            switch answer {
            case .painted(let painted):
                let took = isFirst ? Date().timeIntervalSince(began) : nil
                return await bring(held, painted, took: took, from: painter)
            case .stillPainting:
                change(held) { $0.confirmed = true }
                await bell.wait(tempo.cloud)
            case .busy:
                change(held) {
                    $0.attempted = false
                    $0.phase = .waiting(ahead: 1)
                    $0.startedAt = nil
                }
                await bell.wait(tempo.cloud)
            case .unknown:
                guard posts < 3 else { return refuse(held, CloudRefusal(.down)) }
                change(held) { $0.attempted = false }
            case .refused(let refusal):
                return refuse(held, refusal)
            case .silent, .unreached:
                let hasLeft = answer == .silent
                let since = silentSince ?? Date()
                silentSince = since
                tries += 1
                change(held) {
                    $0.silentSince = $0.silentSince ?? since
                    $0.attempted = hasLeft
                }
                guard Date().timeIntervalSince(since) < (hasLeft ? tempo.waking : tempo.refused) else {
                    return refuse(held, CloudRefusal(.silent), mayBeThere: hasLeft)
                }
                await bell.wait(min(8, tempo.silent * Double(tries)))
            }
        }
    }

    /// Brings the finished file here, writes it, and only then lets the server delete its own.
    private func bring(
        _ job: ImageGenJob, _ painted: CloudPainted, took: TimeInterval?, from painter: any CloudPainter
    ) async {
        guard
            let held = change(job, {
                $0.confirmed = true
                $0.phase = .collecting
            })
        else { return }
        let began = Date()
        var tries = 0
        while !Task.isCancelled, self.job(job.id)?.remoteID == job.remoteID {
            do {
                let data = try await painter.fetch(painted)
                if land(held, data: data, item: nil, seconds: took, by: painted) { takeBack([held]) }
                return
            } catch let refusal as CloudRefusal where refusal.kind != .silent {
                return refuse(held, refusal)
            } catch {
                guard !Task.isCancelled else { return }
                tries += 1
                guard Date().timeIntervalSince(began) < tempo.waking else {
                    return refuse(held, CloudRefusal(.silent))
                }
                try? await Task.sleep(nanoseconds: UInt64(min(8, tempo.silent * Double(tries)) * 1_000_000_000))
            }
        }
    }

    /// Ends a job that was not painted, with the reason as something the stage can act on. One that may still
    /// be waiting on the server keeps its name, so that trying again looks for it first.
    func refuse(_ job: ImageGenJob, _ refusal: CloudRefusal, mayBeThere: Bool = true) {
        let mayBeThere = mayBeThere && (refusal.kind == .silent || refusal.kind == .room)
        change(job) {
            $0.refusal = refusal
            $0.phase = .failed(refusal.title)
            $0.progress = nil
            $0.silentSince = nil
            $0.attempted = mayBeThere
            $0.confirmed = false
            $0.startedAt = nil
        }
    }

    /// Tells the server that a picture is here, or not wanted any more. Whether it has heard.
    func letGo(_ name: String) async -> Bool {
        guard let painter = locked({ $0.painter }) else { return true }
        return await painter.forget(name)
    }

    /// Has a picture that is not here yet painted somewhere else than it was asked of, in its own words. It
    /// keeps its tile. A machine that may have taken it is told to let it go, so that one press never makes
    /// two of it.
    public func move(
        _ id: String, to endpoint: ImageGenEndpoint, as ask: ImageGenAsk, at moment: Date = Date()
    ) {
        guard let old = job(id), old.endpoint != endpoint else { return }
        hangUp(id)
        let moved = replace(old) { job, state in
            job = job.again(at: moment)
            job.endpoint = endpoint
            job.ask = ask
            job.expected = Self.expected(ask, on: endpoint, in: state)
        }
        guard moved else { return }
        if old.attempted, old.isOut || !old.confirmed { takeBack([old]) }
        send(on: endpoint)
    }

    /// Has a picture the cloud could not take today asked for again when it opens.
    public func postpone(_ id: String, until opening: Date, at moment: Date = Date()) {
        guard let old = job(id), old.endpoint.isCloud, !old.isOut else { return }
        let waits = replace(old) { job, _ in
            job = job.again(at: moment)
            job.notBefore = opening
        }
        if waits { send(on: .cloud) }
    }
}

extension ImageGenJob {
    /// What is asked of the cloud. An edit keeps the shape of what it starts from, as it does on a machine.
    var cloudOrder: CloudOrder {
        let unwanted = ask.negative.trimmingCharacters(in: .whitespacesAndNewlines)
        return CloudOrder(
            name: remoteID, words: ask.prompt + (unwanted.isEmpty ? "" : CloudWords.leavingOut(unwanted)),
            aspect: ask.references.isEmpty ? ask.aspect : nil, size: ask.cloud ?? .oneK, cutout: ask.cutout,
            references: ask.references.map { ImageGenFiles.current($0.path) })
    }
}
