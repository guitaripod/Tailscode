import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// What a device kept about a server's chats goes where those chats went: nothing a person made
/// is left under a server that is no longer listed, and nothing is spelled the old server's way.
extension DeviceStores {
    @Suite("What follows a server's chats to the bridge")
    struct ChatRehomingTests {
        static let bridgeModels = [
            ModelInfo(id: "fable", name: "Fable", providerID: "claude"),
            ModelInfo(
                id: "anthropic/claude-sonnet-5", name: "anthropic/Claude Sonnet 5", providerID: "opencode",
                agentName: "opencode"),
            ModelInfo(id: "kimi-code/k3", name: "kimi-code/Kimi K3", providerID: "opencode", agentName: "opencode"),
        ]

        static func fresh() {
            let defaults = UserDefaults.standard
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("tailscode.") {
                defaults.removeObject(forKey: key)
            }
            SavedChatStore.forgetForTesting()
            MarkIntentStore.forgetAllForTesting()
            SessionOwners.forgetAllForTesting()
            DraftStore.forgetMemo()
            try? FileManager.default.removeItem(at: DraftStore.url)
            DraftStore.forgetMemo()
            SendQueueStore.removeAll()
            HeldSendStore.removeAll()
            ModelCatalogStore.forget("oc")
            ModelCatalogStore.forget("bridge")
            ModelCatalogStore.forget("omp")
        }

        private func fold(sessions: [String: String] = [:], from: String = "oc", to: String = "bridge") -> ChatRehoming {
            ChatRehoming(
                from: from, to: to, sessions: sessions, name: "Studio", agentID: from == "omp" ? "omp" : "opencode",
                models: Self.bridgeModels)
        }

        private func entry(_ id: String, profile: String, backend: AgentType = .openCode) -> SessionEntry {
            SessionEntry(
                profileID: profile, profileName: "studio opencode", host: "studio.example.ts.net",
                backendType: backend,
                session: AgentSession(
                    id: id, agentType: backend, title: "Parser rewrite", directory: "/home/me/parser",
                    createdAt: Date(timeIntervalSince1970: 1_800_000_000),
                    updatedAt: Date(timeIntervalSince1970: 1_800_000_500)))
        }

        @Test("Pins keep their order and the moment each was made")
        func pins() {
            Self.fresh()
            SessionPinStore.adopt(
                order: ["oc/ses_a", "other/ses_x", "oc/ses_b"],
                stamps: ["oc/ses_a": 10, "other/ses_x": 20, "oc/ses_b": 30])
            DeviceShelves.rehome(fold())
            #expect(SessionPinStore.all() == ["bridge/ses_a", "other/ses_x", "bridge/ses_b"])
            #expect(SessionPinStore.stamps() == ["bridge/ses_a": 10, "other/ses_x": 20, "bridge/ses_b": 30])
        }

        @Test("A chat pinned under both servers is pinned once, from when it was first pinned")
        func pinnedTwice() {
            Self.fresh()
            SessionPinStore.adopt(
                order: ["bridge/ses_a", "oc/ses_a"], stamps: ["bridge/ses_a": 50, "oc/ses_a": 10])
            DeviceShelves.rehome(fold())
            #expect(SessionPinStore.all() == ["bridge/ses_a"])
            #expect(SessionPinStore.stamps() == ["bridge/ses_a": 10])
        }

        @Test("The archive follows, and another server's is left alone")
        func archive() {
            Self.fresh()
            ArchivedChatStore.adopt(add: ["oc/ses_a", "other/ses_x"], remove: [])
            DeviceShelves.rehome(fold())
            #expect(ArchivedChatStore.all() == ["bridge/ses_a", "other/ses_x"])
        }

