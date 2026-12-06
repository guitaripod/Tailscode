import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Chat list narrowing at fleet size")
struct ChatListNarrowingBenchTests {
    typealias F = ChatListFixtures

    /// Eighteen hundred chats over four machines and twelve projects, a few working, waiting and
    /// unread, with titles long enough to search through.
    static func fleet(_ count: Int = 1800) -> [SessionRowModel] {
        let machines = ["studio", "workshop", "Café-mini", "build-box"]
        let projects = ["pulse", "acme-api", "acme-web", "infra", "tokenizer", "billing", "docs", "ios", "mac", "linux", "site", "ml"]
        let verbs = ["Fix", "Refactor", "Write", "Benchmark", "Explain", "Ship", "Hunt", "Résumé"]
        let nouns = ["the reconnect test", "auth flow", "pricing page", "memory leak", "release notes", "tokenizer", "CI runners", "settings screen"]
        return (0..<count).map { index in
            let entry = F.entry(
                "s\(index)", on: machines[index % machines.count],
                title: "\(verbs[index % verbs.count]) \(nouns[(index / 3) % nouns.count]) \(index)",
                project: projects[(index / 7) % projects.count], ago: Double(index) * 900,
                active: index % 97 == 0, said: index % 5 == 0 ? "Shipped it." : nil,
                model: index % 11 == 0 ? "claude-sonnet-5" : "claude-opus-5",
                task: index % 97 == 0 ? "Running swift test" : nil)
            return F.row(
                entry, presence: index % 89 == 0 ? .awaitingApproval : .unobserved, unread: index % 6 == 0)
        }
    }

    @Test("The same query finds the same chats however it is typed")
    func sameAnswer() {
        let rows = Self.fleet()
        let a = ChatListNarrowing.apply(rows, scope: .all, filter: ChatListFilter(text: "Tokenizer RESUME"))
        let b = ChatListNarrowing.apply(rows, scope: .all, filter: ChatListFilter(text: "  résumé   tokenizer "))
        #expect(F.ids(a.rows) == F.ids(b.rows))
        #expect(!a.rows.isEmpty)
    }

    @Test(
        "release microbenchmark: a keystroke over 1,800 chats narrows and files them inside a frame",
        .enabled(if: ProcessInfo.processInfo.environment["CHAT_LIST_BENCH"] != nil))
    func keystroke() {
        let rows = Self.fleet()
        let clock = ContinuousClock()
        let queries = ["a", "au", "aut", "auth", "auth f", "auth fl", "pulse", "café", "swift test", "zzz"]
        var worst = Duration.zero
        var samples: [Duration] = []
        for _ in 0..<5 {
            for query in queries {
                let spent = clock.measure {
                    let narrowed = ChatListNarrowing.apply(
                        rows, scope: .all, filter: ChatListFilter(unreadOnly: query.count % 2 == 0, text: query))
                    _ = groupIntoListSections(narrowed.rows, now: F.now)
                }
                samples.append(spent)
                worst = max(worst, spent)
            }
        }
        samples.sort()
        let median = samples[samples.count / 2]
        print("chat list keystroke over \(rows.count) rows: median \(median), worst \(worst)")
        #expect(worst < .milliseconds(16))

        let untyped = clock.measure {
            _ = ChatListNarrowing.apply(rows, scope: .all, filter: ChatListFilter())
        }
        let typed = clock.measure {
            _ = ChatListNarrowing.apply(rows, scope: .all, filter: ChatListFilter(text: "auth"))
        }
        print("walking 1,800 rows with nothing typed: \(untyped); with a word typed: \(typed)")
        #expect(untyped * 4 < typed, "a walk with nothing typed folds no row's words")
    }
}
