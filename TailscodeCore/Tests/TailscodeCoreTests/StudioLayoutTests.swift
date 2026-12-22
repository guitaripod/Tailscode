import Foundation
import Testing

@testable import TailscodeCore

@Suite struct StudioLayoutTests {
    @Test func theStudioChecksItselfClean() {
        #expect(StudioLayoutCheck.run().isEmpty, "\(StudioLayoutCheck.run())")
    }

    @Test func theRailStartsAtNineHundredAndTheChipsFoldUnderFiveTwenty() {
        #expect(StudioArrangement.resolve(width: 900, height: 700).shelf == .rail)
        #expect(StudioArrangement.resolve(width: 899.5, height: 700).shelf == .strip)
        #expect(StudioArrangement.resolve(width: 1200, height: 520).chips == .row)
        #expect(StudioArrangement.resolve(width: 1200, height: 519.5).chips == .settings)
    }

    @Test func theSheetMeasuresItsFoldsAgainstItselfNineSixtyAndSevenSixty() {
        #expect(StudioArrangement.resolve(width: 960, height: 800, metrics: .sheet).shelf == .rail)
        #expect(StudioArrangement.resolve(width: 959.5, height: 800, metrics: .sheet).shelf == .strip)
        #expect(StudioArrangement.resolve(width: 1200, height: 760, metrics: .sheet).chips == .row)
        #expect(StudioArrangement.resolve(width: 1200, height: 759.5, metrics: .sheet).chips == .settings)
        #expect(StudioArrangement.resolve(width: 1200, height: 760, metrics: .sheet).chips == .row)
    }

    @Test func aNarrowPaneFoldsTheChipsToo() {
        #expect(StudioArrangement.resolve(width: 559, height: 700).chips == .settings)
        #expect(StudioArrangement.resolve(width: 560, height: 700).chips == .row)
        #expect(StudioArrangement.resolve(width: 900, height: 700).chips == .row)
    }

