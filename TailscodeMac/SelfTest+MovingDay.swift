import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// The moving day as the Mac draws it: every face of `MovingDayFixtures` with the words, the
    /// rows and the answers the day holds and nothing else to press, Return on the first answer
    /// and Escape on the second, a spinner while a machine is looked at or moved.
    @MainActor
    static func movingDayClaims() -> [(holds: Bool, label: String)] {
        var claims: [(holds: Bool, label: String)] = []
        for name in MovingDayFixtures.names {
            guard let day = MovingDayFixtures.day(named: name) else {
                claims.append((false, "the moving day has no state \(name)"))
                continue
            }
            let sheet = MovingDaySheet.staged(day)
            let texts = sheet.drawnTexts
            claims.append((
                texts.contains(day.title) && texts.contains(day.lead),
                "the moving day \(name) says what changed: \(texts)"))
            claims.append((
                ["Claude Code", "opencode", "Oh My Pi"].allSatisfy { texts.contains($0) },
                "the moving day \(name) names the three agents: \(texts)"))
            claims.append((
                day.points.allSatisfy { texts.contains($0.title) && texts.contains($0.detail) },
                "the moving day \(name) draws the three things the change brings"))
            claims.append((
                day.rows.allSatisfy { texts.contains($0.title) && texts.contains($0.line) },
                "the moving day \(name) draws every machine with where its move has got to: \(texts)"))
            claims.append((
                day.rows.compactMap(\.command).allSatisfy { texts.contains($0) },
                "the moving day \(name) draws the line a person runs themselves"))
            let presses = day.rows.flatMap(\.actions).map(\.title) + [day.secondary?.title, day.primary?.title].compactMap { $0 }
            claims.append((
                sheet.buttonTitles.sorted() == presses.sorted(),
                "the moving day \(name) offers its rows' presses and its answers and no other: \(sheet.buttonTitles)"))
            claims.append((
                sheet.returnButton?.title == day.primary?.title,
                "Return presses the first answer of \(name): \(String(describing: sheet.returnButton))"))
            claims.append((
                sheet.escapeButton == day.secondary?.title,
                "Escape presses the second answer of \(name): \(String(describing: sheet.escapeButton))"))
            let moving = day.working != nil || day.rows.contains(where: \.isBusy)
            claims.append((sheet.isSpinning == moving, "the moving day \(name) spins only while something is under way"))
            claims.append((
                day.footnote.map { texts.contains($0) } ?? true,
                "the moving day \(name) says what happens to what is left"))
            picture(sheet.png, named: "moving-day-" + name)
        }
        return claims
    }
}
