import AppKit
import CodingAgentKit
import TailscodeCore

extension CleanReading {
    /// The rows that follow a tidied reply's words: its line, then its questions.
    func rows(_ shown: CleanShown, key: String) -> [TranscriptRow] {
        var rows: [TranscriptRow] = []
        if let bar = shown.bar { rows.append(TranscriptRow(key: "\(key):clean", kind: .cleanBar(bar))) }
        if let asking = asking(shown, key: key) {
            rows.append(TranscriptRow(key: "\(key):asking", kind: .cleanAsking(asking)))
        }
        return rows
    }
}
