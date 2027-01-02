import Foundation

/// Every state the Studio has, put together without a machine to make one happen. A render is a
/// minute of another machine's card, so the states between asking for a picture and holding it
/// cannot be reached in a build loop, and they are exactly the ones worth looking at.
///
/// The renders go through the desk the way the queue's would, so a scene is a state the app can
/// really be in. The pixels are the client's own to draw: a scene only says which drawing stands for
/// which picture.
public enum ImageGenDemo {
    public enum State: String, CaseIterable, Sendable {
        case empty
        case drafting
        case painting
        case several
        case done
        case failed
        case refused
        case hidden
        case rewrite
        case cloud
        case cloudPainting = "cloud-painting"
        case cloudDone = "cloud-done"
        case cloudRefused = "cloud-refused"
        case cloudUnclear = "cloud-unclear"
        case cloudClosed = "cloud-closed"
        case cloudShut = "cloud-shut"
        case cloudFull = "cloud-full"
        case cloudShort = "cloud-short"
        case cloudWaiting = "cloud-waiting"
        /// The computer is away and Cloud is offered for the one picture.
        case away
        /// One picture from the computer and one from the cloud, of the same words.
        case both
        /// The device paints the next one, with a computer and the cloud beside it.
        case device
        case deviceDone = "device-done"
        /// The device is all there is to paint with.
        case deviceAlone = "device-alone"
        /// One picture from each of the three, of the same words.
        case each
    }

    public struct Scene: Sendable {
        public var desk: ImageGenDesk
        public var sighting: ImageGenSighting
        /// Whether there is a computer in it, and whether the device can paint.
        public var hasMachine = true
        public var hasDevice = false
        /// What was asked for and could not be sent, where something was.
        public var refused: ImageGenAsk?
        public var rewrite: ImageGenRewriteDraft?
        /// The drawing each render is becoming, for the ones that have sent a sketch.
        public var sketches: [String: Int] = [:]
        /// The drawing each picture made here is, by the picture's name on a shelf.
        public var made: [String: Int] = [:]
    }

    /// A machine that exists only on the screen.
    public static let endpoint = ImageGenEndpoint(host: "arch.ts.net")

    static let words = [
        "a lighthouse on a cliff at dusk, waves breaking below, last light on the lamp room",
        "a ceramic teapot on transparency, soft highlight down the left of the body",
        "a chalkboard menu on a whitewashed brick wall, warm amber and charcoal",
        "an elderly fisherman in a yellow oilskin against a grey harbour at dawn",
        "an exploded diagram of a mechanical wristwatch movement on off-white paper",
        "a night sky over a dark ridge, one bright star low on the horizon",
        "a bowl of citrus on a wooden table in low sun",
    ]

    /// What the machine keeps, the newest first: one picture for each of the words, and what its file
    /// says. The drawing that stands for each is the one of the same number.
    public static func listing(now: Date = Date()) -> [(item: ImageGenLibraryItem, facts: ImageGenLibraryFacts)] {
        words.enumerated().map { index, text in
            (
                ImageGenLibraryItem(filename: String(format: "tailscode_%05d_.png", 71 - index)),
                ImageGenLibraryFacts(
                    bytes: 1_200_000 + index * 31_000,
                    modifiedAt: now.addingTimeInterval(-Double(index) * 5_400 - 720),
                    width: 1200, height: 800,
                    recipe: ComfyRecipe(
                        prompt: text, seed: UInt64(481_723 + index), steps: 28, engine: .quality))
            )
        }
    }

