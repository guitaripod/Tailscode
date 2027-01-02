import Foundation
import MidgarCore
import TailscodeCore

/// The device as one of those who paint, and everybody there is to choose from.
extension ImageStudio {
    /// Where this device stands, as its client filed it, and ready where something that paints here says so itself.
    static var deviceStanding: DeviceStanding? {
        DeviceImageGen.standing ?? (ImageGenQueue.shared.readyDeviceEngine != nil ? .ready : nil)
    }

    /// What there is to paint with now, for the one list of it and for whatever names one of them.
    var hand: PaintHand {
        PaintHand(
            slot: slot,
            machine: hasMachine
                ? .init(name: endpoint.shortName, sighting: sighting, fact: StudioMachineReading.image(door)?.fact) : nil,
            device: device,
            cloud: offersCloud && CloudDesk.shared.model != nil ? .init(standing: CloudDesk.shared.told) : nil,
            clock: clock)
    }

    /// Has the device paint the next picture and those after it. It starts from fewer pictures than a computer,
    /// which is said where that lets go of any.
    func chooseDevice() {
        guard hasDevice else { return }
        let held = slot.references.count
        revise(brief: held > DeviceImageGen.referenceLimit) {
            $0.slot.setDevice()
            $0.forgetRefusal()
        }
        rememberChoices()
        if held > DeviceImageGen.referenceLimit { say(PaintWords.startsFromOne) }
    }

    /// Does what a row of the list of painters says, or has the screen that shows this studio open the page behind it.
    /// False where none does.
    @discardableResult
    func take(_ act: PaintMenu.Act) -> Bool {
        switch act {
        case .engine(let engine): choose(engine: engine)
        case .device: chooseDevice()
        case .cloud: choose(cloud: slot.cloud)
        case .computer, .findComputer, .balance, .deviceSetup: return stepHandler?(.page(act)) == true
        }
        return true
    }

    /// Chooses the computer, with the engine it was left on.
    func chooseMachine() { choose(engine: slot.engine) }

    /// Paints on the computer a person has just named, which is what they named it for.
    func adoptNamedMachine() {
        adoptDoor()
        recheckMachine()
        chooseMachine()
    }

    /// Takes in what the device can do now, each time the studio is opened and as its setup moves.
    func followDevice() {
        guard !isStaged else { return }
        let (stood, was) = (slot.source, device)
        device = Self.deviceStanding
        standOnDevice()
        if slot.source != stood || device?.stage != was?.stage { changed() }
    }

    /// The same picture as another of them would be asked for it.
    func ask(_ ask: ImageGenAsk, of source: PaintSource) -> ImageGenAsk {
        switch source {
        case .machine: return onMachine(ask)
        case .device: return ask.onThisDevice
        case .cloud: return ask.inCloud(slot.cloud ?? CloudDesk.shared.firstSize)
        }
    }

    /// Has the device paint it, with the picture it starts from brought here first where only the computer has it.
    /// From then on the device is who was chosen, whatever computer turns up later.
    func sendToDevice(_ ask: ImageGenAsk, seeds: [UInt64], fromBrief: Bool) {
        if slot.paintsOnDevice, !isStaged { ImageGenStore.remember(device: true) }
        withFilesHere(ask) { [weak self] ask in
            self?.join(ask, seeds: seeds, on: DeviceImageGen.endpoint, fromBrief: fromBrief)
        }
    }

    /// Has a picture that is not here yet painted by another of them.
    func move(_ job: ImageGenJob, to source: PaintSource) {
        guard source != .cloud else { return paintInCloud(job) }
        guard SteerGate.steer({ [weak self] in self?.move(job, to: source) }) else { return }
        let go: @MainActor (ImageGenAsk) -> Void = { [weak self] ask in
            guard let self else { return }
            self.revise { $0.watch(job.id) }
            ImageGenQueue.shared.move(job.id, to: self.door(of: source), as: ask)
        }
        source == .device ? withFilesHere(ask(job.ask, of: source), go) : go(ask(job.ask, of: source))
    }

    /// Goes on with every picture it starts from on this device: at once where they are, and else one press at a
    /// time once they have been brought.
    private func withFilesHere(_ ask: ImageGenAsk, _ go: @escaping @MainActor (ImageGenAsk) -> Void) {
        guard !ask.references.allSatisfy(Self.isHere) else { return go(ask) }
        guard asking == nil else { return }
        asking = Task { [weak self] in
            let ready = await self?.withFiles(ask)
            guard let self, !Task.isCancelled else { return }
            self.asking = nil
            self.changed()
            guard let ready else { return self.say(DeviceImageError.referenceUnreadable.sentence) }
            go(ready)
        }
        changed()
    }
}
