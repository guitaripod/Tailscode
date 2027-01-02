import Foundation
import MidgarCore
import TailscodeCore

/// What only a screen can do about a cloud picture, asked of whichever one shows the studio.
enum CloudStep {
    /// Show what leaves the network, and go on once the person agrees.
    case consent(then: @MainActor () -> Void)
    /// Show what is left and what more costs, and go on once there is enough. `free` has the same picture painted in
    /// Max for nothing, where that one is still to be had, and `home` has it painted at home, where something can.
    case more(needs: Int, free: (@MainActor () -> Void)?, home: CloudWayHome?, then: @MainActor () -> Void)
    /// Put the words back in the box, with the pen in it.
    case words(ImageGenAsk)
    case mistake(ImageGenAsk, CloudRefusal)
    case look
    /// Show the page behind one of those who paint, from the list of them.
    case page(PaintMenu.Act)
}

/// The person's own computer, or the device itself, in the place of a cloud picture there is not enough left for.
struct CloudWayHome {
    /// What it is called in a sentence.
    let name: String
    let go: @MainActor () -> Void
}

/// What could not be sent, for the remedy that sends it after all.
struct StudioRefused {
    var ask: ImageGenAsk
    let seeds: [UInt64]
    /// Why, where it was the cloud that would not have it.
    var cloud: CloudRefusal?
}

/// Where the next picture is painted, and what stands about it on the screen.
extension ImageStudio {
    /// Whether there is a computer to paint with at all, whether or not the next picture is painted there.
    var hasMachine: Bool { isStaged ? stagesMachine : hasNamedMachine || door.isOpen }

    /// Whether this device has anything to paint pictures with, asked without waking the shared studio.
    static var paints: Bool {
        ImageGenDoor.current().isOpen || deviceStanding == .ready || (CloudDesk.shared.isOffered && ImageGenStore.cloud() != nil)
    }

    /// What the shelf is called: the computer's, or simply theirs where there is none.
    var shelfTitle: String {
        hasMachine && !holdsOwn ? ImageGenLibraryWords.heading(machine: library.machine) : CloudWords.shelfTitle
    }

    /// Whether a picture on the shelf is one no computer has.
    private var holdsOwn: Bool { !ownPictures.isEmpty || slot.pictures.contains(where: \.isOnlyHere) }

    /// Who painted a picture, where the shelf has others beside it that somebody else did. The computer's own wear
    /// nothing: where there is a computer, most are its.
    func mark(of exhibit: ImageGenExhibit) -> PaintSource? {
        exhibit.isOnlyHere && (hasMachine || ownSources.count > 1) ? exhibit.source : nil
    }

    /// Whether the cloud may be chosen here.
    var offersCloud: Bool { CloudDesk.shared.isOffered }

    /// Where the next picture is made.
    var painter: ImageGenEndpoint { door(of: slot.source) }

    /// Where one of them is asked.
    func door(of source: PaintSource) -> ImageGenEndpoint {
        switch source {
        case .machine: return endpoint
        case .device: return DeviceImageGen.endpoint
        case .cloud: return .cloud
        }
    }

    /// What an empty studio says under its title.
    var emptyBody: String {
        switch slot.source {
        case .machine: return ImageGenWords.emptyBody
        case .device: return PaintWords.deviceEmptyBody
        case .cloud: return CloudWords.emptyBody
        }
    }

    /// The one pill in the studio's bar: the computer, the device, or what is left while the cloud paints.
    var reading: StudioMachineReading? {
        switch slot.source {
        case .machine: return StudioMachineReading.image(door)
        case .device: return .device
        case .cloud: return CloudDesk.shared.reading
        }
    }

    /// What the next press counts as, or nil where nothing is counted.
    func cost(count: Int = 1) -> (uses: Int, left: Int?)? {
        guard slot.paintsInCloud, let size = slot.cloud else { return nil }
        return (CloudDesk.shared.takes(size, count: max(1, count)), CloudDesk.shared.standing?.left)
    }

    /// Whether sending is anybody's to refuse for want of Pro. The cloud's pictures are counted instead.
    var isGated: Bool { !slot.paintsInCloud }

    /// The reason nothing was sent, where it was the cloud's.
    var cloudRefusal: CloudRefusal? { desk.refusal == nil ? nil : refused?.cloud }

