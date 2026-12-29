import Foundation
import Synchronization
import Testing

@testable import TailscodeCore

/// A model that answers what it is told to, and keeps what it was asked.
private final class Pen: BriefDeviceModel {
    let name = "Apple Intelligence"
    let place = "this iPhone"
    let isReady = true
    let sorted: [String]?
    let says: String
    let tongue: BriefLanguage?
    let failure: BriefDeviceFailure?
    private let kept = Mutex<[(system: String, user: String)]>([])

    init(
        sorted: [String]? = ["scene", "wide", "none"], says: String = "A photograph of a quiet harbour at first light.",
        tongue: BriefLanguage? = nil, failure: BriefDeviceFailure? = nil
    ) {
        self.sorted = sorted
        self.says = says
        self.tongue = tongue
        self.failure = failure
    }

    var asked: [(system: String, user: String)] { kept.withLock { $0 } }

    func language(of words: String) -> BriefLanguage? { tongue }

    func warm(system: String) {}

    func choose(system: String, user: String, questions: [BriefQuestion]) async -> [String]? {
        kept.withLock { $0.append((system, user)) }
        return sorted
    }

    func write(system: String, user: String) -> AsyncThrowingStream<String, any Error> {
        kept.withLock { $0.append((system, user)) }
        return AsyncThrowingStream { continuation in
            if let failure { return continuation.finish(throwing: failure) }
            let half = says.prefix(says.count / 2)
            continuation.yield(String(half))
            continuation.yield(says)
            continuation.finish()
        }
    }
}

@Suite("A brief written inside the device")
struct DeviceBriefTests {
    private func written(
        _ words: String, by pen: Pen, context: ImageGenRewriteContext = ImageGenRewriteContext()
    ) async throws -> (prompt: String, aspect: ImageGenAspect?) {
        try await DeviceBriefWriter(model: pen).write(DeviceBrief(brief: words, context: context)) { _ in }
    }

    @Test("A picture from words is sorted first, begins as a photograph and gets the shape that suits it")
    func scene() async throws {
        let pen = Pen(sorted: ["scene", "upright", "none"])
        let read = try await written("cat astronaut", by: pen)
        #expect(read.aspect == .portrait)
        #expect(pen.asked.count == 2)
        #expect(pen.asked[1].system == DeviceBriefPrompt.scene)
        #expect(pen.asked[1].user.contains("Begin with the words \"A photograph of\"."))
        #expect(read.prompt == pen.says)
    }

    @Test("A shape chosen by hand is never followed by another")
    func shape() async throws {
        let read = try await written("cat astronaut", by: Pen(), context: ImageGenRewriteContext(aspect: .square))
        #expect(read.aspect == nil)
    }

    @Test("The style is the person's own words or none", arguments: [
        ("a lighthouse in a storm, oil painting", "oil painting", "oil painting"),
        ("a lighthouse in a storm", "watercolour", nil),
        ("cat astronaut", "cat astronaut", nil),
        ("three balloons", "none", nil),
        ("a poster that says \"Hi\"", "says \"Hi\"", nil),
        ("app icon for a weather app", "app icon", nil),
    ] as [(String, String, String?)])
    func style(idea: String, said: String, kept: String?) {
        #expect(DeviceBriefSorting.read(["scene", "wide", said], of: idea).style == kept)
    }

    @Test("A style the model lost is said again, and one it kept is not")
    func lostStyle() async throws {
        let lost = try await written(
            "old man in a diner, 1970s, kodak", by: Pen(sorted: ["scene", "wide", "1970s, kodak"], says: "An old man sits in a diner of the 1970s with a cup."))
        #expect(lost.prompt == "An old man sits in a diner of the 1970s with a cup. Style: kodak.")
    }

    @Test("Words to be read are copied, and put back where the model left them out", arguments: [
        "poster, big text \"NORTHBOUND COFFEE\"", "Plakat mit „NORTHBOUND COFFEE“", "affiche « NORTHBOUND COFFEE »",
        "poster, big text “NORTHBOUND COFFEE”", "ポスター「NORTHBOUND COFFEE」",
    ])
    func quotes(idea: String) async throws {
        let pen = Pen(sorted: ["design", "upright", "none"], says: "A poster shows a steaming cup on a plain ground.")
        let read = try await written(idea, by: pen)
        #expect(pen.asked[1].system == DeviceBriefPrompt.design(.exactly(["NORTHBOUND COFFEE"])))
        #expect(pen.asked[1].user.contains("\"NORTHBOUND COFFEE\""))
        #expect(read.prompt.hasSuffix("The writing in it reads \"NORTHBOUND COFFEE\"."))
    }

