import Foundation
import Testing

@testable import TailscodeCore

/// The prompt helper's own half: what it is called, and what the studio does with an answer that is not
/// the JSON it asked for.
struct ImageGenEnhancerTests {
    @Test func aHelperIsNamedByItsModelAndItsMachine() {
        let helper = ImageGenHelper(address: "http://127.0.0.1:8081/", model: "qwen3-4b-instruct-gguf")
        #expect(helper.address == "http://127.0.0.1:8081", "a trailing slash is not an address")
        #expect(helper.displayHost == "127.0.0.1:8081")
        #expect(helper.chip.count <= 18)
        #expect(helper.enabled)
    }

    /// The studio asks for one JSON object; a model that wraps it, or ignores the format and
    /// writes the paragraph anyway, is still answering.
    @Test("a paragraph survives an object that is not quite JSON")
    func brokenExpansion() throws {
        let words = Array(repeating: "stone", count: ImageGenBrief.thinWordCount).joined(separator: " ")
        let bare = try #require(
            ImageGenBrief.readExpansion("{\"rewritten_prompt\": \"A board reads \"OPEN\", \(words).\", \"wh_ratio\": \"1:1\"}"))
        #expect(bare.prompt == "A board reads \"OPEN\", \(words).")
        #expect(bare.aspect == ImageGenBrief.aspect(forRatio: "1:1"))
        let lines = try #require(
            ImageGenBrief.readExpansion("{\n\"wh_ratio\": \"3:2\",\n\"rewritten_prompt\": \"A tower.\n\(words)\"\n}\n```"))
        #expect(lines.prompt == "A tower.\n\(words)")
        #expect(lines.aspect == ImageGenBrief.aspect(forRatio: "3:2"))
        #expect(ImageGenBrief.readExpansion("{\"rewritten_prompt\": \"A caf\\u00e9, \(words)")?.prompt == "A café, \(words)")
        #expect(ImageGenBrief.readExpansion("{\"rewritten_prompt\": \"A tower") == nil)
    }

    @Test func anAnswerIsReadWhateverItIsWrappedIn() throws {
        let fenced = """
            ```json
            {"rewritten_prompt": "The image is a wide photograph of a fox.", "wh_ratio": "21:9"}
            ```
            """
        let read = try #require(ImageGenBrief.readExpansion(fenced))
        #expect(read.aspect == .wide)
        #expect(ImageGenBrief.readExpansion("{\"wh_ratio\": \"1:1\"}") == nil)
    }

    @Test func theHelperWritesToTheSameRulesTheStudioTeaches() {
        let system = ImageGenEnhancer.systemPrompt
        #expect(system.contains("rewritten_prompt"))
        #expect(system.contains("wh_ratio"))
        #expect(system.lowercased().contains("lighting"))
        #expect(system.contains("21:9"), "every shape the chips offer must be nameable")
        #expect(system.contains("9:16"))
        for ratio in ["1:1", "3:2", "2:3", "16:9", "9:16", "21:9"] {
            #expect(ImageGenBrief.aspect(forRatio: ratio) != nil)
        }
    }

    @Test func aHelperRemembersTheNameItWasListedUnder() throws {
        let helper = ImageGenHelper(
            address: "http://box:8081", model: "qwen38-nvfp4", label: "Qwen 3.8 27B · NVFP4")
        let data = try JSONEncoder().encode(helper)
        let back = try JSONDecoder().decode(ImageGenHelper.self, from: data)
        #expect(back.label == "Qwen 3.8 27B · NVFP4")
        #expect(back.name == "Qwen 3.8 27B")
        let old = Data("{\"address\":\"http://box:8081\",\"model\":\"qwen3-4b-instruct-gguf\",\"enabled\":true}".utf8)
        let legacy = try JSONDecoder().decode(ImageGenHelper.self, from: old)
        #expect(legacy.label == nil)
        #expect(legacy.name == "qwen3-4b-instruct-gguf")
    }
}

