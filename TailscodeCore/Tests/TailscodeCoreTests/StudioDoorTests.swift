import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct StudioDoorTests {
    private func read(_ image: ForgeLight, _ video: ForgeLight, last: StudioLaneKind = .image) -> StudioDoorLight {
        StudioDoorLight.read(image: image, out: image.isOut ? 2 : 0, video: video, last: last)
    }

    @Test func aQuietDoorOpensWhereItWasLeft() {
        #expect(read(.dark, .dark).lane == .image)
        #expect(read(.dark, .dark, last: .video).lane == .video)
        #expect(read(.dark, .dark).light == .dark)
        #expect(read(.dark, .dark).spoken == nil)
        #expect(read(.dark, .dark).label() == StudioEntryPoint.title)
    }

    @Test func workIsShownWhicheverLaneItIsIn() {
        #expect(read(.dark, .rendering(0.4)).light == .rendering(0.4))
        #expect(read(.dark, .rendering(0.4)).lane == .video)
        #expect(read(.waking, .dark, last: .video).lane == .image)
        #expect(read(.waiting(ahead: 1), .rendering(0.4)).lane == .video)
    }

    @Test func anEndingComesBeforeWorkAndAFailureBeforeAResult() {
        #expect(read(.landed, .rendering(0.4), last: .video).light == .landed)
        #expect(read(.landed, .rendering(0.4), last: .video).lane == .image)
        #expect(read(.landed, .failed).light == .failed)
        #expect(read(.failed, .landed, last: .video).lane == .image)
    }

    @Test func twoLightsAlikeAreToldFromTheLaneUsedLast() {
        #expect(read(.rendering(0.1), .rendering(0.9), last: .video).light == .rendering(0.9))
        #expect(read(.rendering(0.1), .rendering(0.9), last: .image).light == .rendering(0.1))
    }

    @Test func theWordsSayWhatTheRingLeavesOut() {
        let both = read(.landed, .rendering(0.42))
        #expect(both.spoken?.contains("42") == true)
        #expect(both.spoken?.hasPrefix(ImageGenEntryPoint.spoken(.landed, out: 0)!) == true)
        #expect(both.tooltip(configured: true) == both.spoken)
        #expect(StudioEntryPoint.tooltip(configured: true) != StudioEntryPoint.tooltip(configured: false))
    }

    @Test func everyErrandLandsOnALane() {
        #expect(StudioErrand.picture.compactMap(\.lane) == [.image, .video])
        #expect(StudioErrand.proceed.lane == .video)
        #expect(StudioErrand.frame.lane == nil)
        #expect(Set(StudioErrand.allCases.map(\.title)).count == StudioErrand.allCases.count)
        #expect(PictureVerbs.studio.compactMap(\.errand) == StudioErrand.picture)
        #expect(PictureVerb.allCases.filter { $0.errand != nil } == PictureVerbs.studio)
    }

    @Test func aPictureIsPackedAsAFileTheMachineOpens() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] + (0..<64).map { UInt8($0) })
        let parcel = try #require(StudioParcel.pack(png, named: "folder/shot.jpeg", for: .image))
        defer { try? FileManager.default.removeItem(atPath: parcel.path) }
        #expect(parcel.lane == .image)
        #expect((parcel.path as NSString).lastPathComponent.hasPrefix("shot-"))
        #expect(parcel.path.hasSuffix(".png"))
        #expect(StudioParcel.pack(png, named: "shot.jpeg", for: .video)?.path == parcel.path)
        #expect(StudioParcel.pack(Data("<svg/>".utf8), named: "a.svg", for: .image) == nil)
        #expect(StudioParcel.pack(Data(), named: "a.png", for: .image) == nil)
    }

    @Test func anAttachedClipCanGoToTheStudio() {
        #expect(StudioErrand.offered(mime: AttachmentIntake.mime(forExtension: "mov")) == StudioErrand.clip)
        #expect(StudioErrand.offered(mime: "text/plain").isEmpty)
    }

    @Test func aFrameIsAskedForAtItsMiddle() {
        let clip = ClipFrames(duration: 5, rate: 24)
        #expect(clip.count == 120)
        #expect(clip.last > 4.95 && clip.last < 5)
        #expect(clip.index(at: clip.last) == 119)
        #expect(clip.index(at: 99) == 119)
        #expect(clip.index(at: -1) == 0)
        #expect(clip.index(at: .nan) == 0)
        #expect(clip.mark(at: clip.moment(0)) == "0:00.00")
        #expect(clip.mark(at: clip.moment(1)) == "0:00.04")
        #expect(clip.mark(at: clip.last) == "0:04.95")
    }

    @Test func aStepMovesByExactlyOneFrameAndStopsAtTheEnds() {
        for rate in [23.976, 24, 25, 29.97, 30, 59.94, 60, 120] {
            let clip = ClipFrames(duration: 3.337, rate: rate)
            var at = clip.moment(0)
            for index in 1..<clip.count {
                at = clip.step(from: at, by: 1)
                #expect(clip.index(at: at) == index)
            }
            #expect(clip.step(from: at, by: 1) == at)
            #expect(clip.step(from: clip.moment(0), by: -1) == clip.moment(0))
        }
    }

    @Test func aClipThatDoesNotSayItsRateIsStillStepped() {
        #expect(ClipFrames(duration: 2, rate: 0).rate == ClipFrames.usualRate)
        #expect(ClipFrames(duration: .infinity, rate: .nan).count == 1)
        #expect(ClipFrames(duration: 0, rate: 30).last == 0)
    }

    @Test func aFrameIsNamedAfterItsClipAndItsMoment() {
        #expect(ClipFrames.label(63.456) == "1:03.45")
        #expect(ClipFrames.name(of: "/tmp/demo take.mp4", at: 3.5) == "demo take-0-03-50.png")
        #expect(ClipFrames.name(of: "", at: 0) == "clip-0-00-00.png")
        #expect(ClipFrames.name(of: "/tmp/demo take.mp4", at: nil) == "demo take.png")
    }

    @Test func aBroughtPictureTakesTheStageAndLosesNothing() {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(address: "http://box:8188")))
        let made = ImageGenPicture(
            path: "/tmp/made.png", prompt: "a lake", engine: .quality, mode: .generate, aspect: .square, seconds: 1, seed: 7)
        desk.show(remembered: made)
        desk.slot.promptDraft = "at dusk"
        #expect(desk.exhibit != nil)
        #expect(desk.bring(ImageGenReference(path: "/tmp/brought.png")) == .replaced)
        #expect(desk.stage == .empty)
        #expect(desk.slot.references.map(\.path) == ["/tmp/brought.png"])
        #expect(desk.slot.promptDraft == "at dusk")
        #expect(desk.slot.pictures.count == 1)
    }

    @Test func aBroughtPictureIsTheOneBeingEdited() {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(address: "http://box:8188")))
        #expect(desk.bring(ImageGenReference(path: "/tmp/first.png")) == .replaced)
        #expect(desk.bring(ImageGenReference(path: "/tmp/second.png")) == .replaced)
        #expect(desk.slot.references.map(\.path) == ["/tmp/second.png"])
        #expect(desk.bring(ImageGenReference(path: "/tmp/second.png")) == .held)
        #expect(desk.slot.references.count == 1)
    }

    @Test func aBroughtPictureJoinsASetThatStillWaitsForItsRender() {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(address: "http://box:8188")))
        let gathered = ["/tmp/room.png", "/tmp/chair.png"].map { ImageGenReference(path: $0) }
        gathered.forEach { desk.attach($0) }
        #expect(desk.bring(ImageGenReference(path: "/tmp/lamp.png")) == .added(3))
        #expect(desk.slot.references.map(\.path) == ["/tmp/room.png", "/tmp/chair.png", "/tmp/lamp.png"])
        #expect(desk.bring(gathered[0]) == .held)
    }

    @Test func aBroughtPictureReplacesWhatWasPaintedFromAlready() {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(address: "http://box:8188")))
        let old = ["/tmp/room.png", "/tmp/chair.png"].map { ImageGenReference(path: $0) }
        old.forEach { desk.attach($0) }
        var made = ImageGenPicture(
            path: "/tmp/made.png", prompt: "at dawn", engine: .quality, mode: .edit, aspect: .square, seconds: 1, seed: 7)
        made.ask = ImageGenAsk(prompt: "at dawn", references: old)
        desk.show(remembered: made)
        #expect(desk.bring(ImageGenReference(path: "/tmp/new.png")) == .replaced)
        #expect(desk.slot.references.map(\.path) == ["/tmp/new.png"])
    }

    @Test func aBroughtPictureHasNoRoomBesideTheMostARenderTakes() {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: ImageGenEndpoint(address: "http://box:8188")))
        let held = (0..<ImageGenSlot.referenceLimit).map { ImageGenReference(path: "/tmp/\($0).png") }
        held.forEach { desk.attach($0) }
        #expect(desk.bring(ImageGenReference(path: "/tmp/new.png")) == .full(ImageGenSlot.referenceLimit))
        #expect(desk.slot.references == held)
    }
}
