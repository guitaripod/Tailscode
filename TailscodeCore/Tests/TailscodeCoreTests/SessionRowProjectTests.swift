import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("The project a chat row names")
struct SessionRowProjectTests {
    @Test("A chat in the folder a server gave every chat with no folder names the machine, not a project called workdir")
    func serverWorkingFolderIsNoProject() {
        #expect(SessionRowModel.projectName("/home/me/.omp-bridge/workdir") == nil)
        #expect(SessionRowModel.projectName("/home/me/.omp-bridge/workdir/") == nil)
        #expect(SessionRowModel.projectName("/home/me/Dev/workdir") == "workdir")
        #expect(SessionRowModel.projectName("/home/me/Dev/Tailscode") == "Tailscode")
        let entry = SessionEntry(
            profileID: "p", profileName: "arch", host: "arch", backendType: .claudeCode,
            session: AgentSession(
                id: "s", agentType: .claudeCode, title: "chat", directory: "/home/me/.omp-bridge/workdir",
                createdAt: Date(), updatedAt: Date(), model: "default", modelProviderID: "omp",
                agentID: "omp", agentName: "Oh My Pi"))
        let row = SessionRowModel(entry: entry, unreachable: false, unread: false, saved: false)
        #expect(row.project == nil && row.facets(.full).origin?.contains("arch") == true)
    }
}
