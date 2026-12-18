import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// One chat driven from two devices runs on the newest word about its model: a turn begun on
/// another device after this one's pick outranks the pick, and a pick made after it stays.
extension DeviceStores {
    @Suite("A chat follows the model its newest turn ran")
    struct ModelFollowTests {
        static let context = "follow"
        static let catalog = [
            ModelInfo(id: "opus", name: "Opus", providerID: "claude"),
            ModelInfo(id: "sonnet", name: "Sonnet", providerID: "claude"),
            ModelInfo(id: "deepseek-v4", name: "DeepSeek V4", providerID: "opencode"),
            ModelInfo(id: "qwen-daily", name: "Qwen Daily", providerID: "llama"),
        ]
        static let opus = ModelSelection(providerID: "claude", modelID: "opus")
        static let sonnet = ModelSelection(providerID: "claude", modelID: "sonnet")

        init() {
            ModelCatalogStore.forget(Self.context)
            ModelCatalogStore.store(Self.catalog, for: Self.context)
        }

        private func answer(_ id: String, _ model: String, _ provider: String?, at seconds: TimeInterval)
            -> ChatMessage
        {
            ChatMessage(
                id: id, role: .assistant, agentType: .claudeCode,
                parts: [MessagePart(id: id + "-t", kind: .text("text"))],
                createdAt: Date(timeIntervalSince1970: seconds), isStreaming: false,
                providerID: provider, modelID: model)
        }

        private func adoption(
            picked: ModelSelection?, pickedAt: TimeInterval?, _ messages: [ChatMessage]
        ) -> ModelFollow.Adoption? {
            ModelFollow.adoption(
                picked: picked, pickedAt: pickedAt.map(Date.init(timeIntervalSince1970:)),
                messages: messages, catalog: Self.catalog, contextID: Self.context)
        }

        @Test func aTurnFromElsewhereAfterThePickWins() {
            let found = adoption(
                picked: Self.opus, pickedAt: 100,
                [answer("a1", "opus", "claude", at: 90), answer("a2", "claude-sonnet-5", "claude", at: 200)])
            #expect(found == ModelFollow.Adoption(model: Self.sonnet, at: Date(timeIntervalSince1970: 200)))
        }

        private func prompt(_ id: String, at seconds: TimeInterval) -> ChatMessage {
            ChatMessage(
                id: id, role: .user, agentType: .claudeCode,
                parts: [MessagePart(id: id + "-t", kind: .text("text"))],
                createdAt: Date(timeIntervalSince1970: seconds), isStreaming: false)
        }

        @Test func aTurnAlreadyRunningWhenThePickWasMadeKeepsThePick() {
            #expect(
                adoption(
                    picked: Self.sonnet, pickedAt: 100,
                    [
                        prompt("u1", at: 50), answer("a1", "opus", "claude", at: 60),
                        answer("a2", "opus", "claude", at: 150),
                    ]) == nil)
        }

        @Test func aTurnPromptedAfterThePickFromElsewhereStillWins() {
            let found = adoption(
                picked: Self.sonnet, pickedAt: 100,
                [
                    prompt("u1", at: 50), answer("a1", "sonnet", "claude", at: 60),
                    prompt("u2", at: 150), answer("a2", "opus", "claude", at: 160),
                ])
            #expect(found?.model == Self.opus)
        }

        @Test func aPickMadeAfterTheNewestTurnStays() {
            #expect(
                adoption(
                    picked: Self.opus, pickedAt: 300,
                    [answer("a1", "sonnet", "claude", at: 200)]) == nil)
        }

        @Test func anAliasAgainstTheIdItResolvesToIsTheSameModel() {
            #expect(
                adoption(
                    picked: Self.opus, pickedAt: 100,
                    [answer("a1", "claude-opus-5-5", "claude", at: 200)]) == nil)
        }

        @Test func aPickWithNoTimeIsOlderThanAnyTurn() {
            let found = adoption(
                picked: Self.opus, pickedAt: nil, [answer("a1", "deepseek-v4", "opencode", at: 5)])
            #expect(found?.model == ModelSelection(providerID: "opencode", modelID: "deepseek-v4"))
        }

        @Test func theServersChoiceFollowsOnlyAChatThatChangedModel() {
            #expect(adoption(picked: nil, pickedAt: nil, [answer("a1", "opus", "claude", at: 5)]) == nil)
            let found = adoption(
                picked: nil, pickedAt: 10,
                [answer("a1", "opus", "claude", at: 5), answer("a2", "sonnet", "claude", at: 20)])
            #expect(found?.model == Self.sonnet)
        }

        @Test func aModelTheCatalogCannotPlaceIsNeverInvented() {
            #expect(
                adoption(
                    picked: Self.opus, pickedAt: 1,
                    [answer("a1", "mystery-model", nil, at: 20)]) == nil)
        }

        @Test func eachAnswerIsJudgedOnceHoweverManyTokensArrive() {
            var follow = ModelFollow()
            let messages = [answer("a1", "qwen-daily", "llama", at: 50)]
            let first = follow.check(
                picked: Self.opus, pickedAt: Date(timeIntervalSince1970: 1), messages: messages,
                catalog: Self.catalog, contextID: Self.context)
            #expect(first?.model == ModelSelection(providerID: "llama", modelID: "qwen-daily"))
            #expect(
                follow.check(
                    picked: Self.opus, pickedAt: Date(timeIntervalSince1970: 1), messages: messages,
                    catalog: Self.catalog, contextID: Self.context) == nil)
        }

        @Test func followingStampsTheTurnsMomentWithoutCountingAPick() {
            ChatRehomingTests.fresh()
            ModelCatalogStore.store(Self.catalog, for: Self.context)
            let moment = Date(timeIntervalSince1970: 1_000)
            ModelPreferenceStore.follow(Self.sonnet, forKey: "follow/s1", at: moment)
            #expect(ModelPreferenceStore.model(forKey: "follow/s1") == Self.sonnet)
            #expect(ModelPreferenceStore.pickedAt(forKey: "follow/s1") == moment)
            #expect(RecentModelsStore.all().isEmpty)
            #expect(ModelPreferenceStore.globalModel(forContextID: Self.context) == nil)
        }
    }
}
