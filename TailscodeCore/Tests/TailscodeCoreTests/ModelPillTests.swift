import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// What the composer's pill wears. Nested under `DeviceStores` because the party's names live in
/// the one shared `UserDefaults`.
extension DeviceStores {
    @Suite struct ModelPillTests {
        private static let keys = ["tailscode.modelParty", "tailscode.modelParty.seedRetired"]
        private static let levels = ["low", "high", "max"]
        private static let kimi = ModelSelection(providerID: "opencode", modelID: "kimi-k3")
        private static let catalog = [
            ModelInfo(
                id: "kimi-k3", name: "Kimi K3", providerID: "opencode", variants: levels,
                agentName: "OpenCode"),
            ModelInfo(id: "claude-opus-5", name: "Claude Opus 5", providerID: "anthropic"),
        ]

        private func fresh(_ body: () throws -> Void) rethrows {
            let saved = Self.keys.map { UserDefaults.standard.object(forKey: $0) }
            Self.keys.forEach { UserDefaults.standard.removeObject(forKey: $0) }
            defer {
                for (key, value) in zip(Self.keys, saved) {
                    if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
                }
            }
            try body()
        }

        private func slot(_ level: String, named name: String? = nil) {
            ModelParty.place(ModelPreset(selection: Self.kimi, effort: .level(level)), name: name)
        }

        private func pill(at level: String?) -> ModelPillWord {
            ModelPill.named("Kimi K3", for: Self.kimi, effort: level)
        }

        @Test func anAgentsModelIsNamedByItselfUnlessTheAgentIsAskedFor() {
            #expect(ModelBadge.word(for: Self.kimi, in: Self.catalog, namingAgent: false) == "Kimi K3")
            #expect(
                ModelBadge.word(for: Self.kimi, in: Self.catalog, namingAgent: true)
                    == "OpenCode · Kimi K3")
            #expect(!ModelNaming.namesAgent)
        }

        @Test func noPickIsTheServerChoosing() {
            fresh {
                let word = ModelPill.word(for: nil, effort: nil, in: Self.catalog)
                #expect(word.shown == "Auto")
                #expect(word.said == "Auto")
            }
        }

        @Test func aModelNobodyNamedWearsItsOwnWord() {
            fresh {
                slot("high")
                #expect(pill(at: "high") == ModelPillWord(shown: "Kimi K3", said: "Kimi K3"))
                #expect(pill(at: "max").shown == "Kimi K3")
            }
        }

        @Test func aNamedSlotIsItsNameAndSaysTheModelBehindIt() {
            fresh {
                slot("high", named: "Daily")
                #expect(pill(at: "high") == ModelPillWord(shown: "Daily", said: "Daily · Kimi K3"))
            }
        }

        @Test func aModelNamedOnceKeepsItsNameAsTheLevelIsStepped() {
            fresh {
                slot("high", named: "Daily")
                #expect(pill(at: "max").shown == "Daily")
                #expect(pill(at: nil).shown == "Daily")
            }
        }

        @Test func namesThatTellLevelsApartStayWithTheirLevels() {
            fresh {
                slot("low", named: "Quick")
                slot("max", named: "Deep")
                #expect(pill(at: "low").shown == "Quick")
                #expect(pill(at: "max").shown == "Deep")
                #expect(pill(at: "high").shown == "Kimi K3")
            }
        }

        @Test func anUnnamedSlotOfTheSameModelKeepsTheNameToItsOwnLevel() {
            fresh {
                slot("max", named: "Deep")
                slot("high")
                #expect(pill(at: "max").shown == "Deep")
                #expect(pill(at: "high").shown == "Kimi K3")
                #expect(pill(at: "low").shown == "Kimi K3")
            }
        }

        @Test func aNameThatIsTheModelsOwnWordIsSaidOnce() {
            fresh {
                slot("high", named: "kimi k3")
                #expect(pill(at: "high") == ModelPillWord(shown: "Kimi K3", said: "Kimi K3"))
            }
        }

        @Test func anotherModelsNameIsNeverBorrowed() {
            fresh {
                slot("high", named: "Daily")
                let opus = ModelSelection(providerID: "anthropic", modelID: "claude-opus-5")
                #expect(ModelPill.word(for: opus, effort: "high", in: Self.catalog).shown == "Opus")
            }
        }

        @Test func thePillSaysTheModelBehindAGivenNameAndItsDoor() {
            let face = ModelDial.face(
                ModelPillWord(shown: "Daily", said: "Daily · Kimi K3"), effort: "high",
                options: Self.levels, door: "OpenCode")
            #expect(face.modelWord == "Daily")
            #expect(face.spoken.contains("Daily · Kimi K3"))
            #expect(face.spoken.contains("OpenCode"))
            let plain = ModelDial.face(
                ModelPillWord(shown: "Kimi K3", said: "Kimi K3"), effort: "high",
                options: Self.levels)
            #expect(plain == ModelDial.face(modelWord: "Kimi K3", effort: "high", options: Self.levels))
        }
    }
}
