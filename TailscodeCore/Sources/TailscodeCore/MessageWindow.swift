import CodingAgentKit
import Foundation

/// The messages a client folds into rows: the tail of a conversation, begun where the turn it
/// lands in began.
///
/// Both desktops fold a bounded tail of a long conversation rather than all of it. A tail that
/// starts inside a turn hands Megatron half a turn: its counts are of the steps that fit, its id
/// is the first message's and so moves whenever the window slides, and the Linux client drops the
/// leading partial turn outright rather than draw that — which on an opencode session that has run
/// for an hour (one turn of hundreds of messages) left a transcript with no brain at all and the
/// flat lines back. Beginning at the user message that opened the turn costs at most that one
/// turn, which Megatron draws as a single row, and gives the turn the id and the steps it really
/// has.
public enum MessageWindow {
    /// The last `limit` messages, moved back to the message that opened the turn they land in.
    ///
    /// A conversation with no user message at all is returned whole: there is no boundary to begin
    /// at, and the caller's own leading-partial rule decides what to do with a turn it cannot see
    /// the start of.
    public static func tail(of messages: [ChatMessage], limit: Int) -> [ChatMessage] {
        guard limit > 0, messages.count > limit else { return messages }
        var start = messages.count - limit
        while start > 0, messages[start].role != .user { start -= 1 }
        return start == 0 ? messages : Array(messages[start...])
    }
}