    /// Chooses the cloud for the next picture and those after it, at the size a first one has where none is named.
    func choose(cloud asked: CloudSize?) {
        guard let model = CloudDesk.shared.model else { return }
        let size = asked ?? CloudDesk.shared.firstSize
        revise {
            $0.slot.setCloud(size, model: model)
            $0.forgetRefusal()
        }
        rememberChoices()
        CloudDesk.shared.look()
    }

    /// Takes in what the cloud can do now. A studio left on it while it is gone paints at home, and goes back to it
    /// when it returns.
    func followCloud() {
        guard !isStaged else { return changed() }
        let model = CloudDesk.shared.model
        revise { desk in
            desk.slot.cloudModel = model
            if let model, let size = desk.slot.cloud { desk.slot.setCloud(size, model: model) }
        }
        followDevice()
    }

    /// Every studio hears of the cloud through this one ear.
    static let hearsCloud: Void = {
        NotificationCenter.default.addObserver(forName: CloudDesk.didChange, object: nil, queue: .main) { _ in
            MainThread.call { for studio in ImageStudio.everyone { studio.followCloud() } }
        }
    }()
}

/// Having the cloud paint.
extension ImageStudio {
    /// Has the cloud paint it, once it may: the person agreed, has enough left and Cloud is open. Whatever
    /// stands in the way leaves the words where they are.
    ///
    /// It never asks `SteerGate`: a cloud picture is not steering, needs no Pro and spends no day of the week.
    ///
    /// - Parameter then: what else the press was for, once this is on its way.
    func sendToCloud(
        _ ask: ImageGenAsk, seeds: [UInt64], fromBrief: Bool, then: (@MainActor () -> Void)? = nil
    ) {
        if let refusal = Self.beyondReach(ask) { return turnDown(ask, seeds, refusal) }
        let home = wayHome(for: ask) { [weak self] ask in self?.send(ask, seeds: seeds, fromBrief: fromBrief) }
        whenAllowed(ask, count: seeds.count, home: home) { [weak self] ask in
            let wasFree = ask.cloud == .max && CloudDesk.shared.maxIsFree
            self?.join(ask, seeds: seeds, on: .cloud, fromBrief: fromBrief)
            if wasFree { self?.stepBackFromMax() }
            then?()
        } otherwise: { [weak self] refusal in
            self?.turnDown(ask, seeds, refusal)
        }
    }

    /// The computer or the device instead, for a picture either could make as well. One the cloud was to finish is
    /// there already.
    private func wayHome(
        for ask: ImageGenAsk, _ go: @escaping @MainActor (ImageGenAsk) -> Void
    ) -> CloudWayHome? {
        let hand = self.hand
        guard let source = hand.home(for: ask), hand.ready.contains(source) else { return nil }
        return CloudWayHome(name: hand.name(of: source)) { [weak self] in (self?.ask(ask, of: source)).map(go) }
    }

    /// Puts the brief back to an ordinary size once the free picture in Max is on its way, so that nobody spends
    /// five on the next one without having chosen to.
    private func stepBackFromMax() {
        guard slot.cloud == .max else { return }
        choose(cloud: .oneK)
    }

    /// More than the cloud reads, which is said before anything leaves.
    private static func beyondReach(_ ask: ImageGenAsk) -> CloudRefusal? {
        let most = min(CloudLimits.pictures, CloudDesk.shared.model?.references ?? CloudLimits.pictures)
        guard ask.cloudWords.count > CloudLimits.characters || ask.references.count > most else { return nil }
        return CloudRefusal(.tooMuch)
    }

    private func turnDown(_ ask: ImageGenAsk, _ seeds: [UInt64], _ refusal: CloudRefusal) {
        MidgarLog.info("studio: Cloud has not been asked: \(refusal.kind.rawValue)", category: .ui)
        refused = StudioRefused(ask: ask, seeds: seeds, cloud: refusal)
        StudioPlatform.feel(.warning)
        revise { $0.refuse(refusal.title) }
    }