        @Test("A saved chat is filed under the bridge, with the bridge's name and kind")
        func saved() throws {
            Self.fresh()
            SavedChatStore.save(entry("ses_a", profile: "oc"))
            DeviceShelves.rehome(fold())
            let chat = try #require(SavedChatStore.all().first)
            #expect(SavedChatStore.all().count == 1)
            #expect(chat.profileID == "bridge")
            #expect(chat.sessionID == "ses_a")
            #expect(chat.profileName == "Studio")
            #expect(chat.backend == .claudeCode)
            #expect(chat.title == "Parser rewrite")
            #expect(SavedChatStore.pending().map(\.profileID) == ["bridge"])
        }

        @Test("Every box's draft follows its chat, and the new-chat draft follows its folder")
        func drafts() {
            Self.fresh()
            DraftStore.record("half a thought", for: .chat(profileID: "oc", sessionID: "ses_a"))
            DraftStore.record("keep the tests", for: .compaction(profileID: "oc", sessionID: "ses_a"))
            DraftStore.record("ship it", for: .goal(profileID: "oc", sessionID: "ses_a"))
            DraftStore.record("the second one", for: .answer(profileID: "oc", sessionID: "ses_a", questionID: "q#1"))
            DraftStore.record("a new chat", for: .home(profileID: "oc", directory: "/home/me/parser"))
            DraftStore.record("a quick one", for: .quickAsk(profileID: "oc"))
            DraftStore.record("elsewhere", for: .chat(profileID: "other", sessionID: "ses_a"))
            DeviceShelves.rehome(fold())
            DraftStore.forgetMemo()
            #expect(DraftStore.text(for: .chat(profileID: "bridge", sessionID: "ses_a")) == "half a thought")
            #expect(DraftStore.text(for: .compaction(profileID: "bridge", sessionID: "ses_a")) == "keep the tests")
            #expect(DraftStore.text(for: .goal(profileID: "bridge", sessionID: "ses_a")) == "ship it")
            #expect(
                DraftStore.text(for: .answer(profileID: "bridge", sessionID: "ses_a", questionID: "q#1"))
                    == "the second one")
            #expect(DraftStore.text(for: .home(profileID: "bridge", directory: "/home/me/parser")) == "a new chat")
            #expect(DraftStore.text(for: .quickAsk(profileID: "bridge")) == "a quick one")
            #expect(DraftStore.text(for: .chat(profileID: "oc", sessionID: "ses_a")).isEmpty)
            #expect(DraftStore.text(for: .chat(profileID: "other", sessionID: "ses_a")) == "elsewhere")
        }

        @Test("Of two drafts for one box, the one touched last is kept")
        func draftCollision() {
            Self.fresh()
            DraftStore.record("older, on the bridge", for: .chat(profileID: "bridge", sessionID: "ses_a"))
            DraftStore.record("newer, on opencode", for: .chat(profileID: "oc", sessionID: "ses_a"))
            DeviceShelves.rehome(fold())
            #expect(DraftStore.text(for: .chat(profileID: "bridge", sessionID: "ses_a")) == "newer, on opencode")
        }

        @Test("A message still waiting to go waits under the bridge, its model spelled the bridge's way")
        func waitingMessages() throws {
            Self.fresh()
            let sonnet = ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5")
            let unknown = ModelSelection(providerID: "nobody", modelID: "nothing")
            SendQueueStore.save(
                SendQueue(items: [
                    QueuedSend(text: "then run the tests", model: sonnet, effort: "high"),
                    QueuedSend(text: "and push", model: unknown),
                ]), profileID: "oc", sessionID: "ses_a")
            DeviceShelves.rehome(fold())
            #expect(SendQueueStore.queue(profileID: "oc", sessionID: "ses_a").isEmpty)
            let queue = SendQueueStore.queue(profileID: "bridge", sessionID: "ses_a")
            #expect(queue.items.map(\.text) == ["then run the tests", "and push"])
            #expect(queue.items[0].model == ModelSelection(providerID: "opencode", modelID: "anthropic/claude-sonnet-5"))
            #expect(queue.items[0].effort == "high")
            #expect(queue.items[1].model == nil)
        }

