import Foundation

/// What the speech engine writes, read into what a take is told.
enum SpeechWords {
    struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private struct Event: Decodable {
        let type: String
        let words: [Word]?
        let open: [Word]?
        let tail: [Word]?
    }

    /// The events of a live take, in order: settled words are final, and words that may still change replace
    /// the ones shown before them.
    static func live(_ json: String, isLast: Bool = false) -> [DictationHeard] {
        let events = (try? JSONDecoder().decode([Event].self, from: Data(json.utf8))) ?? []
        return events.compactMap { event in
            switch event.type {
            case "commit":
                let text = line(event.words ?? [])
                return text.isEmpty ? nil : .final(isLast ? closed(text) : text)
            case "partial": return .volatile(closed(line((event.open ?? []) + (event.tail ?? []))))
            default: return nil
            }
        }
    }

    /// One settled sentence.
    static func sentence(_ json: String, isLast: Bool = false) -> DictationHeard? {
        let text = line((try? JSONDecoder().decode([Word].self, from: Data(json.utf8))) ?? [])
        return text.isEmpty ? nil : .final(isLast ? closed(text) : text)
    }

    static func line(_ words: [Word]) -> String {
        words.reduce(into: "") { line, word in
            if !line.isEmpty, word.join != true { line += " " }
            line += word.text
        }
    }

    /// The engine writes an ellipsis where a voice stops in the middle of a thought. Nobody said one, and a
    /// prompt is often stopped there on purpose.
    static func closed(_ text: String) -> String {
        for mark in ["...", "…"] where text.hasSuffix(mark) { return String(text.dropLast(mark.count)) }
        return text
    }
}
