import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The queue's two errands on each machine: putting jobs on it, and asking after them.
extension ImageGenQueue {
    /// Starts sending what waits for this machine, unless that is already happening.
    func send(on endpoint: ImageGenEndpoint) {
        locked { state in
            guard !state.resting, state.senders[endpoint.address] == nil else { return }
            var loop = Loop()
            loop.task = Task.detached { [weak self, token = loop.token] in
                await self?.sendAll(on: endpoint, token)
            }
            state.senders[endpoint.address] = loop
        }
        bell(endpoint.address + "|send").ring()
    }

    private func sendAll(on endpoint: ImageGenEndpoint, _ token: UUID) async {
        guard !endpoint.isCloud else { return await paintAll(token) }
        guard !endpoint.isDevice else { return await paintOnDevice(endpoint, token) }
        while !Task.isCancelled {
            let next = locked { state -> ImageGenJob? in
                guard state.senders[endpoint.address]?.token == token else { return nil }
                let waiting = state.jobs.first {
                    $0.endpoint.address == endpoint.address && $0.phase == .sending
                }
                if waiting == nil { state.senders[endpoint.address] = nil }
                return waiting
            }
            guard let next else { return }
            await send(next)
        }
    }

    /// The device paints its own, one at a time and in the order they were asked for. It stops when the
    /// engine puts its brush down, and goes on from there with the next send.
    private func paintOnDevice(_ endpoint: ImageGenEndpoint, _ token: UUID) async {
        var goesOn = true
        while true {
            let next = locked { state -> ImageGenJob? in
                guard state.senders[endpoint.address]?.token == token else { return nil }
                let waiting =
                    goesOn && !Task.isCancelled
                    ? state.jobs.first { $0.endpoint.address == endpoint.address && $0.isOut } : nil
                if waiting == nil { state.senders[endpoint.address] = nil }
                return waiting
            }
            guard let next else { return }
            goesOn = await paintOnDevice(next)
        }
    }

    /// Paints one here, where a stop ends it between two strokes. False when it still waits: it was put
    /// back, to be painted once the app is in front again.
    private func paintOnDevice(_ job: ImageGenJob) async -> Bool {
        guard let engine = locked({ $0.deviceEngine }) else {
            fail(job, Localized.text("This device cannot paint on its own yet"))
            return true
        }
        let painting = locked { state -> Task<Void, Never>? in
            guard !state.resting, state.jobs.contains(where: { $0.id == job.id && $0.remoteID == job.remoteID })
            else { return nil }
            var loop = Loop()
            let task = Task.detached(priority: .userInitiated) { [weak self, token = loop.token] () -> Void in
                await self?.paint(job, with: engine, token)
            }
            loop.task = task
            state.collectors[job.id] = loop
            return task
        }
        await painting?.value
        return locked { state in !state.jobs.contains { $0.id == job.id && $0.isOut } }
    }

    private func paint(_ job: ImageGenJob, with engine: any DeviceImageEngine, _ token: UUID) async {
        let began = Date()
        change(job) {
            $0.phase = .painting
            $0.startedAt = began
            $0.progress = nil
        }
        do {
            let data = try await engine.paint(job) { progress in
                self.change(job) { $0.progress = progress }
            }
            land(job, data: data, item: nil, seconds: Date().timeIntervalSince(began))
        } catch let error as DeviceImageError {
            fail(job, error.sentence)
        } catch {
            guard locked({ $0.collectors[job.id]?.token == token }) else { return }
            change(job) {
                $0.phase = .sending
                $0.startedAt = nil
                $0.progress = nil
            }
        }
        locked { state in
            if state.collectors[job.id]?.token == token { state.collectors[job.id] = nil }
        }
    }

