import Foundation
import Testing

@testable import TailscodeCore

@Suite("A computer and the cloud, both at hand")
struct CloudPairTests {
    private func home(_ name: String, _ words: String, references: [ImageGenReference] = []) -> CloudPair.Side {
        let ask = ImageGenAsk(prompt: words, references: references)
        return CloudPair.Side(
            .made(
                ImageGenPicture(
                    path: "/here/\(name).png", prompt: words, engine: .quality, mode: ask.mode, aspect: .square, seconds: 1,
                    seed: 1, remoteName: "\(name).png", ask: ask, machine: "arch")), ask: ask)
    }

    private func cloud(_ name: String, _ ask: ImageGenAsk) -> CloudPair.Side {
        CloudPair.Side(
            .made(
                ImageGenPicture(
                    path: "/cloud/\(name).jpg", prompt: ask.prompt, engine: .quality, mode: ask.mode, aspect: .square,
                    seconds: 1, seed: 1, ask: ask, machine: ImageGenEndpoint.cloud.address,
                    cloud: CloudMade(tile: name, maker: "Google", model: "m", size: ask.cloud ?? .oneK, counted: 1))),
            ask: ask)
    }

    @Test("A draft and the picture finished from it find each other, before any other of the same words")
    func finished() throws {
        let draft = home("draft", "a fox")
        let ask = try #require(draft.ask)
        let finished = cloud("finished", ask.finishing(draft.exhibit.reference(), at: .twoK))
        let afresh = cloud("afresh", ask.inCloud(.oneK))
        #expect(CloudPair.other(of: draft, on: [afresh, finished])?.id == "finished")
        #expect(CloudPair.other(of: finished, on: [home("other", "a fox"), draft])?.id == draft.exhibit.id)
        #expect(CloudPair.other(of: finished, on: [home("other", "a fox")]) == nil, "never another picture of the same words")
    }

    @Test("A cloud picture made larger is paired with the one it was made from")
    func larger() throws {
        let small = cloud("small", ImageGenAsk(prompt: "a fox").inCloud(.oneK))
        let large = cloud("large", try #require(small.ask).finishing(small.exhibit.reference(), at: .fourK))
        #expect(CloudPair.other(of: small, on: [large, small])?.id == "large")
        #expect(CloudPair.other(of: large, on: [large, small])?.id == "small")
    }

    @Test("Two of the same words are a pair only where each painter made one, from the same pictures")
    func alike() {
        let start = ImageGenReference(path: "/here/start.png")
        let mine = home("mine", "a fox")
        #expect(CloudPair.other(of: mine, on: [cloud("c", ImageGenAsk(prompt: "a fox").inCloud(.oneK))])?.id == "c")
        #expect(CloudPair.other(of: mine, on: [cloud("c", ImageGenAsk(prompt: "a cat").inCloud(.oneK))]) == nil)
        #expect(CloudPair.other(of: mine, on: [mine, home("again", "a fox")]) == nil)
        let edit = cloud("c", ImageGenAsk(prompt: "a fox", references: [start]).inCloud(.oneK))
        #expect(CloudPair.other(of: mine, on: [edit]) == nil)
        #expect(CloudPair.other(of: home("edited", "a fox", references: [start]), on: [edit])?.id == "c")
    }

    @Test("What is finished leaves as the one picture and says to keep it, and goes back to a computer as an edit")
    func words() {
        let draft = ImageGenReference(path: "/here/draft.png")
        let ask = ImageGenAsk(
            prompt: "a fox", negative: "snow", references: [ImageGenReference(path: "/here/a.png"), draft])
        let finishing = ask.finishing(draft, at: .fourK)
        #expect(finishing.isFinishing && finishing.references == [draft] && finishing.prompt == "a fox")
        #expect(finishing.cloudWords.hasSuffix("a fox" + CloudWords.leavingOut("snow")))
        #expect(finishing.cloudWords.count > ask.inCloud(.fourK).cloudWords.count)
        #expect(!finishing.onMachine.isFinishing && finishing.onMachine.finishes == nil)
        #expect(ask.inCloud(.oneK).cloudWords == "a fox" + CloudWords.leavingOut("snow"))
    }

    @Test("An ask written down before finishing existed is read as it was")
    func older() throws {
        let old = ImageGenAsk(prompt: "a fox").inCloud(.oneK)
        let written = try JSONEncoder().encode(old)
        #expect(!String(decoding: written, as: UTF8.self).contains("finishes"))
        #expect(try JSONDecoder().decode(ImageGenAsk.self, from: written) == old)
    }

    @Test("The order that leaves carries the instruction, and the picture keeps its own words")
    func order() async throws {
        let bench = CloudBench(PretendCloud())
        defer { bench.clear() }
        let ask = ImageGenAsk(prompt: "a fox").finishing(ImageGenReference(path: "/here/draft.png"), at: .twoK)
        bench.queue.ask(ask, seeds: [1], on: .cloud, owner: ImageGenQueue.mainOwner)
        for _ in 0..<100 where bench.shelf.pictures.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
        let order = try #require(await bench.cloud.orders.first)
        #expect(order.words == ask.cloudWords && order.aspect == nil && order.references.count == 1)
        let landed = try #require(bench.shelf.pictures.first)
        #expect(landed.prompt == "a fox" && landed.ask?.isFinishing == true)
    }

    @Test("A picture is finished over the ordinary size and over its own, and not where nothing can be started from")
    func sizes() throws {
        let model = try #require(CloudDemo.catalog.model)
        #expect(model.finishes(nil).map(\.size) == [.twoK, .fourK, .max])
        let made = CloudMade(tile: "t", maker: "", model: "", size: .fourK, counted: 4)
        #expect(model.finishes(made).map(\.size) == [.max])
        #expect(CloudCatalog.Model(id: "m", sizes: model.sizes, shapes: [], references: 0).finishes(nil).isEmpty)
    }
}