/// The streamed half: the paragraph read out of a JSON object that is still being written, the
/// context the helper is handed, and the card's own words.
struct ImageGenRewriteTests {
    @Test func theParagraphIsReadWhileTheObjectIsStillOpen() {
        #expect(ImageGenBrief.partialExpansion("") == "")
        #expect(ImageGenBrief.partialExpansion("{") == "")
        #expect(ImageGenBrief.partialExpansion("{\"rewritten_pro") == "")
        #expect(ImageGenBrief.partialExpansion("{\"rewritten_prompt\": \"") == "")
        #expect(ImageGenBrief.partialExpansion("{\"rewritten_prompt\": \"A wide photo") == "A wide photo")
        #expect(
            ImageGenBrief.partialExpansion("{\"rewritten_prompt\": \"A sign reads \\\"OPEN\\\" and")
                == "A sign reads \"OPEN\" and")
        #expect(
            ImageGenBrief.partialExpansion("{\"rewritten_prompt\": \"Done.\", \"wh_ratio\": \"3:2\"}")
                == "Done.")
        #expect(ImageGenBrief.partialExpansion("{\"rewritten_prompt\": \"Half an escape\\") == "Half an escape")
        #expect(ImageGenBrief.partialExpansion("{\"rewritten_prompt\": \"caf\\u00e9\"}") == "café")
        #expect(ImageGenBrief.partialExpansion("```json\n{\"rewritten_prompt\": \"Fenced") == "Fenced")
    }

    @Test func aModelThatWritesProseIsShownAsItWrites() {
        #expect(ImageGenBrief.partialExpansion("A wide realistic photograph of a fox") == "A wide realistic photograph of a fox")
        #expect(ImageGenBrief.partialExpansion("<think>hmm") == "")
        #expect(ImageGenBrief.partialExpansion("<think>hmm</think>\n{\"rewritten_prompt\": \"After") == "After")
        #expect(ImageGenBrief.stripThinking("<think>a</think>b<think>c") == "b")
        let read = ImageGenBrief.readExpansion("<think>plan</think>{\"rewritten_prompt\": \"Ok.\", \"wh_ratio\": \"9:16\"}")
        #expect(read?.prompt == "Ok.")
        #expect(read?.aspect == .tall)
    }

    @Test func theHelperIsToldWhatTheBriefDoesNotSay() {
        let chosen = ImageGenRewriteContext(engine: .quality, aspect: .wide, referenceCount: 0, negative: "text, watermark")
        let ask = ImageGenBrief.expansionAsk("cat astronaut", context: chosen)
        #expect(ask.contains("The request: cat astronaut"))
        #expect(ask.contains("Qwen Image 2.1"))
        #expect(ask.contains("already chosen: 21:9"))
        #expect(ask.contains("wh_ratio \"21:9\""))
        #expect(ask.contains("text, watermark"))
        #expect(ask.contains("rewritten_prompt"))

        let edit = ImageGenBrief.expansionAsk(
            "make <image1> wear the hat from <image2>",
            context: ImageGenRewriteContext(engine: .fast, aspect: .wide, referenceCount: 2))
        #expect(edit.contains("<image1>, <image2>"))
        #expect(!edit.contains("already chosen"), "an edit takes its shape from the picture")
        #expect(edit.contains("Klein"))

        let free = ImageGenBrief.expansionAsk("a fox", context: ImageGenRewriteContext())
        #expect(!free.contains("already chosen"))
        #expect(!free.contains("Keep out of the frame"))
        #expect(ImageGenBrief.expansionAsk("a fox") == free)
    }

    @Test func aRevisionCarriesTheParagraphAndTheInstruction() {
        let context = ImageGenRewriteContext(
            instruction: "more dramatic light", previous: "A wide photograph of a fox in flat noon light.")
        #expect(context.isRevision)
        let ask = ImageGenBrief.expansionAsk("fox", context: context)
        #expect(ask.contains("Instruction: more dramatic light"))
        #expect(ask.contains("Previous description: A wide photograph"))
        #expect(ask.contains("The original request: fox"))
        #expect(!ask.contains("Rules: open by naming"))
        #expect(!ImageGenRewriteContext(instruction: "  ", previous: "x").isRevision)
        #expect(!ImageGenRewriteContext(instruction: "x", previous: nil).isRevision)
    }

    @Test func theSlotTellsTheHelperItsOwnDecisions() {
        var slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "box"))
        slot.setEngine(.quality)
        slot.setAspect(.wide)
        slot.setNegative("blur")
        #expect(slot.rewriteContext(aspectChosen: true).aspect == .wide)
        #expect(slot.rewriteContext(aspectChosen: false).aspect == nil)
        #expect(slot.rewriteContext(aspectChosen: true).negative == "blur")
        slot.setEngine(.fast)
        #expect(slot.rewriteContext(aspectChosen: true).negative == "", "Klein reads no avoid list")
        slot.hold(ImageGenReference(path: "/tmp/a.png"))
        #expect(slot.rewriteContext(aspectChosen: true).aspect == nil, "an edit takes its shape from the picture")
        #expect(slot.rewriteContext(aspectChosen: true).referenceCount == 1)
    }

    @Test func theCardSaysWhoIsWritingAndWhatLanded() {
        let helper = ImageGenHelper(address: "http://box:8081", model: "qwen38-nvfp4", label: "Qwen 3.8 27B · NVFP4")
        var draft = ImageGenRewriteDraft(original: "fox", helper: helper)
        #expect(draft.isWriting)
        #expect(!draft.isUsable)
        #expect(draft.headline == "Writing with Qwen 3.8 27B on box:8081…")
        draft.written = "A wide photograph of a fox on a ridge"
        #expect(draft.headline == "Writing with Qwen 3.8 27B · 9 words…")
        draft.phase = .landed
        draft.aspect = .landscape
        #expect(draft.isUsable)
        #expect(draft.headline == "Rewritten by Qwen 3.8 27B · 9 words · 3:2")
        draft.phase = .failed("The prompt helper is not answering")
        #expect(draft.headline == "The prompt helper is not answering")
        #expect(!draft.isUsable)
    }
}

