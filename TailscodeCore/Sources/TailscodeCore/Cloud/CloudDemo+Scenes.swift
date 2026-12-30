import Foundation

/// The Studio's states that have the cloud in them, for a screen that is photographed.
extension ImageGenDemo.Scene {
    private static let words = "a waterfall in a mossy gorge, long exposure, overcast light, rowan berries on the right"

    private func asked(at moment: Date, size: CloudSize = .oneK) -> ImageGenJob {
        ImageGenJob(
            endpoint: .cloud, ask: ImageGenAsk(prompt: Self.words, aspect: .portrait).inCloud(size), seed: 1,
            askedAt: moment, expected: 17)
    }

    /// The brief as it stands with Cloud chosen.
    mutating func chooseCloud() {
        guard let model = CloudDemo.catalog.model else { return }
        desk.slot.setAspect(.portrait)
        desk.slot.setCloud(.oneK, model: model)
        desk.slot.promptDraft = ""
    }

    mutating func paintInCloud(now: Date) {
        chooseCloud()
        var job = asked(at: now.addingTimeInterval(-9))
        desk.sent([job])
        job.attempted = true
        job.phase = .painting
        job.startedAt = now.addingTimeInterval(-8)
        _ = desk.take(.moved(job))
    }

    mutating func landFromCloud(now: Date, file: (Int) -> String?) {
        chooseCloud()
        let job = asked(at: now.addingTimeInterval(-40), size: .twoK)
        desk.sent([job])
        let picture = ImageGenPicture(
            path: file(3) ?? "", prompt: job.ask.prompt, engine: job.ask.engine, mode: .generate, aspect: job.ask.aspect,
            seconds: 15, seed: 1, madeAt: now.addingTimeInterval(-24), width: 1_792, height: 2_400, ask: job.ask,
            machine: job.endpoint.address,
            cloud: CloudMade(tile: job.expectedItem.id, maker: "Google", model: CloudDemo.modelID, size: .twoK, counted: 2))
        _ = desk.take(.landed(ImageGenLanding(job: job, picture: picture, data: Data(), left: 0)))
        made[ImageGenExhibit.made(picture).id] = 3
    }

    /// The computer's picture on the stage, and the cloud's of the same words beside it.
    mutating func landFromBoth(now: Date, file: (Int) -> String?) {
        landFromCloud(now: now, file: file)
        let job = ImageGenJob(
            endpoint: ImageGenDemo.endpoint, ask: ImageGenAsk(prompt: Self.words, engine: .quality, aspect: .portrait),
            seed: 481_723, askedAt: now.addingTimeInterval(-41), expected: 41)
        desk.sent([job])
        land(job, as: 0, left: 0, file: file)
        desk.slot.setEngine(.quality)
    }

    mutating func refuseInCloud(_ refusal: CloudRefusal, now: Date) {
        chooseCloud()
        var job = asked(at: now.addingTimeInterval(-9))
        desk.sent([job])
        job.refusal = refusal
        job.phase = .failed(refusal.title)
        _ = desk.take(.failed(job))
    }

    mutating func postponeInCloud(until opening: Date, now: Date) {
        chooseCloud()
        var job = asked(at: now.addingTimeInterval(-9))
        job.notBefore = opening
        desk.sent([job])
    }

    /// The computer is away, and Cloud is there for this one.
    mutating func loseMachine(now: Date) {
        desk.slot.cloudModel = CloudDemo.catalog.model
        desk.slot.promptDraft = ""
        sighting = ImageGenSighting(host: ImageGenDemo.endpoint.displayHost, reachable: false)
        var job = ImageGenJob(
            endpoint: ImageGenDemo.endpoint, ask: ImageGenAsk(prompt: Self.words, engine: .quality, aspect: .portrait),
            seed: 1, askedAt: now.addingTimeInterval(-52), expected: 41)
        desk.sent([job])
        job.phase = .failed(ImageGenJobWords.notAnswering(machine: ImageGenDemo.endpoint.shortName))
        _ = desk.take(.failed(job))
    }
}
