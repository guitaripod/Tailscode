import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A chat on a server that keeps no marks (opencode) is read once and read everywhere: the bridge
/// on the same machine keeps the look, whatever name each profile saved the machine under.
extension DeviceStores {
  @Suite("Mark keepers")
  struct MarkKeepersTests {
    private let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    private func fresh() {
      let defaults = UserDefaults.standard
      for key in [SessionSeenStore.seenKey, SessionSeenStore.baselineKey] {
        defaults.removeObject(forKey: key)
      }
      MarkIntentStore.forgetAllForTesting()
      SessionOwners.forgetAllForTesting()
      MarkKeepers.forgetAllForTesting()
      MachineAddresses.resolver = { host in
        switch host {
        case "arch.tailnet.ts.net", "100.64.0.1": return ["100.64.0.1", "fd7a::1"]
        case "macbook.tailnet.ts.net", "100.64.0.2": return ["100.64.0.2"]
        default: return []
        }
      }
    }

    private func entry(
      _ id: String, profile: String, host: String, backend: AgentType, marks: Bool,
      updatedAt: Date? = nil
    ) -> SessionEntry {
      SessionEntry(
        profileID: profile, profileName: "machine", host: host, backendType: backend,
        session: AgentSession(
          id: id, agentType: backend, title: "A chat", createdAt: Date(timeIntervalSince1970: 1),
          updatedAt: updatedAt ?? epoch, pinned: marks ? false : nil,
          archived: marks ? false : nil))
    }

    @Test("The bridge on the same machine keeps an opencode server's looks, matched by address")
    func keeperIsTheBridgeOnTheSameMachine() async {
      fresh()
      MarkKeepers.learn([
        entry("a", profile: "oc-arch", host: "arch.tailnet.ts.net", backend: .openCode, marks: false),
        entry("b", profile: "cc-mac", host: "100.64.0.2", backend: .claudeCode, marks: true),
        entry("c", profile: "cc-arch", host: "100.64.0.1", backend: .claudeCode, marks: true),
        entry("d", profile: "omp-arch", host: "arch.tailnet.ts.net", backend: .omp, marks: true),
      ])
      #expect(await MarkKeepers.keeper(for: "oc-arch") == "cc-arch")
      #expect(await MarkKeepers.keeper(for: "cc-arch") == nil)
    }

    @Test("A machine with no bridge keeps its looks on each device")
    func noBridgeNoKeeper() async {
      fresh()
      MarkKeepers.learn([
        entry("a", profile: "oc-mac", host: "macbook.tailnet.ts.net", backend: .openCode, marks: false),
        entry("c", profile: "cc-arch", host: "100.64.0.1", backend: .claudeCode, marks: true),
        entry("e", profile: "old", host: "macbook.tailnet.ts.net", backend: .claudeCode, marks: false),
      ])
      #expect(await MarkKeepers.keeper(for: "oc-mac") == nil)
      #expect(await MarkKeepers.keeper(for: "unknown") == nil)
    }

    @Test("A bridge that answered it keeps nothing for others is passed over")
    func refusedKeeperIsPassedOver() async {
      fresh()
      MarkKeepers.learn([
        entry("a", profile: "oc-arch", host: "arch.tailnet.ts.net", backend: .openCode, marks: false),
        entry("c", profile: "cc-arch", host: "100.64.0.1", backend: .claudeCode, marks: true),
      ])
      MarkKeepers.refused("cc-arch")
      #expect(await MarkKeepers.keeper(for: "oc-arch") == nil)
    }

    @Test("A look this device made at a chat nobody kept is handed over, dated by when it was made")
    func handOverOffersOnlyWhatThisDeviceRead() {
      fresh()
      UserDefaults.standard.set(epoch.timeIntervalSince1970 - 3600, forKey: SessionSeenStore.baselineKey)
      UserDefaults.standard.set(
        ["read": epoch.timeIntervalSince1970 + 10, "aside": epoch.timeIntervalSince1970 - 5],
        forKey: SessionSeenStore.seenKey)
      SessionMarkSync.handOver(
        [
          "read": epoch, "aside": epoch, "old": epoch.addingTimeInterval(-7200),
          "new": epoch,
        ], of: "oc-arch")
      let offered = Dictionary(
        uniqueKeysWithValues: MarkIntentStore.all().map { ($0.sessionID, $0) })
      #expect(Set(offered.keys) == ["read", "old"])
      #expect(offered["read"]?.at == epoch.addingTimeInterval(10))
      #expect(offered["read"]?.updatedAt == epoch)
      #expect(offered["read"]?.profileID == "oc-arch")
      #expect(offered["old"]?.at == SessionMarks.beforeAnyDecision)
      #expect(offered.values.allSatisfy { $0.mark == .read && $0.on })
    }

    @Test("Marking hundreds read is one write, and the last press per chat is the one kept")
    func batchNoteKeepsTheLastPress() {
      fresh()
      let ids = (0..<400).map { "s\($0)" }
      SessionSeenStore.markSeen(ids)
      #expect(MarkIntentStore.all().count == 400)
      SessionSeenStore.markUnread("s3", updatedAt: epoch)
      let s3 = MarkIntentStore.all().filter { $0.sessionID == "s3" }
      #expect(s3.count == 1)
      #expect(s3.first?.on == false)
      #expect(s3.first?.updatedAt == epoch)
      #expect(s3.first?.change.updatedAt == epoch)
    }

    @Test("A server's old read mark the baseline already covers is not written back")
    func oldMarksTheBaselineCoversAreSkipped() {
      #expect(MarkReconcile.alreadyRead(local: nil, readAt: 100, updatedAt: 90, baseline: 200))
      #expect(!MarkReconcile.alreadyRead(local: nil, readAt: 100, updatedAt: 150, baseline: 200))
      #expect(!MarkReconcile.alreadyRead(local: nil, readAt: 300, updatedAt: 290, baseline: 200))
      #expect(!MarkReconcile.alreadyRead(local: 50, readAt: 100, updatedAt: 90, baseline: 200))
      #expect(!MarkReconcile.alreadyRead(local: nil, readAt: 100, updatedAt: 90, baseline: 0))
    }
  }
}
