import Foundation
import MidgarCore
import TailscodeCore

/// Another painter for one picture, as a row or a button offers it.
struct StudioOtherPainter: Equatable {
    let source: PaintSource
    let title: String
    /// What it takes of what is counted, where it is counted.
    var detail: String?

    var symbol: String { source.symbol }
}

/// What there is to do when more than one can paint. Every one of these is one press for one picture: who
/// paints the next one stays as it was chosen.
extension ImageStudio {
    /// Whether a computer of one's own is known not to answer.
    var isMachineAway: Bool { hasMachine && sighting?.reachable == false }

    /// Who would paint what the brief says, if all of them were asked. The device is left out where the brief
    /// starts from more than it can hold.
    private var each: [PaintSource] {
        hand.ready.filter { $0 != .device || slot.references.count <= DeviceImageGen.referenceLimit }
    }

    /// Whether one press can have several paint. It needs somebody who may have those at home do so.
    var offersEach: Bool { each.count > 1 && !SteerGate.showsLock }

    /// Who paints on such a press, and what it takes.
    var eachDetail: String {
        let hand = self.hand
        let cost = CloudWords.uses(CloudDesk.shared.takes(sizeBeside), of: CloudDesk.shared.left)
        return PaintWords.oneFromEachDetail(
            each.map(hand.name), cost: each.contains(.cloud) ? cost : nil)
    }

    /// The size the cloud paints at beside the others: the one chosen for it, else the one a first picture has.
    private var sizeBeside: CloudSize {
        slot.paintsInCloud ? slot.cloud ?? CloudDesk.shared.firstSize : CloudDesk.shared.firstSize
    }

    /// Asks everybody for what the brief says, each in its own shape and with its own limits. The cloud is asked
    /// first, because only it can stand in the way: whatever it wants to know leaves the words in the box and the
    /// others unasked.
    func submitToEach(prompt words: String) {
        let sources = each
        guard desk.ask(words).hasWords, sources.count > 1 else { return }
        let seeds = desk.seeds(1)
        let asks = Dictionary(uniqueKeysWithValues: sources.map { ($0, brief(words, for: $0)) })
        let atHome = sources.filter { $0 != .cloud }
        guard let cloud = asks[.cloud] else {
            for source in atHome { asks[source].map { send($0, seeds: seeds, fromBrief: source == atHome.first) } }
            return
        }
        sendToCloud(cloud, seeds: seeds, fromBrief: true) { [weak self] in
            for source in atHome { asks[source].map { self?.send($0, seeds: seeds) } }
        }
    }

    /// What the brief asks of one of them, with the decisions that one has.
    private func brief(_ words: String, for source: PaintSource) -> ImageGenAsk {
        var desk = self.desk
        switch source {
        case .machine: desk.slot.setEngine(desk.slot.engine)
        case .device: desk.slot.setDevice()
        case .cloud:
            if !desk.slot.paintsInCloud { desk.slot.setEngine(desk.slot.engine) }
            return desk.ask(words).inCloud(sizeBeside)
        }
        let ask = desk.ask(words)
        return source == .machine ? onMachine(ask) : ask
    }

    /// Another painter's picture of the same words, or the one this was finished from, where there is one.
    func pair(of exhibit: ImageGenExhibit) -> ImageGenExhibit? {
        let own = ownPictures + desk.slot.pictures.filter(\.isOnlyHere)
        guard !own.isEmpty else { return nil }
        let side = CloudPair.Side(exhibit, ask: desk.ask(behind: exhibit, facts: facts(of: exhibit)))
        let here = own.map { CloudPair.Side(.made($0), ask: $0.ask) }
        guard exhibit.isOnlyHere else { return CloudPair.other(of: side, on: here) }
        let words = side.ask?.prompt
        let theirs = entries.compactMap(\.exhibit).filter { !$0.isOnlyHere }.map { home in
            let isLikely = side.ask?.isFinishing != true && caption(of: home).words == words
            return CloudPair.Side(home, ask: isLikely ? desk.ask(behind: home, facts: facts(of: home)) : nil)
        }
        return CloudPair.other(of: side, on: here + theirs)
    }

