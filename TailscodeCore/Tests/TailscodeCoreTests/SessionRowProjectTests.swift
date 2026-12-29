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

    private func row(_ session: AgentSession) -> SessionRowModel {
        SessionRowModel(
            entry: SessionEntry(
                profileID: "p", profileName: "arch", host: "arch", backendType: .claudeCode, session: session),
            unreachable: false, unread: false, saved: false)
    }

    private func session(
        _ directory: String?, workedIn: WorkedPlace? = nil, icon: String? = nil
    ) -> AgentSession {
        AgentSession(
            id: "s", agentType: .claudeCode, title: "chat", directory: directory, createdAt: Date(),
            updatedAt: Date(), workedIn: workedIn, projectIcon: icon)
    }

    private func plan(_ session: AgentSession) -> SessionRowPlan {
        .eligible(row(session), preset: .standard, vocabulary: .full, section: nil, news: nil, chip: nil)
    }

    @Test("A chat with no folder names the project its server found, says so with a mark, and counts the others")
    func workedOutProject() {
        let one = plan(session(nil, workedIn: WorkedPlace(path: "/d/Crucible", name: "Crucible")))
        #expect(one.project == "Crucible" && one.projectMark == .traced && one.server == "arch")
        let more = plan(session("/home/me", workedIn: WorkedPlace(path: "/d/kaiku", name: "kaiku", others: 1)))
        #expect(more.project == "kaiku +1")
        let none = plan(session("/home/me/agentapi-workdir"))
        #expect(none.project == nil && none.projectMark == nil)
        #expect(plan(session("/d/Tailscode")).projectMark == nil, "a folder the person chose needs no mark")
    }

    @Test("A project's own list, a search and a screen reader find a chat its server placed there")
    func workedOutPlace() {
        let found = row(session("/home/me/agentapi-workdir", workedIn: WorkedPlace(path: "/d/kaiku", name: "kaiku", others: 1)))
        let chosen = row(session("/d/kaiku"))
        let scope = ProjectScope(of: chosen.entry)
        #expect(ProjectScope(of: found.entry) == scope && scope.matches(found.entry) && scope.matches(chosen.entry))
        let nowhere = row(session("/home/me/agentapi-workdir"))
        #expect(ProjectScope(of: nowhere.entry).directory == nil && !scope.matches(nowhere.entry))
        #expect(ProjectScope(profileID: "p", directory: "/home/me/agentapi-workdir").matches(nowhere.entry))
        #expect(ProjectScope.listed(in: [found.entry, chosen.entry, nowhere.entry]) == [scope])
        #expect([found.entry, nowhere.entry].matching("kaiku") == [found.entry])
        let plan = SessionRowPlan.eligible(
            found, preset: .standard, vocabulary: .full, section: nil, news: nil, chip: nil)
        #expect(SessionRowSpoken(row: found, plan: plan, master: nil).project == "kaiku and 1 more")
        #expect(found.entry.session.projectOrigin?.contains("/d/kaiku") == true)
        #expect(chosen.entry.session.projectOrigin == nil)
    }

    @Test("A project's icon is drawn only once its picture is here, and a name of a file is never an id")
    func icons() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("icons-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = ProjectIconDesk(folder: folder)
        let entry = row(session("/d/Tailscode", icon: "ab12")).entry
        #expect(ProjectMark.of(entry, desk: desk) == nil)
        desk.take(Data([1, 2, 3]), as: "ab12")
        #expect(ProjectMark.of(entry, desk: desk) == .icon("ab12"))
        #expect(ProjectIconDesk(folder: folder).data("ab12") == Data([1, 2, 3]))
        desk.take(Data([1]), as: "../ab")
        #expect(desk.data("../ab") == nil)
        desk.prune(now: Date().addingTimeInterval(ProjectIconDesk.keep + 60))
        #expect(ProjectIconDesk(folder: folder).data("ab12") == nil)
    }
}
