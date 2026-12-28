import CodingAgentKit
import Foundation
import TailscodeCore

extension ChatPane {
    /// Holds a message behind the running turn for the `queue` drive verb: its words, then after a
    /// bar the types of the files it carries, as in `look|image/png,image/png`.
    func driveQueue(_ argument: String) {
        let fields = argument.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        let files = (fields.dropFirst().first ?? "").split(separator: ",").map {
            PromptAttachment(mime: String($0), data: Data())
        }
        let words = argument.isEmpty ? "queued behind the held send" : fields[0]
        hold(QueuedSend(text: words, attachments: files))
        if let state = lastState {
            apply(state: state, rows: lastFullRows)
            drainHeldQueue(state)
        }
        FileHandle.standardOutput.write(Data("QUEUE \(sendReading)\n".utf8))
    }
}
