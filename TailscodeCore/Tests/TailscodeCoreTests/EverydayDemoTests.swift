import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// The everyday chats are for the announcement shots behind `TAILSCODE_DEMO_EVERYDAY`: the default
/// demo world must not list them, and with them on each chat has to read as finished.
@Suite("Everyday demo")
struct EverydayDemoTests {
    private let everyday = [
        DemoWorld.everydayChoresSessionID, DemoWorld.everydayQuestionsSessionID,
        DemoWorld.everydayGameSessionID,
    ]

    @Test("The chats are listed only when the variable is set")
    func gated() async throws {
        let listed = try await DemoWorld.claude.listSessions().map(\.id)
            + DemoWorld.openCode.listSessions().map(\.id)
        for id in everyday {
            #expect(listed.contains(id) == DemoWorld.everydayDemoEnabled)
        }
        #expect(DemoWorld.everydayFiles.isEmpty || DemoWorld.everydayDemoEnabled)
    }

    @Test("Every chat ends idle with an answer after each question")
    func finished() {
        let scripts = [
            DemoWorld.everydayChoresScript, DemoWorld.everydayQuestionsScript,
            DemoWorld.everydayGameScript,
        ]
        for script in scripts {
            let messages = script.compactMap { step -> ChatMessage? in
                if case .messageUpserted(let message, _) = step.event { return message }
                return nil
            }
            #expect(messages.first?.role == .user)
            #expect(messages.last?.role == .assistant)
            #expect(messages.filter { $0.role == .user }.count == messages.filter { $0.role == .assistant }.count)
            if case .status(.idle) = script.last?.event {} else { Issue.record("a chat does not end idle") }
        }
    }

    @Test("The questions attach their screenshots as images")
    func screenshots() {
        let files = DemoWorld.everydayQuestionsScript.flatMap { step -> [FileReference] in
            guard case .messageUpserted(let message, _) = step.event, message.role == .user else { return [] }
            return message.parts.compactMap { part in
                if case .file(let file) = part.kind { return file }
                return nil
            }
        }
        #expect(files.count == 2)
        #expect(files.allSatisfy { $0.mime == "image/png" && ServerFile.path(of: $0) != nil })
    }
}
