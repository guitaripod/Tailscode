import Foundation
import Testing

@testable import TailscodeCore

@Suite struct CleanStoreTests {
    @Test func chatsPinchedAtOnceKeepEveryStop() async {
        let chats = (0..<64).map { "pinched-at-once-\($0)" }
        defer { for chat in chats { CleanChatLevels.set(nil, for: chat) } }
        await withTaskGroup(of: Void.self) { group in
            for chat in chats {
                group.addTask { CleanChatLevels.set(.grunt, for: chat) }
            }
        }
        #expect(chats.filter { CleanChatLevels.level(for: $0) != .grunt }.isEmpty)
        CleanChatLevels.reload()
        #expect(chats.filter { CleanChatLevels.level(for: $0) != .grunt }.isEmpty)
    }

    @Test func nudgesAtOnceEachMoveTheirOwnChat() async {
        let chats = (0..<64).map { "nudged-at-once-\($0)" }
        defer { for chat in chats { CleanChatLevels.set(nil, for: chat) } }
        let start = CleanLevel.briefing
        for chat in chats { CleanChatLevels.set(start, for: chat) }
        await withTaskGroup(of: Void.self) { group in
            for chat in chats {
                group.addTask { CleanChatLevels.nudge(chat, by: 1, surface: .regular) }
            }
        }
        let landed = start.shorter(1)
        #expect(chats.filter { CleanChatLevels.level(for: $0) != landed }.isEmpty)
    }
}
