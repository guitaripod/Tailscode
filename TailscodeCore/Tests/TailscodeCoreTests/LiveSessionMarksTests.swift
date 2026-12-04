import AgentTestSupport
import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// Runs only against a real bridge, on a scratch home that holds throwaway chats:
/// `TAILSCODE_LIVE_BRIDGE=http://127.0.0.1:14199 TAILSCODE_LIVE_PASSWORD=scratch swift test --filter LiveSessionMarksTests`.
/// This device is the stores; "another device" is a second backend talking to the same bridge.
extension DeviceStores {
  @Suite("Live session marks")
  struct LiveSessionMarksTests {
    private static func backend() -> (any CodingAgentBackend)? {
      let env = ProcessInfo.processInfo.environment
      guard let url = env["TAILSCODE_LIVE_BRIDGE"].flatMap(URL.init(string:)),
        let password = env["TAILSCODE_LIVE_PASSWORD"]
      else { return nil }
      return ClaudeCodeBackend(
        config: ServerConfig(
          baseURL: url, credentials: BasicCredentials(username: "claude", password: password)))
    }

    private func clean() {
      let defaults = UserDefaults.standard
      for key in [
        SessionPinStore.storageKey, SessionPinStore.stampsKey, ArchivedChatStore.storageKey,
        SessionSeenStore.seenKey,
      ] {
        defaults.removeObject(forKey: key)
      }
      SavedChatStore.forgetForTesting()
      MarkIntentStore.forgetAllForTesting()
      SessionOwners.forgetAllForTesting()
    }

    private func entries(_ backend: any CodingAgentBackend) async throws -> [SessionEntry] {
      try await backend.listSessions().map {
        SessionEntry(
          profileID: "live", profileName: "scratch", host: "127.0.0.1", backendType: .claudeCode,
          session: $0)
      }
    }

    @Test("A mark made elsewhere reaches this device through the stream, and one made here reaches elsewhere")
    func roundTrip() async throws {
      guard let other = Self.backend(), let mine = Self.backend() else { return }
      clean()
      let listing = try await entries(mine)
      let target = try #require(listing.first?.session.id)
      #expect(listing.allSatisfy { $0.session.reportsMarks })

      let changes = try #require(
        await (mine as? SessionListStreaming)?.sessionListChanges())
      let arrival = Task { () -> AgentSession? in
        for await change in changes {
          if case .upsert(let session) = change, session.id == target, session.pinned == true {
            return session
          }
        }
        return nil
      }
      try await other.setSessionMarks(target, SessionMarkChange(pinned: true))
      let pinned = try await withDeadline(seconds: 6) { await arrival.value }
      #expect(pinned?.pinnedAt != nil)
      let entry = SessionEntry(
        profileID: "live", profileName: "scratch", host: "127.0.0.1", backendType: .claudeCode,
        session: try #require(pinned))
      SessionMarks.reconcile(with: [entry])
      #expect(SessionPinStore.contains(profileID: "live", sessionID: target))

      SessionSeenStore.markUnread(target, updatedAt: listing[0].session.updatedAt)
      let delivered = await SessionMarkSync.drain(backendFor: { _ in mine })
      #expect(delivered)
      try await Task.sleep(for: .milliseconds(1600))
      let after = try await other.listSessions().first { $0.id == target }
      let readAt = try #require(after?.readAt)
      #expect(readAt < listing[0].session.updatedAt)

      SessionSeenStore.markSeen(target)
      _ = await SessionMarkSync.drain(backendFor: { _ in mine })
      try await Task.sleep(for: .milliseconds(1600))
      let seen = try await other.listSessions().first { $0.id == target }
      #expect((seen?.readAt ?? .distantPast) >= listing[0].session.updatedAt)

      try await other.setSessionMarks(target, SessionMarkChange(pinned: false))
      clean()
    }

    @Test("An older decision delivered late does not overrule a newer one")
    func lateDeliveryLoses() async throws {
      guard let backend = Self.backend() else { return }
      let listing = try await backend.listSessions()
      let target = try #require(listing.last?.id)
      let now = Date()
      try await backend.setSessionMarks(
        target, SessionMarkChange(archived: true, at: now))
      try await backend.setSessionMarks(
        target, SessionMarkChange(archived: false, at: now.addingTimeInterval(-60)))
      try await Task.sleep(for: .milliseconds(1600))
      let held = try await backend.listSessions().first { $0.id == target }
      #expect(held?.archived == true)
      try await backend.setSessionMarks(
        target, SessionMarkChange(archived: false, at: now.addingTimeInterval(1)))
    }

