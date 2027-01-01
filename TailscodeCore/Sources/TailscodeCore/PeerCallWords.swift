import CodingAgentKit
import Foundation

/// What a call that reaches another of the person's chats is called, wherever a call is one line.
public enum PeerCallWords {
    /// The row a `chat_read` call is: "Reading “Pixie marketing film”", in the title the roster gave
    /// the chat when it is known and the agent's own word for it otherwise.
    public static func reading(chat: String, done: Bool) -> String {
        done ? Localized.text("Read “%@”", chat) : Localized.text("Reading “%@”", chat)
    }

    /// What a `chat_read` or `chat_ask` call is doing, wherever a call is one line; nil for every
    /// other call.
    public static func reading(_ call: ToolCall) -> String? {
        guard PeerSeat.reads(call) || PeerSeat.asks(call), let chat = PeerSeat.title(of: call) else { return nil }
        let done = call.status == .completed
        if PeerSeat.reads(call) { return reading(chat: chat, done: done) }
        return done ? Localized.text("Asked “%@”", chat) : Localized.text("Asking “%@”", chat)
    }

    /// What a turn is doing where only its tool's name is known: "Asking another chat". Nil for every
    /// tool but the two that reach one.
    static func tool(named name: String) -> String? {
        switch PeerSeat.tool(name) {
        case "chat_ask": return Localized.text("Asking another chat")
        case "chat_read": return Localized.text("Reading another chat")
        default: return nil
        }
    }
}
