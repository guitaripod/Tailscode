import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Quota glance")
struct QuotaGlanceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func quota(
        _ provider: String, _ windows: [(String, Double)], live: Bool = true,
        source: String = "test", resetsIn: TimeInterval? = 7_200
    ) -> UsageQuota {
        UsageQuota(
            providerName: provider, subtitle: "", source: source, live: live,
            gauges: windows.map {
                UsageQuota.Gauge(
                    key: $0.0.lowercased(), label: $0.0, fraction: $0.1,
                    resetsAt: resetsIn.map { now.addingTimeInterval($0) }, trustedReset: true)
            },
            details: [])
    }

    private func balance(_ total: Double) -> UsageQuota {
        UsageQuota(
            providerName: "DeepSeek", subtitle: "", source: "api.deepseek.com", live: true,
            gauges: [
                UsageQuota.Gauge(
                    key: "balance", label: "Balance", fraction: total > 0 ? 0 : 1, resetsAt: nil,
                    trustedReset: false, usedUSD: total, limitUSD: nil, currency: "USD")
            ],
            details: [])
    }

    private func glance(_ reports: [(String, UsageQuota)], answeredAt: Date? = nil) -> QuotaGlance {
        QuotaGlance.make(from: reports, answeredAt: answeredAt ?? now, now: now)
    }

    @Test("A provider nobody could read is a notice, not silence")
    func unreadable() {
        let failed = UsageQuota(
            providerName: "opencode go", subtitle: "Go", source: "opencode.ai console",
            live: false, gauges: [], details: [], error: "401", errorCode: "key_expired")
        let strip = glance([("macbook", failed)])
        let line = try! #require(strip.lines.first)
        #expect(line.text.contains("Go key expired"))
        #expect(line.text.contains("macbook"))
        #expect(line.tone == .warn)
    }

    @Test("A plan nobody has here is no line, and one that could not be read still is")
    func absent() {
        func failed(_ provider: String, _ error: String, _ code: String?) -> UsageQuota {
            UsageQuota(
                providerName: provider, subtitle: "", source: "test", live: false, gauges: [], details: [],
                error: error, errorCode: code)
        }
        let none = [
            ("macbook", failed("Claude", "No Claude limits to read", "no_sign_in")),
            ("macbook", failed("Grok", "No Grok limits to read", "no_sign_in")),
            ("macbook", failed("opencode go", "no opencode Go account on this machine", "no_account")),
        ]
        #expect(glance(none).isEmpty)
        #expect(glance(none).tooltip.isEmpty)
        let away = failed("Grok", "billing endpoint returned 502", nil)
        let strip = glance(none + [("arch", away)])
        #expect(strip.lines.map(\.text) == ["billing endpoint returned 502 on arch"])
        #expect(glance(none + [("arch", quota("Claude", [("Weekly", 0.3)]))]).lines.count == 1)
    }

    @Test("The system's own error is written for a log and never shown")
    func systemError() {
        for error in [
            "Error Domain=NSURLErrorDomain Code=-1009 \"(null)\"",
            "refresh failed: Error Domain=NSCocoaErrorDomain Code=260 \"(null)\"",
        ] {
            let failed = UsageQuota(
                providerName: "Claude", subtitle: "Claude", source: "test", live: false, gauges: [], details: [],
                error: error)
            #expect(QuotaSurface.failureLine(failed, machines: ["studio"]) == "Claude could not be read on studio")
            #expect(glance([("studio", failed)]).lines.first?.text == "Claude could not be read on studio")
        }
    }

    @Test("The card behind the strip shows every window of every provider, each with its own reset")
    func everyWindow() {
        let reports = [
            ("arch", quota("Claude", [("Session", 0.62), ("Weekly", 0.34)], resetsIn: 7_200)),
            ("arch", quota("Grok", [("Weekly credits", 0.71)], resetsIn: 86_400)),
            ("arch", balance(4.2)),
        ]
        let card = QuotaGlance.make(from: reports, answeredAt: now, now: now, everyWindow: true)
        #expect(card.lines.map(\.kind) == [.window, .window, .window, .balance])
        #expect(card.lines[0].text.hasPrefix("Claude Session"))
        #expect(card.lines[1].text.hasPrefix("Claude Weekly"), "the window the strip folds away")
        #expect(card.lines[2].text.hasPrefix("Grok Weekly credits"))
        #expect(card.lines[0].text.contains("2h"))
        #expect(card.lines[2].text.contains("1d"))
        let strip = glance(reports)
        #expect(strip.lines.count == 3, "the strip still folds to one line per provider")
    }

    @Test("A quiet account names each provider's window closest to mattering")
    func quiet() {        let strip = glance([("arch", quota("Claude", [("Weekly", 0.3), ("Session", 0.1)]))])
        #expect(strip.lines.count == 1)
        let line = try! #require(strip.lines.first)
        #expect(line.tone == .ok)
        #expect(line.text.contains("Weekly"))
        #expect(line.trailing == "30%")
        #expect(line.fraction == 0.3)
        #expect(line.slug == "claude")
    }

    @Test("Where the pace is known the dot follows where the window lands, not how full it is")
    func paceTone() {
        let onPace = glance([("arch", quota("Claude", [("Weekly", 0.85)], resetsIn: 7_200))])
        #expect(onPace.lines[0].tone == .ok)
        #expect(onPace.lines[0].row?.tailIsNews == true)
        let running = glance([("arch", quota("Claude", [("Session", 0.62)], resetsIn: 10_020))])
        #expect(running.lines[0].tone == .warn)
    }

    @Test("A line says where its window is heading only when that is news the line does not carry")
    func paceNews() {
        let running = glance([("arch", quota("Claude", [("Session", 0.62)], resetsIn: 10_020))])
        let said = try! #require(running.lines[0].paceNews)
        #expect(said.hasPrefix("Wall"))
        #expect(said.contains("before it resets"))
        let close = glance([("arch", quota("Claude", [("Weekly", 0.85)], resetsIn: 7_200))])
        #expect(close.lines[0].paceNews?.hasPrefix("Lands about") == true)
        let quiet = glance([("arch", quota("Claude", [("Weekly", 0.1)], resetsIn: 7_200))])
        #expect(quiet.lines[0].paceNews == nil)
        let wall = glance([("arch", quota("Grok", [("Weekly credits", 1.0)], resetsIn: 7_200))])
        #expect(wall.lines[0].paceNews == nil)
        #expect(glance([("arch", balance(4.2))]).lines.allSatisfy { $0.paceNews == nil })
    }

    @Test("A line that folds to a mark names its provider in one word, and a sentence has none")
    func shortNames() {
        let strip = glance([
            ("arch", quota("opencode go", [("Weekly", 0.2)])), ("arch", balance(4.2)),
        ])
        #expect(strip.lines.map(\.short) == ["opencode", "DeepSeek"])
        let waiting = QuotaGlance.make(from: [], answeredAt: nil, now: now)
        #expect(waiting.lines.first?.short == nil)
    }

    @Test("Every provider on the board has a line, warm ones in the attention tone")
    func warm() {
        let strip = glance([
            ("arch", quota("Claude", [("Weekly", 0.85), ("Session", 0.2)], resetsIn: nil)),
            ("arch", quota("Grok", [("Weekly credits", 0.72)], resetsIn: nil)),
            ("arch", quota("Ollama Cloud", [("Weekly", 0.24), ("Session", 0.02)], resetsIn: nil)),
        ])
        #expect(strip.lines.count == 3)
        #expect(strip.lines.map(\.slug) == ["claude", "grok", "ollama-cloud"], "the board's order")
        #expect(strip.lines[0].trailing == "85%" && strip.lines[0].tone == .warn)
        #expect(strip.lines[1].trailing == "72%" && strip.lines[1].tone == .warn)
        #expect(strip.lines[2].trailing == "24%" && strip.lines[2].tone == .ok)
        #expect(!strip.lines[2].text.contains("Session"), "one line per provider, its tightest")
        var board = QuotaBoardPreferences()
        board.setHidden("claude", true)
        let hidden = QuotaGlance.make(
            from: [
                ("arch", quota("Claude", [("Weekly", 0.85)])),
                ("arch", quota("Ollama Cloud", [("Weekly", 0.24)])),
            ], answeredAt: now, now: now, board: board)
        #expect(hidden.lines.map(\.slug) == ["ollama-cloud"], "hiding one never hides another")
    }

    @Test("A wall leads, and is answered by where there is still room")
    func wall() {
        let strip = glance([
            ("arch", quota("Claude", [("Weekly", 1.0), ("Session", 0.2)])),
            ("arch", quota("Grok", [("Weekly credits", 0.4)])),
        ])
        #expect(strip.lines.count == 2)
        #expect(strip.lines[0].tone == .danger)
        #expect(strip.lines[0].trailing == Localized.text("Used up"))
        #expect(strip.lines[0].fraction == 1)
        #expect(strip.lines[1].tone == .ok)
        #expect(strip.lines[1].text.contains("Grok"))
        #expect(strip.lines[1].trailing == "40%")
    }

    @Test("A wall names every provider still open, in the board's order")
    func reliefNamesEveryOpenProvider() {
        let strip = glance([
            ("arch", quota("opencode go", [("Weekly", 1.0)])),
            ("arch", quota("Claude", [("5-hour session", 0.63), ("Weekly", 0.42)])),
            ("arch", quota("Grok", [("Monthly spend", 0.14)])),
        ])
        #expect(strip.lines[0].tone == .danger)
        #expect(strip.lines.map(\.slug) == ["opencode", "claude", "grok"], "the board's order")
        #expect(strip.lines.contains { $0.text.contains("Claude") && $0.trailing == "63%" })
        #expect(strip.lines.contains { $0.text.contains("Claude") && $0.tone == .warn })
        #expect(
            strip.lines.contains {
                $0.text.contains("Grok") && $0.text.contains(Localized.text("still open"))
            },
            "the roomiest is the one that answers the wall")
    }

    @Test("Every provider still open keeps its line, however many there are")
    func reliefKeepsEveryProvider() {
        let strip = glance([
            ("arch", quota("opencode go", [("Weekly", 1.0)])),
            ("arch", quota("Claude", [("Weekly", 0.5)])),
            ("arch", quota("Grok", [("Weekly credits", 0.1)])),
            ("arch", quota("Kimi", [("Weekly", 0.2)])),
            ("arch", quota("Bonsai", [("Weekly", 0.3)])),
        ])
        #expect(strip.lines.filter { $0.kind == .window }.count == 5)
        #expect(!strip.lines.contains { $0.kind == .notice })
        #expect(
            Set(strip.lines.compactMap(\.slug)) == ["opencode", "claude", "grok"],
            "a provider with no brand keeps its line under its own name")
        #expect(strip.lines.contains { $0.text.contains("Kimi") })
        #expect(strip.lines.contains { $0.text.contains("Bonsai") })
    }

    @Test("A wall around one model leaves its provider open")
    func scopedWall() {
        let strip = glance([
            ("arch", quota("Claude", [("Opus weekly", 1.0), ("Weekly", 0.35)]))
        ])
        #expect(strip.lines[0].tone == .danger)
        #expect(strip.lines[1].tone == .ok)
        #expect(strip.lines[1].text.contains("Weekly"))
    }

    @Test("Nowhere left to send is a state with its own words")
    func shutOut() {
        let strip = glance([
            ("arch", quota("Claude", [("Weekly", 1.0)])),
            ("arch", quota("Grok", [("Weekly credits", 1.0)])),
        ])
        #expect(strip.lines.last?.text == Localized.text("Nothing left to send with"))
        #expect(strip.lines.last?.tone == .danger)
    }

    @Test("A prepaid balance left standing is named as the last way through")
    func onlyBalanceLeft() {
        let strip = glance([
            ("arch", quota("Claude", [("Weekly", 1.0)])),
            ("", balance(13.42)),
        ])
        #expect(strip.lines.contains { $0.text == Localized.text("Only the prepaid balance is left") })
        let money = try! #require(strip.lines.last)
        #expect(money.kind == .balance)
        #expect(money.trailing == "$13.42")
        #expect(money.fraction == nil)
    }

    @Test("An empty balance is the wall it is")
    func emptyBalance() {
        let strip = glance([("", balance(0))])
        #expect(strip.lines.count == 1)
        #expect(strip.lines[0].tone == .danger)
        #expect(strip.lines[0].trailing == Localized.text("Empty"))
    }

    @Test("Walls past the strip's room are counted, never dropped")
    func overflow() {
        let strip = glance([
            (
                "arch",
                quota("Claude", [("Weekly", 1.0), ("Session", 1.0), ("Opus weekly", 1.0)])
            ),
            ("arch", quota("Grok", [("Weekly credits", 1.0)])),
        ])
        #expect(strip.lines.filter { $0.kind == .window }.count == QuotaGlance.maxWindows)
        #expect(strip.lines.contains { $0.kind == .notice && $0.text.contains("1") })
    }

    @Test("A window whose reset has already passed is not a wall")
    func expiredWall() {
        let stale = quota("Claude", [("Weekly", 1.0)], resetsIn: -60)
        let strip = glance([("arch", stale)])
        #expect(strip.lines.allSatisfy { $0.tone != .danger })
    }

    @Test("A reading that is not live says so before it says anything else")
    func staleReading() {
        let strip = glance(
            [("arch", quota("Claude", [("Weekly", 0.4)], live: false))],
            answeredAt: now.addingTimeInterval(-1_800))
        #expect(strip.lines.first?.kind == .notice)
        #expect(strip.lines.first?.tone == .warn)
        #expect(strip.lines.first?.text.contains("30m") == true)
    }

    @Test("A live reading nobody has refreshed in a while says how long it has been")
    func agingReading() {
        let fresh = glance(
            [("arch", quota("Claude", [("Weekly", 0.4)]))],
            answeredAt: now.addingTimeInterval(-60))
        #expect(fresh.lines.allSatisfy { $0.kind != .notice })
        let old = glance(
            [("arch", quota("Claude", [("Weekly", 0.4)]))],
            answeredAt: now.addingTimeInterval(-3_600))
        #expect(old.lines.first?.kind == .notice)
        #expect(old.lines.first?.tone == .warn)
    }

    @Test("An estimate names itself rather than posing as a cache")
    func estimated() {
        let strip = glance([
            (
                "arch",
                quota(
                    "opencode go", [("Weekly", 0.5)], live: false, source: "estimated · opencode.db")
            )
        ])
        #expect(strip.lines.first?.text == Localized.text("Estimated, not live"))
        #expect(strip.lines.first?.tone == .quiet)
    }

    @Test("A first poll still out is a state; a finished one with nothing is silence")
    func pending() {
        let asking = QuotaGlance.make(from: [], answeredAt: nil, now: now)
        #expect(asking.lines.count == 1)
        #expect(asking.lines[0].tone == .quiet)
        #expect(QuotaGlance.make(from: [], answeredAt: now, now: now).isEmpty)
    }

    @Test("With no server to ask nothing is being read, and what is known without one still shows")
    func nobodyToAsk() {
        #expect(QuotaGlance.make(from: [], answeredAt: nil, isAsked: false, now: now).isEmpty)
        let own = QuotaGlance.make(from: [("", balance(4.2))], answeredAt: nil, isAsked: false, now: now)
        #expect(own.lines.contains { $0.kind == .balance })
    }

    @Test("The whole picture rides the hover, machines and provenance included")
    func tooltip() {
        let strip = glance([
            ("arch", quota("Claude", [("Weekly", 0.9)])),
            ("macbook", quota("Claude", [("Weekly", 0.95)])),
        ])
        #expect(strip.tooltip.contains("Claude"))
        #expect(strip.tooltip.contains("95%"))
        #expect(strip.tooltip.contains("arch"))
        #expect(strip.tooltip.contains("macbook"))
    }

    @Test("Every window line carries the fraction its bar is drawn from")
    func bars() {
        let strip = glance([("arch", quota("Claude", [("Weekly", 0.85)]))])
        #expect(strip.lines.allSatisfy { $0.kind != .window || $0.fraction != nil })
    }
}