        @Test("A decision not yet told to a server is told to the bridge")
        func undeliveredDecisions() {
            Self.fresh()
            MarkIntentStore.note(sessionID: "ses_a", profileID: "oc", mark: .pinned, on: true)
            MarkIntentStore.note(sessionID: "ses_x", profileID: "other", mark: .pinned, on: true)
            SessionOwners.remember([entry("ses_a", profile: "oc")])
            DeviceShelves.rehome(fold())
            let intents = MarkIntentStore.all()
            #expect(intents.first { $0.sessionID == "ses_a" }?.profileID == "bridge")
            #expect(intents.first { $0.sessionID == "ses_x" }?.profileID == "other")
            #expect(SessionOwners.profile(of: "ses_a") == "bridge")
        }

        @Test("Starred and recent folders are the bridge's too, each once")
        func folders() {
            Self.fresh()
            FileBrowserFavorites.add("/home/me/parser", for: "oc")
            FileBrowserFavorites.add("/home/me/site", for: "oc")
            FileBrowserFavorites.add("/home/me/site", for: "bridge")
            FileBrowserRecents.record("/home/me/parser", for: "oc")
            DeviceShelves.rehome(fold())
            #expect(Set(FileBrowserFavorites.all(for: "bridge")) == ["/home/me/parser", "/home/me/site"])
            #expect(FileBrowserFavorites.all(for: "bridge").count == 2)
            #expect(FileBrowserRecents.all(for: "bridge") == ["/home/me/parser"])
            #expect(FileBrowserFavorites.all(for: "oc").isEmpty)
        }

