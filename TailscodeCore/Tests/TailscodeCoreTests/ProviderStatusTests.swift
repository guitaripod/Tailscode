import CodingAgentKit
import Foundation
import Testing
@testable import TailscodeCore

@Suite("Provider status")
struct ProviderStatusTests {
    private static let now = Date(timeIntervalSince1970: 1_797_000_000)

    private static func stamp(_ minutesAgo: Double) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: now.addingTimeInterval(-minutesAgo * 60))
    }

    /// A summary document in Statuspage's own shape: the components Anthropic's page lists today,
    /// with the states given, and the incidents and maintenance given.
    private static func summary(
        api: String = "operational", code: String = "operational", web: String = "operational",
        incidents: [[String: Any]] = [], maintenance: [[String: Any]] = []
    ) -> Data {
        let components: [[String: Any]] = [
            ["id": "web", "name": "claude.ai", "status": web, "group": false],
            ["id": "api", "name": "Claude API (api.anthropic.com)", "status": api, "group": false],
            ["id": "code", "name": "Claude Code", "status": code, "group": false],
            ["id": "cloud", "name": "Claude on Cloud Platforms", "status": "operational", "group": true],
        ]
        let root: [String: Any] = [
            "status": ["indicator": "none"], "components": components, "incidents": incidents,
            "scheduled_maintenances": maintenance,
        ]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    private static func incident(
        _ name: String, impact: String = "major", components: [String], body: String? = nil,
        status: String = "investigating"
    ) -> [String: Any] {
        [
            "id": "inc-\(name.count)", "name": name, "impact": impact, "status": status,
            "started_at": stamp(30), "shortlink": "https://stspg.io/abc",
            "components": components.map { ["id": $0, "name": $0] },
            "incident_updates": [
                ["status": "identified", "body": body ?? "We have identified the issue.", "display_at": stamp(5)],
                ["status": "investigating", "body": "We are investigating.", "display_at": stamp(30)],
            ],
        ]
    }

    private static func report(_ data: Data, page: StatusPage = .anthropic) -> StatusReport {
        StatusReport.read(data, page: page, readAt: now)!
    }

    @Test("A calm page says nothing to any chat")
    func calm() {
        let report = Self.report(Self.summary())
        #expect(report.components.count == 3, "group headers are not components")
        #expect(ProviderOutage.read(report, agent: .claudeCode, model: "claude-opus-5-5") == nil)
    }

    @Test("An incident naming the chat's model is told, newest update first")
    func namedModel() throws {
        let report = Self.report(
            Self.summary(
                api: "partial_outage", code: "partial_outage",
                incidents: [
                    Self.incident(
                        "Elevated errors for Claude Fable 5.2, Claude Mythos 5.2 and Claude Opus 5.5 fast mode",
                        components: ["api", "code", "web"])
                ]))
        let outage = try #require(ProviderOutage.read(report, agent: .claudeCode, model: "claude-opus-5-5"))
        #expect(outage.tone == .danger)
        #expect(outage.health == .partialOutage)
        #expect(outage.parts.map(\.name) == ["Claude API (api.anthropic.com)", "Claude Code"])
        #expect(outage.latest == "We have identified the issue.")
        #expect(outage.link.absoluteString == "https://stspg.io/abc")
        #expect(outage.bannerLine.hasPrefix("Anthropic reports: Elevated errors"))
        #expect(outage.bandWords == "Anthropic: Partial outage")
    }

    @Test("An incident naming other models leaves the chat alone, even with the parts degraded")
    func otherModels() {
        let report = Self.report(
            Self.summary(
                api: "degraded_performance", code: "degraded_performance",
                incidents: [Self.incident("Elevated errors on Claude Haiku 4.5", impact: "minor", components: ["api", "code"])]))
        #expect(ProviderOutage.read(report, agent: .claudeCode, model: "claude-opus-5-5") == nil)
        #expect(ProviderOutage.read(report, agent: .claudeCode, model: "claude-haiku-4-5") != nil)
        #expect(
            ProviderOutage.read(report, agent: .claudeCode, model: nil) != nil,
            "a chat whose model nobody can name hears it")
    }

    @Test("Another door through the same company hears only the API, never Claude Code's own parts")
    func otherDoors() {
        let codeOnly = Self.report(
            Self.summary(
                code: "major_outage", incidents: [Self.incident("Claude Code sessions failing", components: ["code"])]))
        #expect(ProviderOutage.read(codeOnly, agent: .openCode, model: "claude-sonnet-5-5") == nil)
        #expect(ProviderOutage.read(codeOnly, agent: .claudeCode, model: "claude-sonnet-5-5")?.health == .majorOutage)
        let webOnly = Self.report(
            Self.summary(web: "major_outage", incidents: [Self.incident("claude.ai is down", components: ["web"])]))
        #expect(
            ProviderOutage.read(webOnly, agent: .claudeCode, model: "claude-sonnet-5-5") == nil,
            "the chat app being down is not news to a coding agent")
    }

    @Test("A component's state speaks even without an incident behind it")
    func stateOnly() throws {
        let report = Self.report(Self.summary(api: "degraded_performance"))
        let outage = try #require(ProviderOutage.read(report, agent: .claudeCode, model: "claude-opus-5-5"))
        #expect(outage.incident == nil)
        #expect(outage.tone == .attention)
        #expect(outage.headline == "Claude API (api.anthropic.com): Degraded performance")
        #expect(outage.parts.map(\.name) == ["Claude API (api.anthropic.com)"])
    }

    @Test("Maintenance under way is quiet and says so")
    func maintenance() throws {
        var window = Self.incident("Scheduled maintenance", impact: "none", components: ["api"], status: "in_progress")
        window["id"] = "maint"
        var upcoming = window
        upcoming["id"] = "later"
        upcoming["status"] = "scheduled"
        let report = Self.report(Self.summary(api: "under_maintenance", maintenance: [window, upcoming]))
        #expect(report.incidents.count == 1, "maintenance that has not begun is not news")
        let outage = try #require(ProviderOutage.read(report, agent: .claudeCode, model: nil))
        #expect(outage.tone == .quiet)
        #expect(outage.stateWords == "Maintenance")
    }

    @Test("Which page speaks for a chat")
    func pages() {
        #expect(ProviderOutage.page(agent: .claudeCode, selection: nil) == .anthropic)
        #expect(
            ProviderOutage.page(agent: .openCode, selection: .init(providerID: "anthropic", modelID: "claude-opus-5-5"))
                == .anthropic)
        #expect(ProviderOutage.page(agent: .omp, selection: .init(providerID: "openai", modelID: "gpt-5.2")) == .openai)
        #expect(ProviderOutage.page(agent: .openCode, selection: .init(providerID: "ollama", modelID: "qwen3:32b")) == nil)
        #expect(
            ProviderOutage.page(agent: .openCode, selection: .init(providerID: "llama-server", modelID: "claude-distill"))
                == nil, "a model on the person's own machine has no company to be down")
    }

    @Test("OpenAI's page is read through Responses and Codex")
    func openAI() throws {
        let root: [String: Any] = [
            "components": [
                ["id": "r", "name": "Responses", "status": "partial_outage"],
                ["id": "v", "name": "Voice mode", "status": "major_outage"],
                ["id": "c", "name": "Codex in ChatGPT Desktop", "status": "operational"],
            ],
            "incidents": [],
        ]
        let report = StatusReport.read(try JSONSerialization.data(withJSONObject: root), page: .openai, readAt: Self.now)!
        let outage = try #require(ProviderOutage.read(report, agent: .omp, model: "gpt-5.2"))
        #expect(outage.parts.map(\.name) == ["Responses"])
        #expect(outage.page.company == "OpenAI")
    }

    @Test("The band wears the outage as one fact that opens the card")
    func band() throws {
        let report = Self.report(Self.summary(api: "partial_outage"))
        var facts = StatusFacts()
        facts.outage = ProviderOutage.read(report, agent: .claudeCode, model: nil)
        let segment = try #require(facts.segments.first { $0.id == "outage" })
        #expect(segment.action == .providerStatus)
        #expect(segment.css == "seg-error")
        #expect(segment.text.hasSuffix("Anthropic: Partial outage"))
    }

    @Test("The desk asks at most every two minutes, drops a stale reading and keeps put-away news away")
    func desk() async throws {
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var now = ProviderStatusTests.now
            var fetches = 0
            var body = ProviderStatusTests.summary(api: "partial_outage")
        }
        let box = Box()
        let desk = ProviderStatusDesk(
            clock: { box.lock.withLock { box.now } },
            fetch: { _ in box.lock.withLock { box.fetches += 1; return box.body } })
        let selection = ModelSelection(providerID: "anthropic", modelID: "claude-opus-5-5")
        #expect(desk.outage(agent: .claudeCode, selection: selection, model: nil) == nil, "nothing is known yet")
        try await waitFor { desk.fresh(.anthropic) != nil }
        let first = try #require(desk.outage(agent: .claudeCode, selection: selection, model: nil))
        #expect(box.lock.withLock { box.fetches } == 1)

        box.lock.withLock { box.now = box.now.addingTimeInterval(90) }
        _ = desk.outage(agent: .claudeCode, selection: selection, model: nil)
        #expect(box.lock.withLock { box.fetches } == 1, "a page asked 90 seconds ago is not asked again")

        desk.putAway(first)
        #expect(desk.outage(agent: .claudeCode, selection: selection, model: nil) == nil)
        #expect(desk.outage(agent: .claudeCode, selection: selection, model: nil, includingPutAway: true) != nil)

        box.lock.withLock {
            box.fetches = 0
            box.body = ProviderStatusTests.summary(api: "major_outage")
            box.now = box.now.addingTimeInterval(60)
        }
        _ = desk.outage(agent: .claudeCode, selection: selection, model: nil)
        try await waitFor { desk.fresh(.anthropic)?.components.contains { $0.health == .majorOutage } == true }
        #expect(
            desk.outage(agent: .claudeCode, selection: selection, model: nil)?.health == .majorOutage,
            "news that changed is raised again")

        box.lock.withLock {
            box.body = Data("not json".utf8)
            box.now = box.now.addingTimeInterval(700)
        }
        #expect(desk.outage(agent: .claudeCode, selection: selection, model: nil) == nil, "a stale reading is dropped")
    }

    private func waitFor(_ condition: @escaping @Sendable () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("timed out")
    }

    @Test("Ages read in words")
    func ages() {
        #expect(ProviderOutage.ago(Self.now.addingTimeInterval(-20), now: Self.now) == "just now")
        #expect(ProviderOutage.ago(Self.now.addingTimeInterval(-4 * 60), now: Self.now) == "4 min ago")
        #expect(ProviderOutage.ago(Self.now.addingTimeInterval(-3 * 3600), now: Self.now) == "3 h ago")
    }
}
