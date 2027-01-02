import CodingAgentKit
import Foundation

/// Finds the computer that can make pictures and sets it up on one press.
///
/// It asks every server of the person's at once what its machine has, settles on the best and, from
/// then on, follows that machine's install through the `SetupDesk` every checklist shares, so the same
/// job seen from the server's screen is the same job. The download is the machine's: a phone that is
/// put away, or a window that is closed, comes back to wherever it has got to.
public actor FirstPictureDesk {
    public static let interval: TimeInterval = 8

    private let setups: SetupDesk
    private let homes: PictureServers
    private let wire: PictureServerWire
    private let interval: TimeInterval
    private let feed = VoiceFeed<FirstPicture>(replay: true, depth: 4)
    private var candidates: [PictureCandidate] = []
    private var chosenID: String?
    private var snapshot: SetupSnapshot?
    private var followed: SetupTarget?
    private var follower: Task<Void, Never>?
    private var surveyor: Task<Void, Never>?
    private var watchers = 0
    private var last: FirstPicture?
    /// A press is on its way to the machine, and nothing heard until it answers takes its face back.
    private var isBeginning = false

    public init(
        setups: SetupDesk, homes: PictureServers = .shared, http: any SetupHTTPFetching = URLSessionSetupHTTP(),
        interval: TimeInterval = FirstPictureDesk.interval
    ) {
        self.setups = setups
        self.homes = homes
        self.interval = interval
        wire = PictureServerWire(http: http)
    }

    /// Hands a surface the face to draw, now and at every change, until `lifetime` ends. It arrives on a
    /// thread of its own; a toolkit hops to its own before drawing.
    public nonisolated func follow(lifetime: PaneLifetime, deliver: @escaping @Sendable (FirstPicture) -> Void) {
        let stream = feed.subscribe()
        let task = Task { [weak self] in
            await self?.watch()
            for await face in stream { deliver(face) }
            await self?.unwatch()
        }
        lifetime.add { task.cancel() }
    }

    public func act(_ act: FirstPicture.Act) async {
        switch act {
        case .setUp:
            guard !isBeginning, let home = chosen?.home, let target = target(of: chosen) else { return }
            isBeginning = true
            say(.begun(on: home.name, home: home.id))
            follow(target)
            snapshot?.failed = nil
            let begun = await setups.start(fix: PictureOffer.checkID, for: target)
            isBeginning = false
            if begun.job == nil, begun.failed == nil { return say(.unbegun(on: home.name)) }
            snapshot = begun
            publish()
        case .lookAgain: await survey(afresh: true)
        case .addServer, .openServer, .cloud, .device, .setUpDevice, .removeDevice, .computer: break
        }
    }

    public func choose(_ id: String) {
        guard candidates.contains(where: { $0.home.id == id }) else { return }
        chosenID = id
        publish()
    }

    public func stop() async {
        guard let followed else { return }
        await setups.cancel(followed)
        await survey(afresh: false)
    }

    private var chosen: PictureCandidate? {
        if let chosenID, let held = candidates.first(where: { $0.home.id == chosenID }), held.offer?.state == .open { return held }
        return PictureCandidate.best(of: candidates)
    }

    private func watch() {
        watchers += 1
        guard surveyor == nil else { return }
        if last == nil { say(.looking) }
        surveyor = Task { [weak self, interval] in
            while !Task.isCancelled {
                await self?.survey(afresh: false)
                do { try await Task.sleep(for: .seconds(interval)) } catch { return }
            }
        }
    }

    private func unwatch() async {
        watchers -= 1
        guard watchers == 0 else { return }
        surveyor?.cancel()
        surveyor = nil
        let ending = follower
        follower = nil
        followed = nil
        ending?.cancel()
    }

    private func survey(afresh: Bool) async {
        if afresh { say(.looking) }
        let all = await homes.all()
        let wire = self.wire
        let found = await withTaskGroup(of: (Int, PictureCandidate).self) { group in
            for (index, home) in all.enumerated() {
                group.addTask { (index, PictureCandidate(home: home, answer: await wire.report(of: home))) }
            }
            var answers: [(Int, PictureCandidate)] = []
            for await answer in group { answers.append(answer) }
            return answers.sorted { $0.0 < $1.0 }.map(\.1)
        }
        guard !Task.isCancelled else { return }
        candidates = found
        if let best = chosen, let offer = best.offer, offer.state == .working, let target = target(of: best) { follow(target) }
        publish()
    }

    private func target(of candidate: PictureCandidate?) -> SetupTarget? {
        guard let candidate, let offer = candidate.offer else { return nil }
        return .media(ForgeEndpoint(host: candidate.home.host, port: offer.port))
    }

    private func follow(_ target: SetupTarget) {
        guard followed != target else { return }
        follower?.cancel()
        followed = target
        snapshot = nil
        let stream = setups.changes()
        follower = Task { [weak self, setups] in
            await setups.watch(target)
            for await change in stream where change.target == target {
                guard !Task.isCancelled else { break }
                await self?.heard(change.snapshot)
            }
            await setups.unwatch(target)
        }
    }

    private func heard(_ next: SetupSnapshot) async {
        guard next.target == followed else { return }
        let ended = snapshot?.job != nil && next.job?.state.isSettled != false
        snapshot = next
        publish()
        if ended { await survey(afresh: false) }
    }

    private func publish() {
        guard !isBeginning else { return }
        let best = chosen
        let own = target(of: best) == followed ? snapshot : nil
        say(FirstPicture.reading(best, among: candidates, snapshot: own))
    }

    private func say(_ face: FirstPicture) {
        guard face != last else { return }
        last = face
        feed.yield(face)
    }
}
