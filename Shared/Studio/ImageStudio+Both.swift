import Foundation
import MidgarCore
import TailscodeCore

/// What there is to do when both a computer and the cloud can paint. Every one of these is one press for one
/// picture: which of the two paints the next one stays as it was chosen.
extension ImageStudio {
    /// Whether a computer of one's own is known not to answer.
    var isMachineAway: Bool { hasMachine && sighting?.reachable == false }

    /// Whether one press can have both paint. It needs a computer that would really paint it, and somebody who may
    /// have it do so.
    var offersBoth: Bool {
        offersCloud && CloudDesk.shared.model != nil && hasMachine && !isMachineAway && !SteerGate.showsLock
    }

    /// What such a press takes, and who paints.
    var bothDetail: String {
        CloudWords.oneFromEachDetail(
            machine: endpoint.shortName, uses: CloudDesk.shared.takes(sizeBeside), left: CloudDesk.shared.left)
    }

    /// The size the cloud paints at beside the computer: the one chosen for it, else the one a first picture has.
    private var sizeBeside: CloudSize { slot.paintsInCloud ? slot.cloud ?? CloudDesk.shared.firstSize : CloudDesk.shared.firstSize }

    /// Asks both for what the brief says. The cloud is asked first, because only it can stand in the way: whatever
    /// it wants to know leaves the words in the box and the computer unasked.
    func submitToBoth(prompt words: String) {
        let ask = desk.ask(words)
        guard ask.hasWords, offersBoth else { return }
        let seeds = desk.seeds(1)
        sendToCloud(ask.inCloud(sizeBeside), seeds: seeds, fromBrief: true) { [weak self] in
            guard let self else { return }
            self.send(self.onMachine(ask), seeds: seeds)
        }
    }

    /// The other half of the pair the picture on the stage belongs to, where there is one.
    func pair(of exhibit: ImageGenExhibit) -> ImageGenExhibit? {
        let clouds = cloudPictures + desk.slot.pictures.filter { $0.cloud != nil }
        guard !clouds.isEmpty else { return nil }
        let side = CloudPair.Side(exhibit, ask: desk.ask(behind: exhibit, facts: facts(of: exhibit)))
        let finished = clouds.map { CloudPair.Side(.made($0), ask: $0.ask) }
        guard exhibit.cloud != nil else { return CloudPair.other(of: side, on: finished) }
        let words = side.ask?.prompt
        let drafts = entries.compactMap(\.exhibit).filter { $0.cloud == nil }.map { home in
            let isLikely = side.ask?.isFinishing != true && caption(of: home).words == words
            return CloudPair.Side(home, ask: isLikely ? desk.ask(behind: home, facts: facts(of: home)) : nil)
        }
        return CloudPair.other(of: side, on: finished + drafts)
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

    /// The same words by the other painter, as a row says it. Nil where there is no other.
    func otherPainterTitle(for exhibit: ImageGenExhibit) -> String? {
        guard hasWords(exhibit) else { return nil }
        if exhibit.cloud != nil {
            return hasMachine && !isMachineAway ? CloudWords.sameWords(on: endpoint.shortName) : nil
        }
        guard offersCloud, CloudDesk.shared.model != nil else { return nil }
        return CloudWords.sameWords(uses: CloudDesk.shared.takes(CloudDesk.shared.firstSize))
    }

    func paintOnTheOther(_ exhibit: ImageGenExhibit) {
        let goesHome = exhibit.cloud != nil
        withAsk(behind: exhibit) { [weak self] ask in
            guard let self else { return }
            self.again(goesHome ? self.onMachine(ask) : ask.inCloud(CloudDesk.shared.firstSize))
        }
    }

    /// What moving a picture that is not here yet to the other painter is called. Only one nobody is painting is
    /// offered: it waits its turn, or did not come.
    func moveTitle(for job: ImageGenJob) -> (title: String, detail: String?)? {
        if job.endpoint.isCloud {
            let isAllowed = job.refusal.map { acts(for: $0, of: job.ask).contains(.onMachine) } ?? job.isPostponed()
            return isAllowed ? (CloudAct.onMachine.title(machine: endpoint.shortName), nil) : nil
        }
        guard offersCloud, CloudDesk.shared.model != nil, !job.isPainting, job.phase != .collecting,
            !job.lacksRoomHere
        else { return nil }
        let uses = CloudDesk.shared.takes(CloudDesk.shared.firstSize)
        return (CloudWords.thisOne, CloudWords.thisOneDetail(uses, left: CloudDesk.shared.left))
    }

    func moveToOther(_ job: ImageGenJob) { job.endpoint.isCloud ? moveToMachine(job) : paintInCloud(job) }

    /// Has the cloud paint what stands on the stage as trouble: a press the computer could not take, or a picture it
    /// did not make.
    func paintTroubleInCloud() {
        guard desk.refusal != nil, let refused else { return desk.watched.map(paintInCloud) ?? () }
        sendToCloud(refused.ask.inCloud(CloudDesk.shared.firstSize), seeds: refused.seeds, fromBrief: true)
    }
}
