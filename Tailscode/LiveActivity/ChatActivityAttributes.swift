import ActivityKit
import Foundation
#if !CORE_BY_PATH
    import TailscodeCore
#endif

struct ChatActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        enum Phase: String, Codable, Hashable, Sendable {
            case thinking, tool, responding, approval, done, error
        }

        var phase: Phase
        var statusText: String
        var lastTool: String?
        var toolCount: Int
        var startedAt: Date
        /// Set the moment the turn settles and never before, which makes it the one fact that
        /// tells an ended turn from a live one — a question the turn stopped on wears the approval
        /// phase either way.
        var endedAt: Date?
        /// Sessions get auto-titled after their first turn; attributes are
        /// immutable, so the freshest title travels in the state.
        var title: String?
        /// The state's face from the shared vocabulary, computed by the app where Core lives —
        /// a running shell wears the terminal on the Lock Screen exactly as it does in the
        /// transcript. Optional so an activity started by an older process still decodes.
        var symbol: String?
        /// The face's meaning as `ActivityTone.rawValue`; the widget resolves it to colour, the
        /// same division of labour every other badge follows.
        var tone: String?
        /// Which thing the card is saying, as `LiveActivityDetail.rawValue`. The widget writes the
        /// words from it in the reader's language, because a push a server sent while the phone
        /// slept arrives in the server's; `statusText` is only for a card that carries none.
        var detail: String?
        /// Tasks the machine is still carrying for the conversation when its turn settled.
        var background: Int?
        /// The head the turn has drawn, as counts. The Lock Screen card and the expanded island
        /// draw it where they used to draw the face's symbol. Optional and additive: a card a
        /// server wrote carries none, and its head is drawn plain with only an eye in the tone.
        var glyph: NeuralGlyphWire?
        /// What the card says beyond its line, the way a wall tile with room does: steps, plan,
        /// last words, files, pulse, model and the ask, as facts the widget writes words from.
        /// Optional and additive: a card from before it, or from a server that sends none, draws
        /// its line alone.
        var brief: LiveActivityBrief?
        /// When this device last kept a telling of the turn for the card (`LiveActivityTellings`),
        /// which is never in the state: it only makes the write that redraws the card a new one.
        /// No comparison reads it, and a push that carries none loses nothing.
        var toldAt: Date?

        var isSettled: Bool { endedAt != nil }
    }

    let sessionID: String
    let sessionTitle: String
    let serverName: String
    /// The profile the conversation lives on, so a card a server started while the app slept
    /// hands its token back to that server. Absent from cards from before it.
    var profileID: String?
}
