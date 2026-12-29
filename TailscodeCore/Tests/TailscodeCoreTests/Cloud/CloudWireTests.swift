import Foundation
import Testing

@testable import TailscodeCore

@Suite("What the cloud is asked and what it answers")
struct CloudWireTests {
    private static let made = """
        {"created":1,"data":[{"url":"https://x.dev/r2/a.jpg"}],"picture":{"key":"k","counted":4,"model":"standard",\
        "maker":"Google","resolution":"4K","kept_until":"2026-12-30T10:00:00Z"}}
        """

    private func answer(_ status: Int, _ body: String) -> CloudAnswer {
        CloudWire.answer(status, Data(body.utf8), asked: .twoK)
    }

    @Test("A stream is read by how it ended")
    func stream() {
        let working = "event: started\ndata: {}\n\n: working\n\n: working\n\n"
        let done = working + "event: completed\ndata: \(Self.made)\n\n"
        guard case .painted(let painted) = answer(200, done) else { return #expect(Bool(false)) }
        #expect(painted.maker == "Google" && painted.counted == 4 && painted.size == .fourK)
        #expect(answer(200, Self.made) == .painted(painted))
        let best = Self.made.replacingOccurrences(of: "\"4K\"", with: "\"Max\"").replacingOccurrences(of: ":4,", with: ":0,")
        guard case .painted(let free) = answer(200, best) else { return #expect(Bool(false)) }
        #expect(free.size == .max && free.counted == 0, "asked after by its name alone, it still says what it was")
        #expect(answer(200, working) == .silent, "one that was cut off says nothing, and is asked after")
        let no = """
            event: error\r\ndata: {"status":400,"error":{"message":"m","code":"moderation_blocked","reason":"violence"}}\r\n\r\n
            """
        #expect(answer(200, working + no) == .refused(CloudRefusal(.words, reason: "violence", detail: "m")))
    }

    @Test(
        "Every code the server has means one thing here",
        arguments: [
            (400, "moderation_blocked", CloudRefusal.Kind.words), (422, "no_image", .unclear),
            (403, "cloud_closed", .closed), (429, "cloud_full", .full), (429, "picture_limit", .limit),
            (402, "insufficient_credits", .short), (403, "consent_needed", .consent), (403, "device_unknown", .device),
            (503, "guard_unavailable", .check), (503, "provider_unavailable", .down), (410, "picture_gone", .gone),
            (409, "key_reused", .other), (451, "unavailable_in_region", .away), (400, "invalid_request", .wrong), (413, "too_large", .wrong),
        ])
    func codes(status: Int, code: String, kind: CloudRefusal.Kind) {
        let answer = answer(status, #"{"error":{"message":"m","code":"\#(code)","until":"2026-12-30T00:00:00Z","balance":3}}"#)
        guard case .refused(let refusal) = answer else { return #expect(Bool(false), "\(code)") }
        #expect(refusal.kind == kind && refusal.left == 3)
        #expect(refusal.until == Date(timeIntervalSince1970: 1_798_588_800))
        #expect(!refusal.title.isEmpty && !refusal.sentence().isEmpty)
    }

    @Test("What says nothing about the picture is not taken for an ending")
    func passing() {
        #expect(answer(409, #"{"error":{"message":"m","code":"still_painting"}}"#) == .stillPainting)
        #expect(answer(429, #"{"error":{"message":"m","code":"already_painting"}}"#) == .busy)
        #expect(answer(404, #"{"error":{"message":"m","code":"not_found"}}"#) == .unknown)
        #expect(answer(502, "<html>") == .silent)
        #expect(answer(429, #"{"error":{"message":"m","code":"rate_limited"}}"#) == .silent)
    }

    @Test("A request says what the catalog can do, and an edit keeps its shape")
    func body() throws {
        let model = try #require(CloudBench.catalog.model)
        func body(_ order: CloudOrder, _ pictures: [CloudAttachment] = []) throws -> [String: Any] {
            let data = try CloudWire.body(order, model: model, pictures: pictures)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let wide = try body(CloudOrder(name: "n", words: "w", aspect: .wide, size: .fourK, cutout: true))
        #expect(wide["aspect_ratio"] as? String == "16:9", "a shape it does not have gives way to the nearest")
        #expect(wide["background"] == nil, "4K is not painted on transparency")
        #expect(wide["resolution"] as? String == "4K" && wide["n"] as? Int == 1 && wide["model"] as? String == "standard")
        #expect(wide["image"] == nil)
        let edit = try body(
            CloudOrder(name: "n", words: "w", aspect: nil, size: .oneK, cutout: true),
            [CloudAttachment(mime: "image/jpeg", data: Data([1, 2, 3]))])
        #expect(edit["aspect_ratio"] as? String == "auto" && edit["background"] as? String == "transparent")
        #expect(edit["image"] as? [String] == ["data:image/jpeg;base64,AQID"])
        let best = try body(CloudOrder(name: "n", words: "w", aspect: .square, size: .max))
        #expect(best["model"] as? String == "max" && best["resolution"] == nil, "Max is a model of its own and has one size")
    }

    @Test("The catalog is read for its sizes, and an empty one takes Cloud away")
    func catalog() throws {
        let json = """
            {"models":[{"id":"standard","name":"Standard","makes":"picture","price":1,"references":6,"sketches":false,"seconds":11,
            "controls":[{"id":"resolution","options":[{"value":"1K","price":1,"seconds":11},{"value":"2K","price":2,"seconds":15},
            {"value":"4K","price":4,"seconds":23,"narrows":{"count":[1],"background":["auto"]}},{"value":"8K","price":9}]},
            {"id":"shape","wire":"aspect_ratio","options":[{"value":"auto"},{"value":"1:1"},{"value":"16:9"}]},
            {"id":"count","wire":"n","options":[{"value":1},{"value":2}]},
            {"id":"background","options":[{"value":"auto"},{"value":"transparent"}]},{"id":"mood"}]},
            {"id":"max","makes":"picture","price":5,"references":6,"seconds":48,"controls":[{"id":"background","options":[
            {"value":"auto"},{"value":"transparent"}]}]}]}
            """
        let model = try #require(try CloudCatalog.read(Data(json.utf8)).model)
        #expect(model.id == "standard" && model.sizes.map(\.size) == [.oneK, .twoK, .fourK, .max])
        #expect(model.sizes.map(\.counts) == [1, 2, 4, 5] && model.sizes.map(\.seconds) == [11, 15, 23, 48])
        #expect(model.sizes.map(\.takesCutout) == [true, true, false, true])
        #expect(model.aspects == [.square, .screen] && model.references == 6)
        #expect(try !CloudCatalog.read(Data(#"{"models":[]}"#.utf8)).isOffered)
        let alone = try CloudCatalog.read(Data(#"{"models":[{"id":"max","price":5}]}"#.utf8))
        #expect(!alone.isOffered, "Max stands beside the ordinary sizes and never in their place")
    }

    @Test("The standing is read whole, with dates as fine as the server writes them")
    func standing() throws {
        let json = """
            {"balance":714,"currency":"credits","pictures":{"open":true,"balance":8,"bought":8,
            "plan":{"left":26,"cap":60,"monthly":20,"next_at":"2027-01-14T09:30:00.123456Z"},"free":5,"welcome":"none",
            "consent":1,"consent_asked":1,"closed":null,"full_until":null,"packs":true}}
            """
        let standing = try #require(try CloudStanding.read(Data(json.utf8)))
        #expect(standing.left == 34 && standing.plan?.nextAt != nil && standing.freeLeft == nil && standing.hasAgreed)
        #expect(CloudWords.left(standing).contains("34") && !standing.maxFree)
        let new = try CloudStanding.read(
            Data(#"{"pictures":{"open":true,"balance":5,"free":5,"welcome":"given","max_free":true}}"#.utf8))
        #expect(new?.maxFree == true && new?.freeLeft == 5)
        let one = try CloudStanding.read(
            Data(#"{"pictures":{"open":true,"balance":0,"free":0,"welcome":"given","max_free":true}}"#.utf8))
        #expect(one?.hasOnlyFreeMax == true && one?.freeLeft == nil)
        #expect(try CloudStanding.read(Data(#"{"balance":3,"currency":"credits"}"#.utf8)) == nil)
    }

    @Test("A picture's size is read off a JPEG as off a PNG, and never past its end")
    func heads() {
        let jpeg = PretendCloud.jpeg(width: 5440, height: 3060)
        #expect(PictureHead.dimensions(jpeg)! == (5440, 3060) && PictureHead.suffix(jpeg) == "jpg")
        for cut in 0..<jpeg.count { _ = PictureHead.dimensions(jpeg.prefix(cut)) }
        #expect(PictureHead.dimensions(Data([0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xFF, 0, 0, 0, 0, 0, 0])) == nil)
        #expect(PictureHead.suffix(Data(PNGHead.signature)) == "png")
    }
}
