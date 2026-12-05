import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension SelfTest {
    /// What the moving day promises on this desk that Core cannot prove: that the window draws
    /// every face of `MovingDayFixtures` with the words, the rows and the answers the day holds
    /// and nothing else to press, spins while a machine is looked at or moved, and names all
    /// three agents.
    static func checkMovingDay() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("moving day: \(label)") }
            checks += 1
        }
        guard gtk_init_check() != 0 else { return checks }
        for name in MovingDayFixtures.names {
            guard let day = MovingDayFixtures.day(named: name) else {
                throw SelfTestFailure("moving day: no state \(name)")
            }
            let dialog = MovingDayDialog.staged(day)
            defer { dialog.destroy() }
            let texts = dialog.renderedTexts()
            try expect(texts.contains(day.title) && texts.contains(day.lead), "\(name) says what changed: \(texts)")
            try expect(
                ["Claude Code", "opencode", "Oh My Pi"].allSatisfy { texts.contains($0) },
                "\(name) names the three agents: \(texts)")
            try expect(
                day.points.allSatisfy { texts.contains($0.title) && texts.contains($0.detail) },
                "\(name) draws the three things the change brings")
            try expect(
                day.rows.allSatisfy { texts.contains($0.title) && texts.contains($0.line) },
                "\(name) draws every machine with where its move has got to: \(texts)")
            try expect(
                day.rows.compactMap(\.command).allSatisfy { texts.contains($0) },
                "\(name) draws the line a person runs themselves")
            try expect(
                day.rows.flatMap(\.actions).allSatisfy { texts.contains($0.title) },
                "\(name) draws each row's own presses")
            try expect(
                dialog.answerTitles() == [day.secondary?.title, day.primary?.title].compactMap { $0 },
                "\(name) pins the day's answers and no other: \(dialog.answerTitles())")
            let spinning = day.rows.filter(\.isBusy).count + (day.working == nil ? 0 : 1)
            try expect(dialog.spinners == spinning, "\(name) spins \(spinning) times, not \(dialog.spinners)")
            try expect(
                day.footnote.map { texts.contains($0) } ?? true,
                "\(name) says what happens to what is left")
            try expect(!texts.contains { $0.contains("URLError") || $0.contains("port ") }, "\(name) names no port and no raw error")
        }
        try expect(
            SettingsFile.keeps(MovingDayDesk.seenKey) && SettingsFile.keeps(BridgeMoveMemoryStore.storageKey),
            "the day once seen and every Not now reach the settings file, and so the next launch")
        try expect(try closingIsAnAnswer(), "closing the window from its title bar is Not now, said once")
        return checks
    }

    /// A day closed by the desktop instead of by one of its answers is not owed again: the
    /// window goes, and its desk has it down as seen.
    private static func closingIsAnAnswer() throws -> Bool {
        let suite = "tailscode.selftest.movingday.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suite), let day = MovingDayFixtures.day(named: "ready") else {
            throw SelfTestFailure("moving day: no private defaults to close a day on")
        }
        defer { defaults.removePersistentDomain(forName: suite) }
        let former = BridgeMoveEnvironment.Server(
            profile: ConnectionProfile(
                id: "selftest-former", name: "Studio", backend: .openCode,
                baseURL: URL(string: "http://studio.example.ts.net:4096")!, username: "opencode"))
        let desk = MovingDayDesk(move: BridgeMoveDesk(), defaults: defaults)
        guard desk.isDue(servers: [former]) else { return false }
        let dialog = MovingDayDialog.staged(day, desk: desk)
        dialog.closeFromOutside()
        return !dialog.isOpen && !desk.isDue(servers: [former])
    }
}