    /// What a press that goes to the other picture shows.
    func compareHint(_ other: ImageGenExhibit) -> String {
        CloudWords.compareHint(other, painter: hand.name(of: other.source))
    }

    /// The sizes a picture can be finished at in the cloud. Empty where it cannot be: there is no cloud, or nobody
    /// knows what the picture is of.
    func finishes(of exhibit: ImageGenExhibit) -> [CloudCatalog.Size] {
        guard offersCloud, hasWords(exhibit), let model = CloudDesk.shared.model else { return [] }
        return model.finishes(exhibit.cloud)
    }

    /// What finishing at a size takes.
    func finishLine(_ size: CloudCatalog.Size) -> String {
        CloudWords.sizeLine(size, uses: CloudDesk.shared.takes(size.size))
    }

    /// Has the cloud make this very picture again, larger and cleaner.
    func finish(_ exhibit: ImageGenExhibit, at size: CloudSize) {
        let picture = exhibit.reference(localPath: localPath(of: exhibit))
        withAsk(behind: exhibit) { [weak self] ask in self?.again(ask.finishing(picture, at: size)) }
    }

    /// The same words by everybody else who can paint them.
    func otherPainters(for exhibit: ImageGenExhibit) -> [StudioOtherPainter] {
        guard hasWords(exhibit) else { return [] }
        let hand = self.hand
        let fitsDevice = desk.ask(behind: exhibit, facts: facts(of: exhibit))?.fitsDevice != false
        return hand.ready.filter { $0 != exhibit.source && ($0 != .device || fitsDevice) }.map { source in
            StudioOtherPainter(
                source: source,
                title: source == .cloud
                    ? CloudWords.sameWords(uses: CloudDesk.shared.takes(CloudDesk.shared.firstSize))
                    : CloudWords.sameWords(on: hand.name(of: source)))
        }
    }

    func paint(_ exhibit: ImageGenExhibit, by source: PaintSource) {
        withAsk(behind: exhibit) { [weak self] ask in
            guard let self else { return }
            self.again(source == .cloud ? ask.inCloud(CloudDesk.shared.firstSize) : self.ask(ask, of: source))
        }
    }

    /// Everybody else a picture that is not here yet can be given to. Only one nobody is painting is offered: it
    /// waits its turn, or did not come. One the cloud has is given up only where the cloud will not have it now.
    func others(for job: ImageGenJob) -> [StudioOtherPainter] {
        let source = job.ask.source
        let isFree =
            source == .cloud
            ? job.refusal.map { acts(for: $0, of: job.ask).contains(.onMachine) } ?? job.isPostponed()
            : !job.isPainting && job.phase != .collecting && !job.lacksRoomHere
        return isFree ? others(for: job.ask) : []
    }

    /// Everybody but the one it was asked of who could paint it.
    func others(for ask: ImageGenAsk) -> [StudioOtherPainter] {
        let hand = self.hand
        return hand.ready.filter { $0 != ask.source && ($0 != .device || ask.fitsDevice) }.map { other in
            guard other == .cloud else {
                return StudioOtherPainter(source: other, title: PaintWords.instead(on: hand.name(of: other)))
            }
            let uses = CloudDesk.shared.takes(CloudDesk.shared.firstSize)
            return StudioOtherPainter(
                source: other, title: CloudWords.thisOne,
                detail: CloudWords.thisOneDetail(uses, left: CloudDesk.shared.left))
        }
    }

    /// Has another of them paint what stands on the stage as trouble: a press the computer could not take, or a
    /// picture that did not come.
    func paintTrouble(by source: PaintSource) {
        guard desk.refusal != nil, let refused else {
            desk.watched.map { move($0, to: source) }
            return
        }
        guard source != .cloud else {
            return sendToCloud(
                refused.ask.inCloud(CloudDesk.shared.firstSize), seeds: refused.seeds, fromBrief: true)
        }
        send(ask(refused.ask, of: source), seeds: refused.seeds, fromBrief: true)
    }
}