    /// Puts one job on its machine, waking it first when it is asleep, and hands it to the watcher.
    /// Whatever was sent and never answered is looked for before it is sent again, because the
    /// machine runs the same job twice when it is asked twice. A photo that did not get through is no
    /// longer said to be on its way: from there on it is the machine that is being waited for.
    private func send(_ job: ImageGenJob) async {
        let client = client(for: job.endpoint)
        let began = Date()
        var tries = 0
        var held = job
        while !Task.isCancelled, let now = self.job(job.id), now.remoteID == job.remoteID,
            now.phase == .sending
        {
            held = now
            do {
                if held.attempted, try await isThere(held, client) {
                    confirm(held, as: held.remoteID)
                    return
                }
                let verdict = await readiness.verdict(for: job.endpoint.forgeEndpoint, force: tries > 0)
                if let blocker = verdict.image(job.ask.engine) {
                    return fail(held, blocker.sentence)
                }
                if let shut = verdict.cannotReach {
                    guard Date().timeIntervalSince(began) < tempo.refused else {
                        return fail(held, shut.sentence)
                    }
                    throw ImageGenClient.Silence()
                }
                if held.placed == nil {
                    guard let placed = try await place(held, client) else { return }
                    held = placed
                }
                let graph = ImageGenClient.graph(held.recipe, prefix: held.prefix)
                guard let marked = change(held, { $0.attempted = true }) else { return }
                held = marked
                let filed = try await client.queue(
                    graph, id: held.remoteID, clientID: held.clientID, readiness: readiness)
                if !confirm(held, as: filed) {
                    held.remoteID = filed
                    takeBack([held])
                }
                return
            } catch let failure as ImageGenFailure {
                if case .unreachable = failure {} else { return fail(held, failure.reason) }
            } catch {}
            guard !Task.isCancelled else { return }
            tries += 1
            change(held) { $0.progress = nil }
            guard Date().timeIntervalSince(began) < tempo.waking else {
                return fail(held, ImageGenJobWords.notAnswering(machine: job.endpoint.shortName))
            }
            await bell(job.endpoint.address + "|send").wait(min(8, tempo.silent * Double(tries)))
        }
        if held.attempted, self.job(job.id)?.remoteID != job.remoteID { takeBack([held]) }
    }

    /// Tells the machines that these are no longer wanted, each on its own, so one that is asleep does
    /// not keep another from hearing it.
    func takeBack(_ jobs: [ImageGenJob]) {
        guard !jobs.isEmpty else { return }
        let release = locked { $0.hold }?()
        Task.detached { [weak self] in
            await withTaskGroup(of: Void.self) { machines in
                for (machine, mine) in Dictionary(grouping: jobs, by: \.endpoint.address) {
                    machines.addTask {
                        await self?.withdraw(mine)
                        self?.bell(machine).ring()
                    }
                }
            }
            release?()
        }
    }

