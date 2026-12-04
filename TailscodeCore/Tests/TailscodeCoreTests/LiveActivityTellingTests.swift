import Foundation
import Testing

@testable import TailscodeCore

@Suite("The turn in short on a large card", .serialized)
struct LiveActivityTellingTests {
    private static let began = Date(timeIntervalSince1970: 3_000_000)

    private static func reset() {
        LiveActivitySettings.defaults.removeObject(forKey: LiveActivityTellings.key)
    }

    @Test("Only a model's words are kept, never an outline")
    func onlyModelWords() {
        let told = NeuralGistLine(title: "Steadying the backoff", sentence: "Tests pass.", isModelWritten: true)
        let outline = NeuralGistLine(title: "fix it", sentence: "Read · Edited", isModelWritten: false)
        let blank = NeuralGistLine(title: "Steadying", sentence: "  ", isModelWritten: true)
        #expect(LiveActivityTelling(told, keptAt: Self.began)?.sentence == "Tests pass.")
        #expect(LiveActivityTelling(outline, keptAt: Self.began) == nil)
        #expect(LiveActivityTelling(blank, keptAt: Self.began) == nil)
        #expect(LiveActivityTelling(nil, keptAt: Self.began) == nil)
    }

    @Test("A telling wears the model's mark, and says In short when it has no title")
    func heading() {
        let titled = LiveActivityTelling(title: "Steadying the backoff", sentence: "Done.", keptAt: Self.began)
        let untitled = LiveActivityTelling(title: " ", sentence: "Done.", keptAt: Self.began)
        #expect(titled.heading == "\(NeuralGistWords.mark) Steadying the backoff")
        #expect(untitled.heading == "\(NeuralGistWords.mark) \(NeuralGistWords.title)")
    }

    @Test("Its words are bounded so the shared container stays small")
    func bounded() {
        let long = String(repeating: "word ", count: 200)
        let telling = LiveActivityTelling(title: long, sentence: long, keptAt: Self.began)
        #expect(telling.title.count <= LiveActivityTelling.titleLimit)
        #expect(telling.sentence.count <= LiveActivityTelling.sentenceLimit)
    }

    @Test("A telling is shown on its own turn and dropped by the next one")
    func belongs() {
        let telling = LiveActivityTelling(title: "T", sentence: "S", keptAt: Self.began.addingTimeInterval(40))
        #expect(telling.belongs(toTurnStartedAt: Self.began))
        #expect(!telling.belongs(toTurnStartedAt: Self.began.addingTimeInterval(90)))
    }

    @Test("Cards keep their tellings by conversation, newest kept, gone with their card")
    func store() {
        Self.reset()
        defer { Self.reset() }
        for index in 0..<(LiveActivityTellings.held + 2) {
            LiveActivityTellings.keep(
                LiveActivityTelling(
                    title: "T\(index)", sentence: "S\(index)", keptAt: Self.began.addingTimeInterval(Double(index))),
                for: "s\(index)")
        }
        #expect(LiveActivityTellings.sessionIDs.count == LiveActivityTellings.held)
        #expect(LiveActivityTellings.telling(for: "s0") == nil)
        #expect(LiveActivityTellings.telling(for: "s9")?.sentence == "S9")
        LiveActivityTellings.keepOnly(["s9", "s8", "gone"])
        #expect(LiveActivityTellings.sessionIDs == ["s9", "s8"])
        LiveActivityTellings.keep(nil, for: "s9")
        LiveActivityTellings.keep(nil, for: "s8")
        #expect(LiveActivityTellings.sessionIDs.isEmpty)
        #expect(LiveActivitySettings.defaults.object(forKey: LiveActivityTellings.key) == nil)
    }

    @Test("The same words are the same telling whenever they were kept")
    func says() {
        let first = LiveActivityTelling(title: "T", sentence: "S", keptAt: Self.began)
        let again = LiveActivityTelling(title: "T", sentence: "S", keptAt: Self.began.addingTimeInterval(30))
        #expect(first.says(again))
        #expect(!first.says(nil))
        #expect(!first.says(LiveActivityTelling(title: "T", sentence: "S2", keptAt: Self.began)))
    }
}
