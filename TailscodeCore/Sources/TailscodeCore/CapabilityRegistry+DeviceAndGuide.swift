import Foundation

extension CapabilityRegistry {
    static let deviceAndGuide: [CapabilityDefinition] = [
        CapabilityDefinition(
            id: .deviceChat, area: "chat", title: "A chat with the model inside the device",
            spec:
                "Where the device carries a language model of its own (Apple Intelligence, reached through TailscodeOnDevice), it is one more machine in the lists, the chooser, the party, Home's target menu and the search (DeviceChat, DeviceChatBackend), so a chat with it is pinned, saved, named, searched, split off and deleted like any other, with no server, no network and no plan. It is never a server: no price counts it, nothing asks it for an update, and its address leads nowhere (ConnectionProfile.isServer). It reads the chats the client already lists when a question is about them (DeviceChatReach: the ten newest named up front, read_chat and find_chats to look further) and can do nothing to them. Its limits are never a surprise: a line stands over the message box of every one of these chats for good and cannot be closed, says that the model runs here, is small and has no commands or files, and how much of its memory the chat has used; a seam in the transcript shows from where the model still reads (DeviceChatWindow); a message too long for it, a refusal, a language it does not speak and a model that is off are each said in words where they are met (DeviceChatWords.said). Beside the line stands Continue with an agent, which opens the chooser and carries the conversation to the model picked as any chat is carried (CarryPlan), and a chat with an agent goes the other way by picking this model. The chats are kept on the device (DeviceChatShelf) and stay there: no other model reads them by itself and nothing they name is fetched from the web (DeviceChat.staysHere). Apple's cloud model is never asked. A send goes through the client's steering gate like every other."),
        CapabilityDefinition(
            id: .siriChats, area: "app", title: "Siri and Shortcuts know the chats",
            spec:
                "The system's assistant can find a chat by its name, open it, send words to it and ask the model inside the device, through App Intents (ChatEntity: the title with its project and machine, found by the words of a title, the newest offered first). Sending reads back which chat it means before the words leave, goes through the client's steering gate, and answers that the message was sent, never that the work is done; a machine that does not answer is said in words. Asking the device's own model answers in place without opening the app and keeps no chat."),
    ]
}