    @Test("What an idea is for is not in the picture", arguments: [
        ("phone wallpaper, calm, blue", "calm, blue"), ("a phone wallpaper of a forest in fog", "a forest in fog"),
        ("Wallpaper for my iPhone: red dunes", "red dunes"), ("snowy peaks at dawn, desktop wallpaper", "snowy peaks at dawn"),
        ("a room with floral wallpaper", "a room with floral wallpaper"), ("phone wallpaper", "phone wallpaper"),
    ])
    func purpose(idea: String, subject: String) {
        #expect(DeviceBriefReading(idea, quoted: [], isEnglish: true).subject == subject)
    }

    @Test("A name is lettered on a design only where the idea plainly gives one", arguments: [
        ("logo for a bakery called Crumb", .exactly(["Crumb"])), ("logo for my gym Iron Bear, minimal", .exactly(["Iron Bear"])),
        ("wedding invitation for Anna and Tom, 12 June", .exactly(["Anna and Tom"])),
        ("tea shop sign that says OPEN", .exactly(["OPEN"])), ("app icon for a weather app", .none),
        ("Sticker of a grumpy frog", .none), ("poster for a jazz festival in Lyon", .perhaps),
        ("logo for a Japanese restaurant", .perhaps), ("logo for my gym iron bear", .perhaps),
    ] as [(String, DeviceBriefReading.Lettering)])
    func names(idea: String, lettering: DeviceBriefReading.Lettering) {
        #expect(DeviceBriefReading(idea, quoted: [], isEnglish: true).lettering == lettering)
    }

    @Test("A name the model left off a logo is put back, and one in a photograph is never lettered")
    func lettered() async throws {
        let logo = Pen(sorted: ["scene", "square", "none"], says: "A loaf of bread is drawn in thick brown lines.")
        #expect(try await written("logo for a bakery called Crumb", by: logo).prompt.hasSuffix("The writing in it reads \"Crumb\"."))
        #expect(logo.asked[1].user.contains("spelled exactly so: \"Crumb\""))
        let portrait = Pen(says: "A photograph of a girl on a green swing.")
        #expect(try await written("my daughter Anna, on a swing", by: portrait).prompt == portrait.says)
        #expect(!portrait.asked[1].user.contains("lettered"))
    }

    @Test("A diagram is not explained by a model that does not know how the thing works")
    func diagram() async throws {
        let pen = Pen(sorted: ["diagram", "wide", "none"])
        let read = try await written("diagram of how a heat pump works", by: pen)
        #expect(pen.asked.count == 1)
        #expect(read.prompt.hasPrefix("Diagram of how a heat pump works. A clear, well laid out diagram"))
    }

    @Test("A long description is put in order and not sorted")
    func full() async throws {
        let pen = Pen()
        _ = try await written(String(repeating: "a red boat ", count: 14), by: pen)
        #expect(pen.asked.map(\.system) == [DeviceBriefPrompt.full])
    }

    @Test("An edit holds the rest of the picture still, and one that lost a picture's mark is the person's own")
    func edit() async throws {
        let context = ImageGenRewriteContext(referenceCount: 2)
        let plain = try await written("make it night", by: Pen(says: "Turn the scene to night under a dark sky."), context: context)
        #expect(plain.prompt == "Turn the scene to night under a dark sky. Everything else stays exactly as it is.")
        let held = Pen(says: "Turn it to night with lit windows. Everything else stays exactly as it is.")
        #expect(try await written("make it night", by: held, context: context).prompt == held.says)
        let lost = try await written(
            "put the hat from <image2> on <image1>", by: Pen(says: "Put the hat on the man and add a soft shadow."), context: context)
        #expect(lost.prompt == "Put the hat from <image2> on <image1>. Everything else stays exactly as it is.")
    }

    @Test("A revision is asked over what was written, in one question")
    func revision() async throws {
        let pen = Pen(says: "A photograph of a small orange cat in a capsule.")
        let context = ImageGenRewriteContext(instruction: "make the cat orange", previous: "A photograph of a small grey cat in a capsule.")
        let read = try await written("cat astronaut", by: pen, context: context)
        #expect(pen.asked.map(\.system) == [DeviceBriefPrompt.revise])
        #expect(pen.asked[0].user.contains("What must change: make the cat orange"))
        #expect(read.prompt == pen.says)
    }