    /// - Parameter file: where a client has written the drawing of that number.
    public static func scene(_ state: State, now: Date = Date(), file: (Int) -> String?) -> Scene {
        var slot = ImageGenSlot(endpoint: endpoint)
        slot.setEngine(.quality)
        slot.setAspect(.landscape)
        slot.setSize(.standard)
        slot.promptDraft = words[0]
        var scene = Scene(desk: ImageGenDesk(slot: slot), sighting: sighting())
        switch state {
        case .empty:
            scene.desk.slot.promptDraft = ""
        case .drafting:
            scene.desk.slot.promptDraft = "the same teapot, glazed deep green"
            if let path = file(1) { scene.desk.slot.hold(ImageGenReference(path: path)) }
        case .painting:
            let job = press(words[0], count: 1, at: now.addingTimeInterval(-21))[0]
            scene.desk.sent([job])
            scene.paint(job, since: now.addingTimeInterval(-19), as: 0)
        case .several:
            let jobs = press(words[0], count: 4, at: now.addingTimeInterval(-104))
            scene.desk.sent(jobs)
            scene.land(jobs[0], as: 7, left: 3, file: file)
            scene.land(jobs[1], as: 8, left: 2, file: file)
            scene.paint(jobs[2], since: now.addingTimeInterval(-19), as: 9)
            scene.wait(jobs[3], behind: 0)
        case .done:
            let job = press(words[0], count: 1, at: now.addingTimeInterval(-64))[0]
            scene.desk.sent([job])
            scene.land(job, as: 0, left: 0, file: file)
        case .failed:
            let earlier = press(words[0], count: 1, at: now.addingTimeInterval(-164))[0]
            scene.desk.sent([earlier])
            scene.land(earlier, as: 0, left: 0, file: file)
            var job = press(words[3], count: 1, at: now.addingTimeInterval(-52))[0]
            scene.desk.sent([job])
            job.phase = .failed(ImageGenJobWords.noRoom(machine: endpoint.shortName))
            _ = scene.desk.take(.failed(job))
        case .refused:
            scene.sighting = sighting(missing: [ImageGenModelFile.qwenDiffusion.path])
            scene.refused = scene.desk.ask(words[0])
            scene.desk.refuse(
                ImageGenWords.cannotRender(
                    engine: .quality, machine: endpoint.shortName,
                    missing: scene.sighting.missing(for: .quality)))
        case .hidden:
            for (item, _) in listing(now: now)[1...2] { scene.desk.hide(.kept(item)) }
            scene.desk.showHidden(true)
        case .rewrite:
            scene.desk.slot.promptDraft = "a lighthouse on a cliff at dusk"
            scene.rewrite = ImageGenRewriteDraft(
                original: scene.desk.slot.promptDraft,
                written:
                    "The image is a wide realistic photograph of a white lighthouse on a granite cliff at dusk, "
                    + "waves breaking on the rocks below. In the centre of the frame, the tower stands against a "
                    + "violet sky streaked with amber, its lamp room lit. Across the lower third, white spray "
                    + "climbs the rock. The lighting is the last low light from the left, leaving long cool shadows.",
                aspect: .landscape, phase: .landed,
                helper: ImageGenHelper(
                    address: "http://arch.ts.net:8081", model: "qwen38", label: "Qwen 3.8 27B"))
        case .cloud: scene.chooseCloud()
        case .cloudPainting: scene.paintInCloud(now: now)
        case .cloudDone: scene.landFromCloud(now: now, file: file)
        case .cloudRefused: scene.refuseInCloud(CloudRefusal(.words, reason: "sexual"), now: now)
        case .cloudUnclear: scene.refuseInCloud(CloudRefusal(.unclear), now: now)
        case .cloudClosed:
            scene.refuseInCloud(CloudRefusal(.closed, reason: "sexual", until: now.addingTimeInterval(9 * 3_600)), now: now)
        case .cloudShut: scene.refuseInCloud(CloudRefusal(.closed, reason: "sexual"), now: now)
        case .cloudFull: scene.refuseInCloud(CloudRefusal(.full, until: now.addingTimeInterval(5 * 3_600)), now: now)
        case .cloudShort: scene.refuseInCloud(CloudRefusal(.short, left: 1), now: now)
        case .cloudWaiting: scene.postponeInCloud(until: now.addingTimeInterval(5 * 3_600), now: now)
        case .away: scene.loseMachine(now: now)
        case .both: scene.landFromBoth(now: now, file: file)
        case .device: scene.chooseDevice()
        case .deviceDone: scene.landFromDevice(now: now, file: file)
        case .deviceAlone: scene.leaveOnlyDevice()
        case .each: scene.landFromEach(now: now, file: file)
        }
        return scene
    }

    private static func sighting(missing: [String] = []) -> ImageGenSighting {
        ImageGenSighting(
            endpoint: endpoint,
            health: ImageGenHealth(reachable: true, missingModels: missing, version: "0.41", running: 0))
    }

    /// One press of the button, as many times over as it asked for.
    private static func press(_ words: String, count: Int, at moment: Date) -> [ImageGenJob] {
        let press = ImageGenJob.mint()
        return (0..<count).map { index in
            ImageGenJob(
                endpoint: endpoint,
                ask: ImageGenAsk(prompt: words, engine: .quality, aspect: .landscape),
                seed: UInt64(481_723 + index), askedAt: moment,
                batch: count > 1 ? ImageGenBatch(id: press, index: index, of: count) : nil, expected: 41)
        }
    }
}

extension ImageGenDemo.Scene {
    fileprivate mutating func wait(_ job: ImageGenJob, behind ahead: Int) {
        var job = job
        job.confirmed = true
        job.phase = .waiting(ahead: ahead)
        _ = desk.take(.moved(job))
    }

    fileprivate mutating func paint(_ job: ImageGenJob, since start: Date, as drawing: Int) {
        var job = job
        job.confirmed = true
        job.phase = .painting
        job.startedAt = start
        job.progress = ImageGenProgress(stage: .painting, step: 12, steps: 28, fraction: 0.43)
        _ = desk.take(.moved(job))
        sketches[job.id] = drawing
    }

    mutating func land(
        _ job: ImageGenJob, as drawing: Int, left: Int, file: (Int) -> String?
    ) {
        let picture = ImageGenPicture(
            path: file(drawing) ?? "", prompt: job.ask.prompt, engine: job.ask.engine,
            mode: job.ask.mode, aspect: job.ask.aspect, seconds: 41, seed: job.seed, steps: 28,
            madeAt: job.askedAt.addingTimeInterval(43), remoteName: job.expectedItem.id, width: 1200,
            height: 800, ask: job.ask, machine: job.endpoint.address)
        _ = desk.take(.landed(ImageGenLanding(job: job, picture: picture, data: Data(), left: left)))
        made[ImageGenExhibit.made(picture).id] = drawing
    }
}
