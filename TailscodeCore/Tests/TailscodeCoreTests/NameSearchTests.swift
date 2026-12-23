import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Names looked for in prose")
struct NameSearchTests {
    private func found(_ names: [String], in texts: [String]) -> Set<String> {
        var search = NameSearch(names)
        return Set(texts.flatMap { search.take(from: $0) })
    }

    @Test("a name is found once, wherever its letters stand")
    func plain() {
        #expect(found(["ipad.png"], in: ["see /tmp/shots/ipad.png."]) == ["ipad.png"])
        #expect(found(["ipad.png"], in: ["see ipad.jpg and pad.png"]).isEmpty)
        #expect(found(["a.png"], in: ["bba.png"]) == ["a.png"])
        #expect(found(["a.png"], in: ["a.pn", "g"]).isEmpty)
        #expect(found(["shot.tar.gz"], in: ["shot.tar.gz"]) == ["shot.tar.gz"])
        #expect(found([".png"], in: ["x.png"]) == [".png"])
        #expect(found(["plain"], in: ["plain"]).isEmpty)
        #expect(found([], in: ["a.png"]).isEmpty)
        #expect(found(["a.png"], in: [""]).isEmpty)
        var search = NameSearch(["a.png", "b.png"])
        #expect(search.take(from: "a.png a.png b.jpg") == ["a.png"])
        #expect(search.take(from: "a.png").isEmpty && !search.isDone)
        #expect(search.take(from: "b.png") == ["b.png"] && search.isDone)
    }

    @Test("a name written with accents is found in either spelling")
    func accents() {
        let composed = "h\u{E4}m\u{E4}r\u{E4}.png"
        let decomposed = "ha\u{308}ma\u{308}ra\u{308}.png"
        #expect(found([composed], in: ["kuva \(decomposed)"]) == [composed])
        #expect(found([decomposed], in: ["kuva \(composed)"]) == [decomposed])
        #expect(found([composed, "b.png"], in: ["b.png only"]) == ["b.png"])
    }

    @Test("it finds what asking each text for each name finds")
    func fuzz() {
        var random = StreamRandom(seed: 3)
        let letters = ["a", "b", ".", "png", ".png", ".jpg", " ", "/", "ä", "a\u{308}", "🙂", "-", "\n"]
        func text(_ random: inout StreamRandom, _ length: Int) -> String {
            (0..<length).map { _ in letters[random.below(letters.count)] }.joined()
        }
        var hits = 0
        for round in 0..<3_000 {
            let names = (0..<4).map { _ in "a" + text(&random, random.below(3)) + [".png", ".jpg"][random.below(2)] }
            let texts = (0..<3).map { _ in text(&random, random.below(30)) }
            let expected = Set(names.filter { name in texts.contains { $0.contains(name) } })
            #expect(found(names, in: texts) == expected, "round \(round)")
            hits += expected.count
        }
        #expect(hits > 300)
    }
}

@Suite("Pictures decided again while the turn is written")
struct PictureShowingStreamTests {
    private func turn(_ anchor: String, _ parts: [MessagePart]) -> [ChatMessage] {
        [
            ChatMessage(
                id: anchor, role: .user, agentType: .openCode,
                parts: [MessagePart(id: "t", kind: .text("look"))], createdAt: NeuralTurnFixtures.date(0)),
            ChatMessage(
                id: "a", role: .assistant, agentType: .openCode, parts: parts,
                createdAt: NeuralTurnFixtures.date(1)),
        ]
    }

    @Test("what is decided from the last decision is what is decided from nothing")
    func sameAsFromNothing() {
        let names = ["one.png", "two.png", "three.jpg", "neljä.png"]
        let run = UUID().uuidString
        var decided = 0
        for seed in 0..<150 {
            var random = StreamRandom(seed: seed)
            var parts: [MessagePart] = []
            for step in 0..<20 {
                let name = names[random.below(names.count)]
                switch random.below(6) {
                case 0, 1:
                    parts.append(
                        MessagePart(
                            id: "r\(step)",
                            kind: .tool(
                                ToolCall(
                                    id: "r\(step)", name: "read", status: .completed,
                                    input: .object(["filePath": .string("/tmp/\(step)/\(name)")])))))
                    parts.append(
                        MessagePart(
                            id: "f\(step)",
                            kind: .file(
                                FileReference(mime: "image/png", filename: random.below(3) == 0 ? nil : name))))
                case 2: parts.append(MessagePart(id: "w\(step)", kind: .text("I looked at \(name)")))
                case 3:
                    if let last = parts.last, case .text(let words) = last.kind {
                        parts[parts.count - 1].kind = .text(words + " and /tmp/\(name)")
                    }
                case 4:
                    if let at = parts.lastIndex(where: { if case .text = $0.kind { true } else { false } }) {
                        parts[at].kind = .text("Never mind.")
                    }
                default:
                    if parts.count > 2 { parts.remove(at: random.below(parts.count)) }
                }
                let kept = PictureShowing.unshown(in: turn("\(run)-\(seed)", parts))
                let new = PictureShowing.unshown(in: turn("\(run)-\(seed)-\(step)", parts))
                #expect(kept == new, "seed \(seed) step \(step)")
                decided += kept.count
            }
        }
        #expect(decided > 500)
    }
}