    @Test("A language the model does not read is said and nothing is asked")
    func language() async {
        let pen = Pen(tongue: BriefLanguage(english: "Finnish", isRead: false))
        await #expect(throws: BriefDeviceFailure.language) { try await written("mökki järven rannalla", by: pen) }
        #expect(pen.asked.isEmpty)
        let german = Pen(
            sorted: ["scene", "wide", "Ölgemälde"], says: "An oil painting of a lighthouse in a storm.",
            tongue: BriefLanguage(english: "German", isRead: true))
        let read = try? await written("ein Leuchtturm im Sturm, Ölgemälde", by: german)
        #expect(german.asked.last?.user.contains("Begin with the English word for Ölgemälde.") == true)
        #expect(german.asked.last?.user.contains("The user writes in German.") == true)
        #expect(read?.prompt == german.says)
    }

    @Test("The marks an older model writes for a quotation mark, its headings and its blank lines are gone")
    func plain() {
        #expect(DeviceBriefWriter.plain("A sign <ctrl46>Open<ctrl46>.\n\n**Light** falls. ") == "A sign \"Open\". Light falls.")
    }

    @Test("Avoided things and the clip's own facts are told, and a clip suggests no shape")
    func clip() async throws {
        let pen = Pen(says: "The camera holds still on a dog that runs over wet sand.")
        let brief = DeviceBrief(
            words: "a dog on a beach", making: .clip(seconds: 5, opensOnPicture: true, soundIsWritten: true), hasShape: true,
            avoid: "people")
        let read = try await DeviceBriefWriter(model: pen).write(brief) { _ in }
        #expect(read.aspect == nil)
        let user = pen.asked[0].user
        #expect(user.contains("The clip lasts 5 seconds.") && user.contains("begins on a picture"))
        #expect(user.contains("Leave the last sentence out") && user.contains("Never mention this, it must not be there: people"))
    }

    @Test("Nothing in the rules is an example a small model could hand back")
    func rules() {
        for rules in [
            DeviceBriefPrompt.scene, DeviceBriefPrompt.design(.none), DeviceBriefPrompt.design(.perhaps), DeviceBriefPrompt.full, DeviceBriefPrompt.revise, DeviceBriefPrompt.clip,
        ] {
            #expect(!rules.lowercased().contains("example"))
            #expect(!rules.contains("\""))
            #expect(rules.count < 1_400)
        }
    }
}

@Suite("Who writes a brief out")
struct BriefWritersTests {
    private let device = ImageGenHelper(address: ImageGenHelper.onDevice, model: ImageGenHelper.onDevice, label: "Apple Intelligence")
    private let filed = ImageGenHelper(address: "http://arch:8081", model: "qwen", chosenByHand: true)

    private func order(_ filed: ImageGenHelper?, _ device: ImageGenHelper?, _ choice: BriefWriters.Choice?, inCloud: Bool) -> [ImageGenHelper] {
        BriefWriters.order(filed: filed, device: device, choice: choice, inCloud: inCloud)
    }

    @Test("Without a choice the device writes for the cloud and the person's own model for their own computer")
    func standard() {
        #expect(order(filed, device, nil, inCloud: true) == [device, filed])
        #expect(order(filed, device, nil, inCloud: false) == [filed, device])
        #expect(order(nil, device, nil, inCloud: false) == [device])
        #expect(order(filed, nil, nil, inCloud: true) == [filed])
        #expect(order(nil, nil, nil, inCloud: true).isEmpty)
    }

    @Test("A choice holds wherever the picture is painted, and one that is switched off is not asked")
    func chosen() {
        #expect(order(filed, device, .machine, inCloud: true) == [filed, device])
        #expect(order(filed, device, .device, inCloud: false) == [device, filed])
        var off = filed
        off.enabled = false
        #expect(order(off, device, .machine, inCloud: false) == [device])
    }

    @Test("The model inside the device is never filed as the person's own")
    func neverFiled() {
        let before = ImageGenStore.helper()
        ImageGenStore.remember(helper: device)
        #expect(ImageGenStore.helper() == before)
    }
}
