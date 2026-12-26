import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A demo that is over leaves nothing behind that would open nowhere.
extension DeviceStores {
    @Suite("A demo that is over", .serialized)
    struct PastDemoTests {
        private static let demo = SplitPaneSession(profileID: DemoWorld.claudeProfile.id, sessionID: "demo-c1")
        private static let own = SplitPaneSession(profileID: "studio", sessionID: "s1")

        /// A demo dresses every model of the process, which the suites beside this one read.
        init() { MarkLookStore.pose(.automatic) }

        @Test("Only the demo's own machines are part of it, and only once it is over")
        func whatIsOver() {
            defer { DemoMode.leave() }
            DemoMode.leave()
            #expect(DemoWorld.profiles.allSatisfy { DemoMode.isOver(for: $0.id) })
            #expect(!DemoMode.isOver(for: "studio"))
            DemoMode.enterForThisLaunch()
            #expect(!DemoWorld.profiles.contains { DemoMode.isOver(for: $0.id) })
        }

        @Test("A pane that held one of its chats comes back empty, and every other one as it was")
        func arrangementWithoutIt() throws {
            defer { DemoMode.leave() }
            let layout = try #require(SplitEven.layout(count: 3, as: .grid))
            let panes = layout.paneIDs
            let saved = SplitSnapshot(
                layout: layout,
                contents: [
                    panes[0].raw: .chat(Self.demo), panes[1].raw: .chat(Self.own), panes[2].raw: .web("https://example.com"),
                ],
                pinned: [panes[1].raw])
            DemoMode.enterForThisLaunch()
            #expect(saved.leavingOutAPastDemo == saved)
            DemoMode.leave()
            let restored = saved.leavingOutAPastDemo
            #expect(restored.content(for: panes[0]) == .empty)
            #expect(restored.session(for: panes[1]) == Self.own)
            #expect(restored.content(for: panes[2]) == .web("https://example.com"))
            #expect(restored.layout == saved.layout && restored.isPinned(panes[1]))
        }
    }
}