    @Test("A look at an opencode chat on this machine is kept by its bridge and read back elsewhere")
    func foreignReadRoundTrip() async throws {
      guard let mine = Self.backend() else { return }
      clean()
      MarkKeepers.forgetAllForTesting()
      let opencode = MockBackend(agentType: .openCode, script: [])
      let resolve: SessionMarkSync.BackendFor = { $0 == "live" ? mine : opencode }
      let chat = "ses_live_\(UUID().uuidString.prefix(8))"
      let moved = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down) - 60)
      let foreign = SessionEntry(
        profileID: "oc", profileName: "scratch", host: "127.0.0.1", backendType: .openCode,
        session: AgentSession(
          id: chat, agentType: .openCode, title: "An opencode chat",
          createdAt: moved.addingTimeInterval(-600), updatedAt: moved))
      SessionMarks.reconcile(with: try await entries(mine) + [foreign])
      #expect(await MarkKeepers.keeper(for: "oc") == "live")

      SessionSeenStore.markSeen(chat)
      #expect(MarkIntentStore.all().first { $0.sessionID == chat }?.profileID == "oc")
      #expect(await SessionMarkSync.drain(backendFor: resolve))
      #expect(MarkIntentStore.all().isEmpty)
      let kept = try #require(try await mine.readMarks(of: [chat])[chat])
      #expect(kept >= moved)

      UserDefaults.standard.removeObject(forKey: SessionSeenStore.seenKey)
      UserDefaults.standard.set(moved.timeIntervalSince1970 - 3600, forKey: SessionSeenStore.baselineKey)
      #expect(SessionSeenStore.unreadEvaluator()(chat, moved))
      try await Task.sleep(for: .seconds(MarkIntentStore.settling + 0.5))
      await SessionMarkSync.lookUp([chat: moved], of: "oc", backendFor: resolve)
      #expect(!SessionSeenStore.unreadEvaluator()(chat, moved))

      SessionSeenStore.markUnread(chat, updatedAt: moved)
      #expect(await SessionMarkSync.drain(backendFor: resolve))
      let aside = try #require(try await mine.readMarks(of: [chat])[chat])
      #expect(aside < moved)
      UserDefaults.standard.removeObject(forKey: SessionSeenStore.seenKey)
      try await Task.sleep(for: .seconds(MarkIntentStore.settling + 0.5))
      await SessionMarkSync.lookUp([chat: moved], of: "oc", backendFor: resolve)
      #expect(SessionSeenStore.unreadEvaluator()(chat, moved))
      #expect(MarkIntentStore.all().isEmpty)
      clean()
    }

    @Test("A bridge too old to keep looks for others is read as keeping none")
    func oldBridgeRefusesLookups() async throws {
      guard Self.backend() != nil else { return }
      let stale = OldBridge()
      do {
        _ = try await stale.backend.readMarks(of: ["ses_x"])
        Issue.record("an old bridge's 404 must read as unsupported")
      } catch AgentError.unsupported {
      }
    }

    private func withDeadline<T: Sendable>(
      seconds: Double, _ work: @escaping @Sendable () async -> T?
    ) async throws -> T? {
      try await withThrowingTaskGroup(of: T?.self) { group in
        group.addTask { await work() }
        group.addTask {
          try await Task.sleep(for: .seconds(seconds))
          return nil
        }
        let first = try await group.next() ?? nil
        group.cancelAll()
        return first
      }
    }
  }
}

/// A bridge older than marks protocol 2: a route it never had answers 404.
private struct OldBridge {
  let backend = ClaudeCodeBackend(
    config: ServerConfig(
      baseURL: URL(string: ProcessInfo.processInfo.environment["TAILSCODE_LIVE_BRIDGE"]!)!
        .appendingPathComponent("no-such-prefix"),
      credentials: BasicCredentials(
        username: "claude",
        password: ProcessInfo.processInfo.environment["TAILSCODE_LIVE_PASSWORD"] ?? "")))
}