    /// Goes on with a picture once the cloud may have it, with every picture it starts from on this device.
    ///
    /// One press at a time: a second one while the first is still being answered is the same press.
    ///
    /// - Parameters:
    ///   - mayBeFree: whether it can be painted in Max for nothing instead, which one that was asked for by its name
    ///     before cannot.
    ///   - home: who paints it at home instead, where too few are left.
    private func whenAllowed(
        _ ask: ImageGenAsk, count: Int, mayBeFree: Bool = true, home: CloudWayHome? = nil,
        _ go: @escaping @MainActor (ImageGenAsk) -> Void,
        otherwise: @escaping @MainActor (CloudRefusal) -> Void
    ) {
        guard asking == nil, let size = ask.cloud else { return }
        let needs = CloudDesk.shared.takes(size, count: max(1, count))
        let again: @MainActor () -> Void = { [weak self] in
            self?.whenAllowed(ask, count: count, mayBeFree: mayBeFree, home: home, go, otherwise: otherwise)
        }
        asking = Task { [weak self] in
            let answer = await CloudDesk.shared.answer(for: needs)
            var ready: ImageGenAsk?
            if answer == .paint { ready = await self?.withFiles(ask) }
            guard let self, !Task.isCancelled else { return }
            self.asking = nil
            self.changed()
            switch answer {
            case .paint: ready.map(go) ?? otherwise(CloudRefusal(.source))
            case .ask: self.take(.consent(then: again), or: CloudRefusal(.consent), otherwise)
            case .short(let needs, let left):
                let free = mayBeFree ? self.freeWay(ask, count: count, go, otherwise: otherwise) : nil
                self.take(
                    .more(needs: needs, free: free, home: home, then: again), or: CloudRefusal(.short, left: left),
                    otherwise)
            case .refuse(let refusal): otherwise(refusal)
            }
        }
        changed()
    }

    /// The same picture in Max for nothing, for one that there is nothing else to paint with. Nil where that one is
    /// spent or out, and for several, because it is one.
    private func freeWay(
        _ ask: ImageGenAsk, count: Int, _ go: @escaping @MainActor (ImageGenAsk) -> Void,
        otherwise: @escaping @MainActor (CloudRefusal) -> Void
    ) -> (@MainActor () -> Void)? {
        guard CloudDesk.shared.maxIsFree, ask.cloud != .max, count <= 1 else { return nil }
        return { [weak self] in self?.whenAllowed(ask.inCloud(.max), count: 1, go, otherwise: otherwise) }
    }

    /// Hands a step to the screen that shows this studio. With none the picture is refused, in words.
    private func take(
        _ step: CloudStep, or refusal: CloudRefusal, _ otherwise: @MainActor (CloudRefusal) -> Void
    ) {
        guard stepHandler?(step) != true else { return }
        otherwise(refusal)
    }

    /// The same picture with a file on this device for everything it starts from, which is all the cloud and the
    /// device's own painter can be handed. What only the computer has is brought first. Nil when one of them could
    /// not be had.
    func withFiles(_ ask: ImageGenAsk) async -> ImageGenAsk? {
        var ready = ask
        for (index, reference) in ask.references.enumerated() {
            if Self.isHere(reference) { continue }
            guard let item = reference.kept, case .success = await library.bring(item),
                let brought = library.originalPath(of: item)
            else { return nil }
            ready.references[index] = ImageGenReference(path: brought, kept: reference.kept)
        }
        return ready
    }

    /// Whether a picture to start from has a file on this device.
    static func isHere(_ reference: ImageGenReference) -> Bool {
        let path = ImageGenFiles.current(reference.path)
        return !path.isEmpty && FileManager.default.fileExists(atPath: path)
    }

    /// Has a picture the computer could not make painted in the cloud, this one and no other: the next goes to
    /// the computer again.
    func paintInCloud(_ job: ImageGenJob) {
        let ask = job.ask.inCloud(CloudDesk.shared.firstSize)
        if let refusal = Self.beyondReach(ask) { return say(refusal.title) }
        whenAllowed(ask, count: 1) { [weak self] ask in
            self?.revise { $0.watch(job.id) }
            ImageGenQueue.shared.move(job.id, to: .cloud, as: ask)
        } otherwise: { [weak self] refusal in
            self?.say(refusal.title)
        }
    }

    /// Asks the cloud again for one it did not make.
    func retryInCloud(_ job: ImageGenJob) {
        let home = wayHome(for: job.ask) { [weak self] ask in self?.move(job, to: ask.source) }
        whenAllowed(job.ask, count: 1, mayBeFree: false, home: home) { [weak self] _ in
            self?.revise { $0.watch(job.id) }
            ImageGenQueue.shared.retry(job.id)
        } otherwise: { [weak self] refusal in
            self?.say(refusal.title)
        }
    }