/// The socket's binary half: a sketch after every step, read out of ComfyUI's own framing.
struct ImageGenPreviewTests {
    private func frame(event: UInt32, kind: UInt32, body: [UInt8]) -> Data {
        var data = Data()
        for value in [event, kind] {
            data.append(contentsOf: [
                UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        data.append(contentsOf: body)
        return data
    }

    @Test func aPreviewFrameIsReadByItsEventAndItsEncoding() throws {
        let jpeg = try #require(ImageGenPreviewFrame.read(frame(event: 1, kind: 1, body: [0xFF, 0xD8, 0xFF])))
        #expect(jpeg.encoding == .jpeg)
        #expect(jpeg.bytes == Data([0xFF, 0xD8, 0xFF]))
        let png = try #require(ImageGenPreviewFrame.read(frame(event: 1, kind: 2, body: [0x89, 0x50])))
        #expect(png.encoding == .png)
        #expect(ImageGenPreviewFrame.read(frame(event: 3, kind: 1, body: [1])) == nil, "a text event is not a picture")
        #expect(ImageGenPreviewFrame.read(frame(event: 1, kind: 9, body: [1])) == nil)
        #expect(ImageGenPreviewFrame.read(frame(event: 1, kind: 1, body: [])) == nil)
        #expect(ImageGenPreviewFrame.read(Data([0, 0, 0, 1])) == nil)
    }

    @Test func aFrameFrontedByMetadataIsReadPastIt() throws {
        let meta = Data("{\"node_id\":\"3\"}".utf8)
        var data = Data([0, 0, 0, 4])
        data.append(contentsOf: [0, 0, 0, UInt8(meta.count)])
        data.append(meta)
        data.append(contentsOf: [0, 0, 0, 1, 0xFF, 0xD8])
        let read = try #require(ImageGenPreviewFrame.read(data))
        #expect(read.encoding == .jpeg)
        #expect(read.bytes == Data([0xFF, 0xD8]))
        var short = Data([0, 0, 0, 4, 0, 0, 0, 200])
        short.append(meta)
        #expect(ImageGenPreviewFrame.read(short) == nil, "a length past the end is not a frame")
    }

    /// Linux Foundation hands a socket message over in sixteen-kilobyte pieces, each as if it
    /// were a message: the sketch is whole only once its encoding's end marker has arrived.
    @Test func aSketchSplitAcrossPiecesIsHandedOverWholeAndOnce() throws {
        var assembler = ImageGenPreviewAssembler()
        let whole = frame(event: 1, kind: 1, body: [0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9])
        let direct = assembler.feed(whole)
        #expect(direct?.bytes == Data([0xFF, 0xD8, 1, 2, 3, 0xFF, 0xD9]))

        #expect(assembler.feed(frame(event: 1, kind: 1, body: [0xFF, 0xD8, 1, 2])) == nil)
        #expect(assembler.feed(Data([3, 4, 5])) == nil)
        let joined = assembler.feed(Data([6, 0xFF, 0xD9]))
        #expect(joined?.encoding == .jpeg)
        #expect(joined?.bytes == Data([0xFF, 0xD8, 1, 2, 3, 4, 5, 6, 0xFF, 0xD9]))
        #expect(assembler.feed(Data([9, 9])) == nil, "a stray piece with nothing pending is not a picture")

        let iend: [UInt8] = [0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]
        #expect(assembler.feed(frame(event: 1, kind: 2, body: [0x89, 0x50, 0x4E, 0x47])) == nil)
        let png = assembler.feed(Data([0, 0, 0, 0] + iend))
        #expect(png?.encoding == .png)
        #expect(ImageGenPreviewAssembler.isComplete(Data([0xFF, 0xD8, 0xFF]), encoding: .jpeg) == false)
    }
}
