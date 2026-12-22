import Foundation
import Testing

@testable import TailscodeCore

@Suite struct ImageGenStudioWordsTests {
    @Test func countNudgesOnlyTheEngineTrainedBehindARewriter() {
        #expect(ImageGenStudioWords.countLine(words: 3, engine: .quality).contains("paragraph"))
        #expect(ImageGenStudioWords.countLine(words: 3, engine: .turbo).contains("paragraph"))
        #expect(!ImageGenStudioWords.countLine(words: 3, engine: .fast).contains("paragraph"))
        #expect(!ImageGenStudioWords.countLine(words: 40, engine: .quality).contains("paragraph"))
        #expect(ImageGenStudioWords.countLine(words: 1, engine: .fast) == "1 word")
    }

    @Test func clockReadsMinutesAndTheQueue() {
        let started = Date(timeIntervalSinceNow: -81)
        #expect(ImageGenStudioWords.clockLine(since: started, ahead: 0) == "1:21 · behind nobody")
        #expect(ImageGenStudioWords.clockLine(since: started, ahead: 2).hasSuffix("behind 2 renders"))
        #expect(ImageGenStudioWords.clockLine(since: nil, ahead: nil) == "")
    }

    @Test func aSavedFileIsNamedByItsWords() {
        let item = ImageGenLibraryItem(filename: "tailscode_20261222-030652-afcd9ede_00001_.webp")
        func name(_ words: String?) -> String {
            ImageGenFacts.fileName(
                for: item, facts: ImageGenLibraryFacts(recipe: ComfyRecipe(prompt: words)))
        }
        #expect(name("A lighthouse, at dusk: waves breaking over the rocks") == "a-lighthouse-at-dusk-waves-breaking.webp")
        #expect(name("  …  ") == item.filename && name(nil) == item.filename)
        #expect(ImageGenFacts.fileName(for: item, facts: nil) == item.filename)
    }

    @Test func aHeldPhotoIsCalledByItsNameOnlyWhereSomebodyGaveItOne() {
        func hint(_ reference: ImageGenReference) -> String { ImageGenWords.referenceHint(reference) }
        #expect(hint(ImageGenReference(path: "/tmp/IMG_2031.jpg")).contains("IMG_2031.jpg"))
        let painted = ImageGenLibraryItem(filename: "tailscode_20261222-030652-afcd9ede_00001_.png")
        for unnamed in [
            ImageGenReference(path: "", kept: painted), ImageGenReference(path: "/tmp/paste-00ab12.png"),
            ImageGenReference(path: "/x/quality/draw-1797908686-ad2cdd.png"),
        ] {
            #expect(hint(unnamed).hasPrefix("Editing this picture"))
        }
    }

    @Test func seedDetailNamesTheHeldNumber() {
        var seed = ImageGenSeed()
        seed.last = 8_841_093_326_571_422_210
        seed.hold()
        #expect(ImageGenStudioWords.holdSeedDetail(seed: seed).hasPrefix("#8841…2210"))
        seed.release()
        #expect(ImageGenStudioWords.holdSeedDetail(seed: seed) == "Every render rolls a new number")
    }
}
