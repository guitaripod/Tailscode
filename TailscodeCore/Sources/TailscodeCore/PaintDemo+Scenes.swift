import Foundation

/// The staged states with the device among those who paint.
extension ImageGenDemo.Scene {
    mutating func chooseDevice() {
        hasDevice = true
        desk.slot.cloudModel = CloudDemo.catalog.model
        desk.slot.setDevice()
    }

    /// The device's picture on the stage, on a shelf with the computer's.
    mutating func landFromDevice(now: Date, words: String = ImageGenDemo.words[0], file: (Int) -> String?) {
        chooseDevice()
        desk.slot.promptDraft = ""
        let job = ImageGenJob(
            endpoint: DeviceImageGen.endpoint, ask: ImageGenAsk(prompt: words).onThisDevice, seed: 481_723,
            askedAt: now.addingTimeInterval(-9), expected: 5)
        desk.sent([job])
        let picture = ImageGenPicture(
            path: file(5) ?? "", prompt: words, engine: job.ask.engine, mode: .generate, aspect: .square,
            seconds: 5, seed: job.seed, steps: DeviceImageGen.steps, madeAt: now.addingTimeInterval(-4),
            width: DeviceImageGen.side, height: DeviceImageGen.side, ask: job.ask, machine: job.endpoint.address,
            tile: job.expectedItem.id)
        _ = desk.take(.landed(ImageGenLanding(job: job, picture: picture, data: Data(), left: 0)))
        made[ImageGenExhibit.made(picture).id] = 5
    }

    mutating func leaveOnlyDevice() {
        chooseDevice()
        hasMachine = false
        desk.slot.promptDraft = ""
    }

    /// The device's on the stage, and the cloud's and the computer's of the same words beside it.
    mutating func landFromEach(now: Date, file: (Int) -> String?) {
        landFromBoth(now: now, file: file)
        landFromDevice(now: now, words: desk.slot.pictures.first?.prompt ?? ImageGenDemo.words[0], file: file)
    }
}

extension ImageGenClock {
    /// What a staged Studio has timed of pictures like the next one: a computer's engines, and the device.
    public static func posed(for slot: ImageGenSlot) -> ImageGenClock {
        var clock = ImageGenClock()
        for (engine, seconds) in zip(ImageGenEngine.allCases, [41.0, 14, 9]) {
            var timed = slot
            timed.setEngine(engine)
            clock.learn(ImageGenDesk(slot: timed).ask(""), on: timed.endpoint, seconds: seconds)
        }
        var device = slot
        device.setDevice()
        clock.learn(ImageGenDesk(slot: device).ask(""), on: DeviceImageGen.endpoint, seconds: 5)
        return clock
    }
}