    /// Takes jobs off one machine, the last asked for first, so that none of them starts in place of
    /// the one just stopped. A machine that is waking reads a post nobody waited for as soon as it is
    /// up, so it is told until it has heard.
    private func withdraw(_ jobs: [ImageGenJob]) async {
        let began = Date()
        var left = jobs
        var tries = 0
        while let job = left.last {
            let hasHeard =
                job.endpoint.isCloud
                ? await letGo(job.remoteID) : await client(for: job.endpoint).cancel(job.remoteID)
            if hasHeard {
                left.removeLast()
                continue
            }
            tries += 1
            guard Date().timeIntervalSince(began) < tempo.waking else { return }
            let wait = min(8, tempo.silent * Double(tries))
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    /// Whether a job that may have been posted is on the machine after all: in its line, on file, or
    /// already a picture in its folder.
    private func isThere(_ job: ImageGenJob, _ client: ImageGenClient) async throws -> Bool {
        if try await client.line().place(of: job.remoteID) != .gone { return true }
        if try await client.ending(of: job.remoteID) != .unknown { return true }
        return try await client.holds(job.expectedItem)
    }

    private func place(_ job: ImageGenJob, _ client: ImageGenClient) async throws -> ImageGenJob? {
        var names: [String] = []
        for reference in job.ask.references {
            names.append(
                try await client.place(reference) {
                    self.change(job) { $0.progress = ImageGenProgress(stage: .sendingReference) }
                })
        }
        return change(job) {
            $0.placed = names
            $0.progress = nil
        }
    }

    /// The machine has it. False when it was taken back while the post was on its way, in which case
    /// the machine has to be told too.
    @discardableResult
    private func confirm(_ job: ImageGenJob, as filed: String) -> Bool {
        let taken = change(job) {
            $0.remoteID = filed
            $0.confirmed = true
            $0.phase = .waiting(ahead: 0)
            $0.progress = nil
        }
        guard taken != nil else { return false }
        watch(job.endpoint)
        bell(job.endpoint.address).ring()
        return true
    }

    /// Starts asking after what this machine has, unless that is already happening.
    func watch(_ endpoint: ImageGenEndpoint) {
        locked { state in
            guard !state.resting, state.lookouts[endpoint.address] == nil else { return }
            var loop = Loop()
            loop.task = Task.detached { [weak self, token = loop.token] in
                await self?.lookAfter(endpoint, token)
            }
            state.lookouts[endpoint.address] = loop
        }
    }

    private func lookAfter(_ endpoint: ImageGenEndpoint, _ token: UUID) async {
        let client = client(for: endpoint)
        let bell = bell(endpoint.address)
        var silences = 0
        while !Task.isCancelled {
            let jobs = locked { state -> [ImageGenJob] in
                guard state.lookouts[endpoint.address]?.token == token else { return [] }
                let jobs = state.jobs.filter {
                    $0.endpoint.address == endpoint.address && $0.confirmed && $0.isOut
                }
                if jobs.isEmpty { state.lookouts[endpoint.address] = nil }
                return jobs
            }
            guard !jobs.isEmpty else { return }
            do {
                let line = try await client.line()
                for job in jobs {
                    try await look(at: job, in: line, client)
                    change(job) { $0.silentSince = nil }
                }
                silences = 0
            } catch {
                guard !Task.isCancelled else { return }
                silences += 1
                noteSilence(about: jobs)
            }
            tune(endpoint)
            await bell.wait(pace(on: endpoint, silences: silences))
        }
    }

    private func noteSilence(about jobs: [ImageGenJob], now: Date = Date()) {
        for job in jobs {
            guard let silent = change(job, { $0.silentSince = $0.silentSince ?? now }),
                now.timeIntervalSince(silent.askedAt) > tempo.lifetime,
                now.timeIntervalSince(silent.silentSince ?? now) > tempo.waking
            else { continue }
            fail(silent, ImageGenJobWords.notAnswering(machine: job.endpoint.shortName))
        }
    }

    private func pace(on endpoint: ImageGenEndpoint, silences: Int) -> TimeInterval {
        guard silences == 0 else {
            return min(tempo.quiet, tempo.silent * pow(2, Double(min(silences, 8) - 1)))
        }
        let mine = locked { state in
            (
                jobs: state.jobs.filter { $0.endpoint.address == endpoint.address && $0.isOut },
                settled: state.settled, misses: state.misses
            )
        }
        if mine.jobs.contains(where: { mine.settled.contains($0.remoteID) || mine.misses[$0.id] != nil }) {
            return tempo.settled
        }
        let near = mine.jobs.contains { $0.isPainting || ($0.ahead ?? 9) <= 1 }
        return near ? tempo.near : tempo.far
    }

    /// Reads one job off what the machine just said. One that has left the line is over, and its
    /// ending is on file; one that is nowhere is looked for a few times more, because the line and
    /// the file are two questions, and then by the name its picture was going to have.
    private func look(
        at job: ImageGenJob, in line: ImageGenLine, _ client: ImageGenClient
    ) async throws {
        let machine = job.endpoint.shortName
        switch line.place(of: job.remoteID) {
        case .running:
            forgetMisses(of: job)
            change(job) {
                guard $0.phase != .collecting else { return }
                $0.phase = .painting
                $0.startedAt = $0.startedAt ?? Date()
            }
        case .waiting(let ahead):
            forgetMisses(of: job)
            change(job) { $0.phase = .waiting(ahead: ahead) }
        case .gone:
            guard locked({ $0.collectors[job.id] == nil }) else { return }
            switch try await client.ending(of: job.remoteID) {
            case .finished(let finish):
                collect(job, finish)
            case .failed(let reason):
                fail(job, reason)
            case .stopped:
                fail(job, ImageGenJobWords.stoppedThere(machine: machine))
            case .unknown:
                let misses = locked { state -> Int in
                    state.misses[job.id, default: 0] += 1
                    return state.misses[job.id] ?? 0
                }
                guard misses >= tempo.misses else { return }
                if try await client.holds(job.expectedItem) {
                    collect(job, ImageGenFinish(item: job.expectedItem, seconds: nil))
                } else {
                    fail(job, ImageGenJobWords.lost(machine: machine))
                }
            }
        }
    }

    private func forgetMisses(of job: ImageGenJob) {
        locked { $0.misses[job.id] = nil }
    }

    /// Brings one finished picture here, on its own, so a large one coming over a slow connection
    /// does not keep the others from being asked after.
    private func collect(_ job: ImageGenJob, _ finish: ImageGenFinish) {
        let held = change(job) {
            $0.phase = .collecting
            $0.progress = nil
        }
        guard held != nil else { return }
        hangUp(job.id)
        locked { state in
            guard !state.resting, state.collectors[job.id] == nil else { return }
            var loop = Loop()
            loop.task = Task.detached { [weak self, token = loop.token] in
                await self?.bring(job, finish)
                self?.locked { state in
                    if state.collectors[job.id]?.token == token { state.collectors[job.id] = nil }
                }
            }
            state.collectors[job.id] = loop
        }
    }

    /// Goes on asking for as long as the machine may only be out of reach. One that answers everything
    /// else and still has no picture to give after all the time a waking one gets has written an empty
    /// file or lost it, and nobody is left waiting for that.
    private func bring(_ job: ImageGenJob, _ finish: ImageGenFinish) async {
        let client = client(for: job.endpoint)
        var tries = 0
        var emptyHandedSince: Date?
        while !Task.isCancelled, let now = self.job(job.id), now.remoteID == job.remoteID, now.isOut {
            do {
                let data = try await client.fetch(finish.item)
                land(job, data: data, item: finish.item, seconds: finish.seconds)
                return
            } catch is ImageGenFailure {
                return fail(job, ImageGenJobWords.fileGone(machine: job.endpoint.shortName))
            } catch {
                tries += 1
                if tries == 2 { noteSilence(about: [job]) }
                emptyHandedSince = error is ImageGenClient.Silence ? emptyHandedSince ?? Date() : nil
                if let since = emptyHandedSince, Date().timeIntervalSince(since) > tempo.waking,
                    (try? await client.line()) != nil
                {
                    return fail(job, ImageGenJobWords.fileGone(machine: job.endpoint.shortName))
                }
                let wait = min(tempo.quiet, tempo.silent * Double(tries))
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }
}

/// The sockets, which only ever make the wait better to look at.
extension ImageGenQueue {
    /// Holds a socket for the job being painted and the one that follows it, and for no other: each
    /// is a connection of its own, and one for every picture of a long line is a dozen kept open to
    /// hear nothing.
    func tune(_ endpoint: ImageGenEndpoint) {
        let mine = locked { state in
            state.jobs.filter {
                $0.endpoint.address == endpoint.address && $0.confirmed && $0.isOut
                    && $0.phase != .collecting && ($0.phase == .painting || ($0.ahead ?? 9) <= 1)
            }.prefix(2)
        }
        for job in mine { pickUp(job) }
    }

    private func pickUp(_ job: ImageGenJob) {
        guard let url = job.endpoint.socketURL(clientID: job.clientID) else { return }
        locked { state in
            guard !state.resting, !state.settled.contains(job.remoteID),
                state.jobs.contains(where: { $0.id == job.id && $0.remoteID == job.remoteID && $0.isOut }),
                state.sockets[job.id]?.remoteID != job.remoteID
            else { return }
            let stale = state.sockets[job.id]
            let task = ImageGenClient.renders.webSocketTask(with: url)
            let reader = Task.detached { [weak self] in
                await self?.read(task, for: job)
                self?.drop(task, of: job.id)
            }
            state.sockets[job.id] = Socket(remoteID: job.remoteID, task: task, reader: reader)
            stale?.task.cancel(with: .goingAway, reason: nil)
            task.resume()
        }
    }

    func hangUp(_ id: String) {
        let socket = locked { $0.sockets.removeValue(forKey: id) }
        socket?.task.cancel(with: .goingAway, reason: nil)
    }

    private func drop(_ task: URLSessionWebSocketTask, of id: String) {
        locked { state in
            if state.sockets[id]?.task === task { state.sockets[id] = nil }
        }
        task.cancel(with: .goingAway, reason: nil)
    }

    /// Reads frames until the run is over or the socket is. The node's class gives the wait its
    /// words, the sampler's step its count, and a binary frame is the sketch of the picture so far.
    /// Nothing here decides an outcome: it says when to go and look.
    private func read(_ socket: URLSessionWebSocketTask, for job: ImageGenJob) async {
        let bell = bell(job.endpoint.address)
        let classes = ImageGenClient.graph(job.recipe).compactMapValues {
            ($0 as? [String: Any])?["class_type"] as? String
        }
        var sketches = ImageGenPreviewAssembler()
        var remaining: Int?
        while !Task.isCancelled {
            guard let message = try? await socket.receive() else { return }
            let event: ForgeEvent
            switch message {
            case .string(let text):
                event = ForgeEvent.read(text)
            case .data(let bytes):
                if let frame = sketches.feed(bytes) { sketched(frame, for: job) }
                continue
            @unknown default:
                continue
            }
            if case .status(let left) = event {
                if left != remaining, remaining != nil { bell.ring() }
                remaining = left
                continue
            }
            guard event.promptID == job.remoteID else { continue }
            if event.isTerminal {
                locked { _ = $0.settled.insert(job.remoteID) }
                bell.ring()
                return
            }
            change(job) { $0.hear(event, classes: classes) }
        }
    }

    private func sketched(_ frame: ImageGenPreviewFrame, for job: ImageGenJob) {
        locked { state in
            guard
                let held = state.jobs.first(where: {
                    $0.id == job.id && $0.remoteID == job.remoteID
                }), held.phase == .painting
            else { return }
            post(.sketched(held, frame), in: state)
        }
    }
}

extension ImageGenJob {
    /// One frame about this job, folded into what is known of it.
    mutating func hear(_ event: ForgeEvent, classes: [String: String]) {
        guard isOut, phase != .collecting else { return }
        var now = progress ?? ImageGenProgress(stage: .loading)
        func enter(_ node: String) {
            guard let type = classes[node], let stage = ImageGenProgress.stage(forNodeClass: type),
                stage != now.stage
            else { return }
            now.step = nil
            now.steps = nil
            now.stage = stage
        }
        switch event {
        case .started:
            now = ImageGenProgress(stage: .loading)
        case .progressed(_, let census):
            now.fraction = census.fraction
            if let running = census.running { enter(running) }
        case .executing(_, let node):
            enter(node)
        case .sampling(_, _, let step, let steps):
            now.stage = .painting
            now.step = step
            now.steps = steps
        default:
            return
        }
        phase = .painting
        startedAt = startedAt ?? Date()
        progress = now
    }
}