    @Test("whatever the dock takes, a pane with room for a picture shows one")
    func thePictureKeepsItsLeastHeight() {
        let metrics = StudioMetrics.pane
        for width in stride(from: 380.0, through: 1400, by: 60) {
            for height in stride(from: 440.0, through: 1000, by: 20) {
                let dock = StudioDockRoom(laidOut: 214, folded: 132)
                let arrangement = StudioArrangement.resolve(width: width, height: height, dock: dock)
                let spent = arrangement.chips == .row ? dock.laidOut : dock.folded
                let geometry = StudioStageGeometry.resolve(
                    pane: StudioSize(width: width, height: height), dockHeight: spent,
                    arrangement: arrangement, aspect: 0.5)
                #expect(
                    (geometry.picture?.height ?? 0) >= metrics.pictureMinimumHeight - 0.01,
                    "\(width)x\(height) \(arrangement)")
            }
        }
    }

    @Test func theChipsFoldBeforeTheShelfStandsAsideAndARailNeverDoes() {
        let dock = StudioDockRoom(laidOut: 214, folded: 132)
        func at(_ width: Double, _ height: Double) -> StudioArrangement {
            StudioArrangement.resolve(width: width, height: height, dock: dock)
        }
        #expect(at(700, 700) == StudioArrangement(shelf: .strip, chips: .row))
        #expect(at(700, 600) == StudioArrangement(shelf: .strip, chips: .settings))
        #expect(at(700, 500) == StudioArrangement(shelf: .away, chips: .settings))
        #expect(at(1000, 500).shelf == .rail)
    }

    @Test("chips stay laid out where folding them would give the picture nothing")
    func theChipsFoldOnlyForRoom() {
        let same = StudioDockRoom(laidOut: 140, folded: 140)
        for height in stride(from: 300.0, through: 900, by: 50) {
            #expect(StudioArrangement.resolve(width: 700, height: height, dock: same).chips == .row)
        }
    }

    @Test("a strip with nothing on it leaves its room to the stage, and a rail keeps its place")
    func anEmptyStripStandsAside() {
        let dock = StudioDockRoom(laidOut: 214, folded: 132)
        #expect(StudioArrangement.resolve(width: 700, height: 900, dock: dock, isBare: true).shelf == .away)
        #expect(StudioArrangement.resolve(width: 700, height: 900, isBare: true).shelf == .away)
        #expect(StudioArrangement.resolve(width: 1000, height: 900, dock: dock, isBare: true).shelf == .rail)
        #expect(
            StudioArrangement.resolve(width: 700, height: 600, dock: dock, isBare: true).chips == .row,
            "and the chips are laid out in the room it leaves")
    }

    @Test("a room that is wide and low puts the brief beside the picture, and only where a desk asks for it")
    func theBriefStandsBesideInALowRoom() {
        let phone = StudioMetrics(
            railMinimumWidth: 960, settingsFoldHeight: 0, settingsFoldWidth: 0, railWidth: 264, tileSide: 64,
            gutter: 6, stageMargin: 33, verbsBand: 48, dockMinimumHeight: 110, pictureMinimumHeight: 120,
            besideHeight: 400, besideMinimumWidth: 560)
        func stand(_ width: Double, _ height: Double, isBare: Bool = false) -> StudioArrangement {
            StudioArrangement.resolve(
                width: width, height: height, dock: StudioDockRoom(laidOut: 130, folded: 130),
                isBare: isBare, metrics: phone)
        }
        #expect(stand(788, 366) == StudioArrangement(shelf: .rail, chips: .row, brief: .beside))
        #expect(stand(788, 160).shelf == .away, "with a keyboard up there is no height for a column of tiles")
        #expect(stand(788, 366, isBare: true).shelf == .away)
        #expect(stand(1210, 357).brief == .beside)
        #expect(stand(420, 366).brief == .floor, "a narrow room has no side to stand on")
        #expect(stand(1210, 760).brief == .floor)
        #expect(StudioArrangement.resolve(width: 900, height: 300).brief == .floor)
        #expect(StudioArrangement.resolve(width: 900, height: 300, metrics: .sheet).brief == .floor)
    }

    @Test func aWindowHasNoBarOfItsOwnAbovetheStage() {
        let room = StudioSize(width: 1180, height: 820)
        let arrangement = StudioArrangement.resolve(width: 1180, height: 820)
        let pane = StudioStageGeometry.resolve(
            pane: room, dockHeight: 132, arrangement: arrangement, aspect: nil,
            metrics: .pane)
        let window = StudioStageGeometry.resolve(
            pane: room, dockHeight: 132, arrangement: arrangement, aspect: nil,
            metrics: .window)
        #expect(window.stage.height - pane.stage.height == StudioMetrics.pane.toolbarHeight)
    }

    @Test func theStageOwnsMostOfANormalPaneInBothArrangements() {
        let roomy = StudioSize(width: 1180, height: 820)
        let rail = StudioStageGeometry.resolve(
            pane: roomy, dockHeight: 132,
            arrangement: StudioArrangement.resolve(width: 1180, height: 820), aspect: 1.5)
        #expect(rail.share(of: roomy) >= 0.6)

        let tight = StudioSize(width: 700, height: 760)
        let strip = StudioStageGeometry.resolve(
            pane: tight, dockHeight: 132,
            arrangement: StudioArrangement.resolve(width: 700, height: 760), aspect: 1.5)
        #expect(strip.share(of: tight) >= 0.6)
    }

    @Test func aPictureIsFittedWithinTheRoomTheVerbsAndMarginsLeave() throws {
        let pane = StudioSize(width: 1180, height: 820)
        let arrangement = StudioArrangement.resolve(width: 1180, height: 820)
        for aspect in [1.0, 1.5, 2.0 / 3.0, 16.0 / 9.0, 9.0 / 16.0, 21.0 / 9.0] {
            let result = StudioStageGeometry.resolve(
                pane: pane, dockHeight: 132, arrangement: arrangement, aspect: aspect)
            let picture = try #require(result.picture)
            #expect(abs(picture.width / picture.height - aspect) < 0.001)
            #expect(picture.width <= result.stage.width - 48 + 0.001)
            #expect(picture.height <= result.stage.height - 48 - 52 + 0.001)
        }
    }

    @Test func theSketchAndThePictureLandInTheSameRectangle() throws {
        let pane = StudioSize(width: 1180, height: 820)
        let arrangement = StudioArrangement.resolve(width: 1180, height: 820)
        let ratio = ImageGenAspect.landscape.ratio
        let asked = Double(ratio.width) / Double(ratio.height)
        let sketch = StudioStageGeometry.resolve(
            pane: pane, dockHeight: 132, arrangement: arrangement, aspect: asked)
        let landed = StudioStageGeometry.resolve(
            pane: pane, dockHeight: 132, arrangement: arrangement, aspect: 3.0 / 2.0)
        #expect(sketch == landed)
    }

    @Test func aLongShelfKeepsOnlyWhatIsNearTheEyeDecoded() {
        let top = StudioShelfWindow.visible(offset: 0, viewport: 600, pitch: 96, count: 400)
        let middle = StudioShelfWindow.visible(offset: 19_200, viewport: 600, pitch: 96, count: 400)
        #expect(top.lowerBound == 0)
        #expect(top.count < 20)
        #expect(middle.count < 24)
        #expect(middle.contains(200))
        #expect(StudioShelfWindow.visible(offset: 0, viewport: 600, pitch: 96, count: 0).isEmpty)
        #expect(StudioShelfWindow.visible(offset: 0, viewport: 600, pitch: 0, count: 5).isEmpty)
    }

    @Test func everyChipIsReadAsItsLabelAndItsValue() {
        let slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "arch"))
        let chips = StudioChips.image(for: slot, sighting: nil)
        #expect(chips.map(\.id).prefix(4) == [.engine, .aspect, .size, .detail])
        #expect(chips[0].accessibility == "Engine, Quality")
        #expect(chips[1].accessibility == "Aspect, 1:1")
        #expect(chips.first(where: { $0.id == .seed })?.accessibility == "Seed, rolls")
        #expect(chips.map(\.id).contains(.craft))
    }

    @Test func aPictureInHandTakesItsShapeFromThePictureAndSaysSo() {
        var slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "arch"))
        slot.attach(ImageGenReference(path: "/tmp/ref.png"))
        let chips = StudioChips.image(for: slot, sighting: nil)
        #expect(chips.first(where: { $0.id == .aspect })?.isEnabled == false)
        #expect(chips.first(where: { $0.id == .size })?.isEnabled == false)
        #expect(chips.first(where: { $0.id == .reference })?.isOn == true)
    }

    @Test func theEngineChipWearsTheMissingFilesWarningOnlyForARealLook() {
        let slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "arch"))
        let missing = ImageGenSighting(
            host: "arch:8188", reachable: true,
            missingModels: ["diffusion_models/qwen_image_2.1_int8_convrot.safetensors"])
        let asleep = ImageGenSighting(host: "arch:8188", reachable: false)
        #expect(StudioChips.image(for: slot, sighting: missing).first?.warning != nil)
        #expect(StudioChips.image(for: slot, sighting: asleep).first?.warning == nil)
        #expect(StudioChips.image(for: slot, sighting: nil).first?.warning == nil)
    }

    @Test func theMachinePillSaysOnlyWhatTheLastLookSaw() {
        let well = ImageGenSighting(host: "arch:8188", reachable: true, version: "0.36")
        let pill = StudioMachinePill.image(
            machine: "arch", sighting: well, engine: .quality, painting: false)
        #expect(pill.line == "arch · Quality ready · ComfyUI 0.36")
        #expect(pill.tone == .ready)
        #expect(!pill.breathes)

        let working = StudioMachinePill.image(
            machine: "arch", sighting: well, engine: .quality, painting: true)
        #expect(working.breathes)
        #expect(working.state == pill.state)

        let unknown = StudioMachinePill.image(
            machine: "arch", sighting: nil, engine: .quality, painting: false)
        #expect(unknown.line == "arch")
        #expect(unknown.tone == .unknown)

        let none = ImageGenSighting(
            host: "arch:8188", reachable: true,
            missingModels: ImageGenModelFile.all.map(\.path))
        let bare = StudioMachinePill.image(
            machine: "arch", sighting: none, engine: .quality, painting: false)
        #expect(bare.tone == .danger)
        #expect(bare.state == "No engine has all its files")

        let klein = ImageGenSighting(
            host: "arch:8188", reachable: true,
            missingModels: ImageGenModelFile.all.filter { $0.engine != .fast }.map(\.path))
        let partial = StudioMachinePill.image(
            machine: "arch", sighting: klein, engine: .quality, painting: false)
        #expect(partial.state == "Fast only — Quality files missing")
        #expect(partial.tone == .danger)
    }

    @Test func theTwoPassesFillTheirOwnSegments() {
        #expect(StudioProgress.passes(running: "unet", step: 0, steps: 0) == [0, 0])
        #expect(StudioProgress.passes(running: "pass1", step: 3, steps: 8) == [0.375, 0])
        #expect(StudioProgress.passes(running: "up", step: 8, steps: 8) == [1, 0])
        #expect(StudioProgress.passes(running: "pass2", step: 1, steps: 4) == [1, 0.25])
        #expect(StudioProgress.passes(running: "save", step: 4, steps: 4) == [1, 1])
        #expect(StudioProgress.passes(running: "mystery", step: 1, steps: 2) == nil)
        #expect(StudioProgress.passes(running: nil, step: 1, steps: 2) == nil)
        #expect(StudioProgress.passes(running: "pass1", step: 99, steps: 8) == [1, 0])
    }
}