    /// The same picture as the computer would paint it, by an engine it has.
    func onMachine(_ ask: ImageGenAsk) -> ImageGenAsk {
        var ask = ask.onMachine
        if let seen = sighting, seen.reachable, !seen.available(ask.engine), let ready = seen.readyEngines.first {
            ask.engine = ready
        }
        return ask
    }
}

/// What can be done about one the cloud did not make, whether it was asked and refused or never sent.
extension ImageStudio {
    func take(_ act: CloudAct) {
        let job = desk.watched
        let held = job == nil ? refused : nil
        guard let ask = job?.ask ?? held?.ask, let refusal = job?.refusal ?? held?.cloud else { return }
        switch act {
        case .changeWords:
            guard stepHandler?(.words(ask)) == true else { return }
            revise { $0.forgetRefusal() }
            job.map(putAway)
        case .mistake: _ = stepHandler?(.mistake(ask, refusal))
        case .look: _ = stepHandler?(.look)
        case .tryAgain, .agree, .more:
            if let job { return retryInCloud(job) }
            held.map { sendToCloud($0.ask, seeds: $0.seeds, fromBrief: isBrief($0.ask)) }
        case .onMachine:
            guard let home = hand.home(for: ask) else { return }
            if let job { return move(job, to: home) }
            held.map { send(self.ask($0.ask, of: home), seeds: $0.seeds, fromBrief: isBrief($0.ask)) }
        case .whenOpens:
            guard let opening = refusal.until else { return }
            if let job { return ImageGenQueue.shared.postpone(job.id, until: opening) }
            held.map { join($0.ask, seeds: $0.seeds, on: .cloud, fromBrief: isBrief($0.ask), notBefore: opening) }
        }
    }

    /// Whether these are the words in the box, which leave it once they are on their way.
    private func isBrief(_ ask: ImageGenAsk) -> Bool {
        ask.prompt == slot.promptDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The acts under a refusal, as this studio can do them.
    func acts(for refusal: CloudRefusal, of ask: ImageGenAsk?) -> [CloudAct] {
        refusal.acts(hasMachine: hand.home(for: ask) != nil)
    }
}

/// The pictures only this device has.
extension ImageStudio {
    /// What asking for a picture again is called where that is counted: the row says what it takes before it is
    /// pressed. Nil for a picture a computer makes again for nothing.
    func title(of action: ImageGenAction, on exhibit: ImageGenExhibit) -> String? {
        guard let made = exhibit.cloud, CloudDesk.shared.model != nil else { return nil }
        let several = ImageGenAction.severalCount
        switch action {
        case .again: return CloudWords.again(uses: CloudDesk.shared.takes(made.size))
        case .several: return CloudWords.several(several, uses: CloudDesk.shared.takes(made.size, count: several))
        default: return nil
        }
    }

    /// What asking for a cloud picture's words once more in Max is called, with what that takes. Nil where there is
    /// nothing better to ask for, and for a computer's picture, which nothing here says a word against.
    func maxTitle(of exhibit: ImageGenExhibit) -> String? {
        guard let made = exhibit.cloud, made.size != .max, CloudDesk.shared.model?.size(.max) != nil, hasWords(exhibit)
        else { return nil }
        return CloudWords.again(inMax: CloudDesk.shared.takes(.max))
    }

    /// Whether that leads the row under the picture, which it does while it costs nothing.
    func offersFreeMax(of exhibit: ImageGenExhibit) -> Bool {
        maxTitle(of: exhibit) != nil && CloudDesk.shared.maxIsFree
    }

    /// Reads what only this device has again: one landed, or was taken away.
    func readVault() {
        guard !isStaged else { return }
        ownPictures = PictureVault.everything
    }

    /// Deletes one for good, here and in every other studio. The question was asked before.
    func delete(_ exhibit: ImageGenExhibit) {
        guard case .made(let picture) = exhibit, let vault = PictureVault.of(picture.source), !isStaged else { return }
        let wasOnStage = desk.exhibit?.id == exhibit.id
        let beside = StudioShelf.neighbour(of: exhibit.id, in: entries)
        vault.delete(picture)
        for studio in Self.everyone {
            studio.readVault()
            studio.forget(exhibit)
            studio.revise {
                $0.slot.discard(picture.path)
                $0.slot.release(picture.path)
            }
        }
        if wasOnStage, let beside { show(beside) }
        MidgarLog.info("studio: a picture of \(picture.source.rawValue) was deleted", category: .ui)
        say(CloudWords.deleted)
    }
}