        @Test("The model a chat, a new chat and a quick ask run on is the same model on the bridge")
        func models() {
            Self.fresh()
            let sonnet = ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5")
            let kimi = ModelSelection(providerID: "kimi-code", modelID: "k3")
            ModelPreferenceStore.recordPick(sonnet, sessionKey: "oc/ses_a", contextID: "oc")
            EffortPreferenceStore.recordPick("high", sessionKey: "oc/ses_a", contextID: "oc")
            ModelPreferenceStore.setGlobalModel(kimi, forContextID: QuickAskDefaults.contextID(forProfileID: "oc"))
            ModelPreferenceStore.setGlobalModel(
                ModelSelection(providerID: "nobody", modelID: "nothing"), forContextID: "oc/ses_b")
            QuickAskDefaults.record(profileID: "oc")
            DeviceShelves.rehome(fold())
            let hosted = ModelSelection(providerID: "opencode", modelID: "anthropic/claude-sonnet-5")
            #expect(ModelPreferenceStore.model(forKey: "bridge/ses_a") == hosted)
            #expect(ModelPreferenceStore.globalModel(forContextID: "bridge") == hosted)
            #expect(EffortPreferenceStore.effort(forKey: "bridge/ses_a") == "high")
            #expect(EffortPreferenceStore.globalEffort(forContextID: "bridge") == "high")
            #expect(
                ModelPreferenceStore.globalModel(forContextID: QuickAskDefaults.contextID(forProfileID: "bridge"))
                    == ModelSelection(providerID: "opencode", modelID: "kimi-code/k3"))
            #expect(ModelPreferenceStore.model(forKey: "oc/ses_a") == nil)
            #expect(ModelPreferenceStore.model(forKey: "bridge/ses_b") == nil)
            #expect(ModelPreferenceStore.model(forKey: "oc/ses_b") == nil)
            #expect(QuickAskDefaults.lastProfileID == "bridge")
            #expect(ModelCatalogStore.cached("bridge") == Self.bridgeModels)
        }

        @Test("A starred model and a pinned pair the old server offered are starred under the bridge's name for it")
        func stars() {
            Self.fresh()
            let sonnet = ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5")
            let other = ModelSelection(providerID: "openrouter", modelID: "some/model")
            ModelCatalogStore.record([ModelInfo(id: "claude-sonnet-5", name: "Claude Sonnet 5", providerID: "anthropic")], for: "oc")
            ModelFavoritesStore.replace([sonnet, other])
            ModelPresetStore.pin(ModelPreset(selection: sonnet, effort: .level("high")))
            DeviceShelves.rehome(fold())
            let hosted = ModelSelection(providerID: "opencode", modelID: "anthropic/claude-sonnet-5")
            #expect(ModelPresetStore.explicit() == [ModelPreset(selection: hosted, effort: .level("high"))])
            #expect(ModelFavoritesStore.all().contains(other))
            #expect(!ModelFavoritesStore.all().contains(sonnet))
        }

        @Test("A server changed in place keeps its entry, and Oh My Pi's chats go by Oh My Pi's ids")
        func inPlaceWithFormerIDs() {
            Self.fresh()
            let former = ["A1B2": "0199-session", "C3D4": "0200-session"]
            SessionPinStore.adopt(order: ["omp/A1B2", "omp/0300-session"], stamps: ["omp/A1B2": 5])
            ArchivedChatStore.adopt(add: ["omp/C3D4"], remove: [])
            SavedChatStore.save(entry("A1B2", profile: "omp", backend: .omp))
            DraftStore.record("to the pi", for: .chat(profileID: "omp", sessionID: "A1B2"))
            DraftStore.record("a new one", for: .home(profileID: "omp", directory: nil))
            UserDefaults.standard.set(["A1B2": 100.0, "0199-session": 40.0, "kept": 7.0], forKey: SessionSeenStore.seenKey)
            EffortPreferenceStore.setEffort("max", forKey: "omp/A1B2")
            DeviceShelves.rehome(fold(sessions: former, from: "omp", to: "omp"))
            #expect(SessionPinStore.all() == ["omp/0199-session", "omp/0300-session"])
            #expect(SessionPinStore.stamps() == ["omp/0199-session": 5])
            #expect(ArchivedChatStore.all() == ["omp/0200-session"])
            #expect(SavedChatStore.all().map(\.sessionID) == ["0199-session"])
            #expect(SavedChatStore.all().first?.backend == .claudeCode)
            #expect(DraftStore.text(for: .chat(profileID: "omp", sessionID: "0199-session")) == "to the pi")
            #expect(DraftStore.text(for: .home(profileID: "omp", directory: nil)) == "a new one")
            #expect(SessionSeenStore.values() == ["0199-session": 100.0, "kept": 7.0])
            #expect(EffortPreferenceStore.effort(forKey: "omp/0199-session") == "max")
            #expect(EffortPreferenceStore.effort(forKey: "omp/A1B2") == nil)
        }

        @Test("Moving twice changes nothing the second time")
        func idempotent() {
            Self.fresh()
            SessionPinStore.adopt(order: ["oc/ses_a"], stamps: ["oc/ses_a": 10])
            DraftStore.record("half a thought", for: .chat(profileID: "oc", sessionID: "ses_a"))
            ModelPreferenceStore.setGlobalModel(
                ModelSelection(providerID: "anthropic", modelID: "claude-sonnet-5"), forContextID: "oc")
            DeviceShelves.rehome(fold())
            let pins = SessionPinStore.all()
            let model = ModelPreferenceStore.globalModel(forContextID: "bridge")
            DeviceShelves.rehome(fold())
            #expect(SessionPinStore.all() == pins)
            #expect(ModelPreferenceStore.globalModel(forContextID: "bridge") == model)
            #expect(DraftStore.text(for: .chat(profileID: "bridge", sessionID: "ses_a")) == "half a thought")
        }

        @Test("A model the bridge offers under the same name is kept as it is")
        func sameModel() {
            let move = fold()
            let fable = ModelSelection(providerID: "claude", modelID: "fable")
            #expect(move.model(fable) == fable)
            #expect(move.model(ModelSelection(providerID: "kimi-code", modelID: "K3"))
                == ModelSelection(providerID: "opencode", modelID: "kimi-code/k3"))
            #expect(move.model(ModelSelection(providerID: "nobody", modelID: "nothing")) == nil)
        }
    }
}
