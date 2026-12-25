#if DEBUG
    import CodingAgentKit
    import Foundation

    /// A device chat with nobody at the keys, for a launch that is looked at: a simulator has no
    /// model of its own, and a picture needs the same answer every time.
    ///
    /// `TAILSCODE_DEVICE_CHAT=scripted` answers from a script where the system's model would, and
    /// `TAILSCODE_DEVICE_ASK=<words>` begins a chat with those words and opens it. On a device that is
    /// somebody's own, `TAILSCODE_DEVICE_ASK_FOR=<seconds>` takes the chat away again after so long.
    public enum DeviceChatStage {
        public static var model: (any DeviceChatModel)? {
            ProcessInfo.processInfo.environment["TAILSCODE_DEVICE_CHAT"] == "scripted" ? Scripted() : nil
        }

        /// - Parameter open: shows the chat of this id, once it is there to show.
        public static func ask(open: @escaping @Sendable (String) async -> Void) {
            guard let words = ProcessInfo.processInfo.environment["TAILSCODE_DEVICE_ASK"] else { return }
            Task {
                let desk = DeviceChatDesk.shared
                for _ in 0..<100 where desk.readiness != .ready { try? await Task.sleep(for: .milliseconds(100)) }
                let chat = await desk.create(title: nil)
                try? await desk.send(SendPrompt(text: words), to: chat.id)
                await open(chat.id)
                guard let stay = ProcessInfo.processInfo.environment["TAILSCODE_DEVICE_ASK_FOR"].flatMap(Double.init)
                else { return }
                try? await Task.sleep(for: .seconds(stay))
                await desk.delete(chat.id)
            }
        }

        private struct Scripted: DeviceChatModel {
            var readiness: DeviceChatReadiness { .ready }
            var window: Int { DeviceChatWindow.usual }
            var seesPictures: Bool { true }

            func weight(of turn: DeviceChatTurn) async -> Int { turn.text.count / 4 + turn.pictures.count * 1_000 }
            func weight(of instructions: String, tools: [DeviceChatTool]) async -> Int { 420 }

            func answer(_ ask: DeviceChatAsk) -> AsyncThrowingStream<DeviceChatPiece, any Error> {
                AsyncThrowingStream { continuation in
                    let task = Task {
                        var said = ""
                        for word in Self.reply.split(separator: " ") {
                            said += said.isEmpty ? String(word) : " \(word)"
                            continuation.yield(.answer(said))
                            try await Task.sleep(for: .milliseconds(15))
                        }
                        continuation.yield(.usage(read: 1_180, written: said.count / 4))
                        continuation.finish()
                    }
                    continuation.onTermination = { _ in task.cancel() }
                }
            }

            func title(for words: String) async -> String? { nil }

            private static let reply = """
                Tell the agent what to change, where, and how it will know it is done:

                - **What:** retry a failed upload twice, waiting longer each time.
                - **Where:** the upload client in `harbor-api`, not the callers.
                - **Done when:** the upload test passes two hundred times in a row.

                I cannot read the code, so check the names before you send it.
                """
        }
    }
#endif
