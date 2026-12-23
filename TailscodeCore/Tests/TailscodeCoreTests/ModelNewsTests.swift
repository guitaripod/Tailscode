import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

@Suite struct ModelLineageTests {
    private func line(_ id: String) -> ModelLineage? { ModelLineage.of(id) }

    @Test func readsTheLineAndTheRelease() {
        #expect(line("glm-5.4") == ModelLineage(family: "glm", version: [5, 4]))
        #expect(line("zai/glm-5.3") == ModelLineage(family: "glm", version: [5, 3]))
        #expect(line("deepseek-v4-pro") == ModelLineage(family: "deepseek pro", version: [4]))
        #expect(line("deepseek-v4.1-pro") == ModelLineage(family: "deepseek pro", version: [4, 1]))
        #expect(line("claude-opus-5-5") == ModelLineage(family: "claude opus", version: [5, 5]))
        #expect(line("qwen3.5-coder-30b-a3b") == ModelLineage(family: "30b a3b coder qwen", version: [3, 5]))
        #expect(line("kimi-k2.5") == ModelLineage(family: "k kimi", version: [2, 5]))
    }

    @Test func wordOrderAndDatesAreNoPartOfIt() {
        #expect(line("claude-3-5-sonnet-20241022")?.family == line("claude-sonnet-4-5")?.family)
        #expect(line("claude-opus-4-5-20251101") == line("claude-opus-4-5"))
        #expect(line("gemini-3-pro-preview") == line("gemini-3-pro"))
    }

    @Test func aVariantIsItsOwnLine() {
        #expect(line("gpt-5.2-codex-mini")?.family != line("gpt-5.2-codex-max")?.family)
        #expect(line("qwen3-coder-30b-a3b")?.family != line("qwen3-coder-480b-a35b")?.family)
    }

    @Test func anIdWithoutAReleaseHasNoLine() {
        #expect(line("gpt-4o") == nil)
        #expect(line("auto") == nil)
        #expect(line("20250514") == nil)
    }

    @Test func comparesReleasesPlaceByPlace() throws {
        let opus55 = try #require(line("claude-opus-5-5"))
        let opus6 = try #require(line("claude-opus-6"))
        let glm53 = try #require(line("glm-5.3"))
        let glm54 = try #require(line("glm-5.4"))
        #expect(opus6.isNewer(than: opus55))
        #expect(!opus55.isNewer(than: opus6))
        #expect(glm54.isNewer(than: glm53))
        #expect(!glm53.isNewer(than: glm53))
        #expect(!ModelLineage(family: "x", version: [5, 5, 0]).isNewer(than: ModelLineage(family: "x", version: [5, 5])))
    }
}

@Suite struct ModelNewsHoldTests {
    private func line(
        primary: (String, ModelNewsLine.Action)? = ("Pick another", .refill(slot: 3)),
        secondary: (String, ModelNewsLine.Action)? = nil
    ) -> ModelNewsLine {
        ModelNewsLine(
            id: "gone·arch·xai/grok-4.7", kind: .gone, title: "xai/Grok 4.7",
            detail: "Gone from arch", chip: nil, profileID: "arch",
            primary: primary, secondary: secondary, spoken: "xai/Grok 4.7. Gone from arch")
    }

    @Test func aHoldOffersThePressesThenDismiss() {
        let one = line().hold(among: 1)
        #expect(one.map(\.title) == ["Pick another", Localized.text("Dismiss")])
        #expect(one.map(\.removes) == [false, true])
        #expect(one.map(\.section) == [0, 1])
        #expect(!one.contains { $0.verb == .dismissAll })
    }

    @Test func aStripOfSeveralOffersToClearAll() {
        let many = line(
            primary: ("Try it", .take(ModelPick(
                profileID: "arch", selection: ModelSelection(providerID: "xai", modelID: "grok-4.7"),
                isElsewhere: false, serverName: "arch", modelName: "Grok 4.7"))),
            secondary: ("Add to party", .place(
                ModelPreset(
                    selection: ModelSelection(providerID: "xai", modelID: "grok-4.7"), effort: .keep),
                home: "arch"))
        ).hold(among: 2)
        #expect(many.map(\.title) == ["Try it", "Add to party", Localized.text("Dismiss"), Localized.text("Dismiss all")])
        #expect(many.map(\.section) == [0, 0, 1, 1])
        #expect(many.dropFirst(2).map(\.removes) == [true, true])
    }

    @Test func aLineWithNoPressStillDismisses() {
        let only = line(primary: nil).hold(among: 1)
        #expect(only.map(\.verb) == [.dismiss])
        #expect(only.map(\.section) == [0])
    }
}

@Suite struct ModelCatalogFollowTests {
    @Test func aGoneLineNamesTheServerToAsk() {
        let saved = ModelNews.isMuted
        ModelNews.isMuted = false
        defer {
            ModelNews.isMuted = saved
            ModelNews.forget()
        }
        ModelNews.replaceAll([
            ModelNewsItem(
                kind: .gone, profileID: "arch",
                selection: ModelSelection(providerID: "opencode", modelID: "xai/grok-4.7"),
                name: "xai/Grok 4.7", at: Date().timeIntervalSince1970)
        ])
        #expect(ModelCatalogFollow.owed() == ["arch"])
    }
}

@Suite struct ModelNewsReadTests {
    private func model(_ id: String, _ provider: String = "zai", name: String? = nil) -> ModelInfo {
        ModelInfo(id: id, name: name ?? id.uppercased(), providerID: provider)
    }

    private func use(_ raws: [String], held: [String] = []) -> ModelNewsUse {
        ModelNewsUse(
            everywhere: raws.compactMap(ModelSelection.init(string:)),
            held: ["arch": Set(held)])
    }

    @Test func aNewerModelOnALineInUseIsNews() throws {
        let old = [model("glm-5.3", name: "GLM 5.3"), model("glm-4.6")]
        let new = old + [model("glm-5.4", name: "GLM 5.4")]
        let found = ModelNews.read(old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"]))
        let item = try #require(found.first)
        #expect(found.count == 1)
        #expect(item.kind == .arrived)
        #expect(item.selection.rawValue == "zai/glm-5.4")
        #expect(item.afterName == "GLM 5.3")
        #expect(!item.replaces)
    }

    @Test func aLineInUseAnywhereCounts() {
        let old = [model("glm-5.3", "openrouter")]
        let new = old + [model("glm-5.4", "openrouter")]
        let found = ModelNews.read(old: old, new: new, profileID: "studio", use: use(["zai/glm-5.3"]))
        #expect(found.map(\.selection.rawValue) == ["openrouter/glm-5.4"])
    }

    @Test func modelsOnLinesNobodyUsesAreNotNews() {
        let old = [model("glm-5.3")]
        let new = old + [model("mistral-large-3"), model("llama-4.1-scout"), model("gpt-4o")]
        #expect(ModelNews.read(old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"])).isEmpty)
    }

    @Test func anOlderOrLevelModelIsNotNews() {
        let old = [model("glm-5.3")]
        let new = old + [model("glm-5.2"), model("glm-5-3-20260101")]
        #expect(ModelNews.read(old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"])).isEmpty)
    }

    @Test func onlyTheNewestOfALineIsSaid() {
        let old = [model("glm-5.3")]
        let new = old + [model("glm-5.4"), model("glm-5.5")]
        let found = ModelNews.read(old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"]))
        #expect(found.map(\.selection.modelID) == ["glm-5.5"])
    }

    @Test func aNewerSiblingInUseElsewhereSilencesIt() {
        let old = [model("glm-5.3")]
        let new = old + [model("glm-5.4")]
        let found = ModelNews.read(
            old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3", "openrouter/glm-5.4"]))
        #expect(found.isEmpty)
    }

    @Test func aHeldModelLeavingIsNews() throws {
        let old = [model("glm-5.3", name: "GLM 5.3"), model("kimi-k2")]
        let new = [model("kimi-k2")]
        let found = ModelNews.read(
            old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"], held: ["zai/glm-5.3"]))
        let item = try #require(found.first)
        #expect(found.count == 1)
        #expect(item.kind == .gone)
        #expect(item.name == "GLM 5.3")
    }

    @Test func aModelNobodyHeldLeavingIsNotNews() {
        let old = [model("glm-5.3"), model("kimi-k2")]
        let new = [model("kimi-k2")]
        #expect(ModelNews.read(old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"])).isEmpty)
        #expect(
            ModelNews.read(
                old: old, new: new, profileID: "studio",
                use: use(["zai/glm-5.3"], held: ["zai/glm-5.3"])
            ).isEmpty)
    }

    @Test func aReplacementIsOneLine() throws {
        let old = [model("glm-5.3", name: "GLM 5.3")]
        let new = [model("glm-5.4", name: "GLM 5.4")]
        let found = ModelNews.read(
            old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"], held: ["zai/glm-5.3"]))
        let item = try #require(found.first)
        #expect(found.count == 1)
        #expect(item.kind == .arrived)
        #expect(item.replaces)
        #expect(item.after?.rawValue == "zai/glm-5.3")
    }

    @Test func whatWasToldIsNotSaidAgain() {
        let old = [model("glm-5.3")]
        let new = old + [model("glm-5.4")]
        let found = ModelNews.read(
            old: old, new: new, profileID: "arch", use: use(["zai/glm-5.3"]),
            told: ["arrived·arch·zai/glm-5.4"])
        #expect(found.isEmpty)
    }

    @Test func anAgentsModelIsNotNews() {
        let old = [model("glm-5.3")]
        var hosted = model("glm-5.4", "hermes")
        hosted.agentName = "Hermes"
        #expect(ModelNews.read(old: old, new: old + [hosted], profileID: "arch", use: use(["zai/glm-5.3"])).isEmpty)
    }
}

extension DeviceStores {
    @Suite struct ModelNewsStoreTests {
        private static let keys = [
            "tailscode.modelParty", "tailscode.modelParty.seedRetired", "tailscode.modelPresets",
            "tailscode.favoriteModels", "tailscode.recentModels", "tailscode.recentModels.homes",
            ModelRouteLedger.storageKey, ModelRouteLedger.seededKey, ModelNews.storageKey,
            ModelNews.toldKey, ModelNewsWatch.sweptKey, ModelCatalogStore.prefix + "news-arch",
        ]

        private func fresh(_ body: () throws -> Void) rethrows {
            let defaults = UserDefaults.standard
            let saved = Self.keys.map { defaults.object(forKey: $0) }
            let muted = ModelNews.isMuted
            ModelNews.isMuted = false
            Self.keys.forEach { defaults.removeObject(forKey: $0) }
            defaults.set(true, forKey: ModelRouteLedger.seededKey)
            ModelRouteLedger.forget()
            defaults.set(true, forKey: ModelRouteLedger.seededKey)
            ModelNews.forget()
            ModelCatalogStore.forget("news-arch")
            defer {
                for (key, value) in zip(Self.keys, saved) {
                    if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
                }
                ModelRouteLedger.forget()
                ModelNews.forget()
                ModelCatalogStore.forget("news-arch")
                ModelNews.isMuted = muted
            }
            try body()
        }

        private let glm53 = ModelSelection(providerID: "zai", modelID: "glm-5.3")
        private let glm54 = ModelSelection(providerID: "zai", modelID: "glm-5.4")
        private let arch = "news-arch"

        private var before: [ModelInfo] {
            [ModelInfo(id: "glm-5.3", name: "GLM 5.3", providerID: "zai"),
             ModelInfo(id: "kimi-k2", name: "Kimi K2", providerID: "zai")]
        }

        private var after: [ModelInfo] {
            before + [ModelInfo(id: "glm-5.4", name: "GLM 5.4", providerID: "zai")]
        }

        @Test func aServerInPlaceOfAFolderStartsOver() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelNews.expectFirstCatalog(of: arch)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items().isEmpty)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.arrivals(on: arch).map(\.selection) == [glm54])
            }
        }

        @Test func aFolderOfChatsHasNoNews() {
            fresh {
                let kept = LocalChatsStore.current
                defer { LocalChatsStore.keep(kept) }
                LocalChatsStore.keep(LocalChats(id: arch, path: "/chats"))
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items().isEmpty)
            }
        }

        @Test func theFirstCatalogIsTheBaseline() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items().isEmpty)
            }
        }

        @Test func aCatalogThatGainsANewerModelLeavesNews() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items().map(\.selection) == [glm54])
                #expect(ModelNews.hasUnseen())
                ModelNews.markSeen()
                #expect(!ModelNews.hasUnseen())
                #expect(ModelNews.items().count == 1)
            }
        }

        @Test func aMutedStoreKeepsNoNews() {
            fresh {
                ModelNews.isMuted = true
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items().isEmpty)
            }
        }

        @Test func aModelThatLeavesAndComesBackClearsItself() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(Array(before.dropFirst()), for: arch)
                #expect(ModelNews.items().map(\.kind) == [.gone])
                ModelCatalogStore.record(before, for: arch)
                #expect(ModelNews.items().isEmpty)
            }
        }

        @Test func usingTheNewModelRetiresTheNews() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true, at: Date(timeIntervalSinceNow: -60))
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items().count == 1)
                ModelRouteLedger.record(glm54, on: arch, countsChat: true, at: Date(timeIntervalSinceNow: 5))
                #expect(ModelNews.items().isEmpty)
            }
        }

        @Test func arrivalsLastAWeek() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items(now: Date(timeIntervalSinceNow: 6 * 86_400)).count == 1)
                #expect(ModelNews.items(now: Date(timeIntervalSinceNow: 8 * 86_400)).isEmpty)
            }
        }

        @Test func aDismissedLineIsNeverSaidAgain() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                let id = ModelNews.items()[0].id
                ModelNews.dismiss(id)
                #expect(ModelNews.items().isEmpty)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.items().isEmpty)
            }
        }

        @Test func aLineIsAnnouncedOnce() {
            fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                #expect(ModelNews.takeUnannounced().map(\.selection) == [glm54])
                #expect(ModelNews.takeUnannounced().isEmpty)
            }
        }

        private func inputs() -> PartyInputs {
            PartyInputs(
                sources: [
                    ModelSource(
                        profileID: arch, name: "arch", backend: .openCode, models: after,
                        isCurrent: true, allowsServerDefault: true, acceptsAnyModelID: false,
                        isReachable: true)
                ], model: glm53, effort: "high", agentOptions: [])
        }

        @Test func theLineOffersTheSlotThatHoldsTheOlderModel() throws {
            try fresh {
                ModelParty.place(ModelPreset(selection: ModelSelection(providerID: "zai", modelID: "kimi-k2"), effort: .server))
                ModelParty.place(ModelPreset(selection: glm53, effort: .level("high")), name: "Daily", home: arch)
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                let line = try #require(inputs().news().first)
                #expect(line.title == "GLM 5.4")
                #expect(line.detail == "New on arch · newer than GLM 5.3")
                #expect(line.primary?.title == "Try it")
                #expect(line.secondary?.title == "Swap into slot 2")
                let action = try #require(line.secondary?.action)
                action.applyToParty()
                let slot = try #require(ModelParty.slot(1))
                #expect(slot.preset == ModelPreset(selection: glm54, effort: .level("high")))
                #expect(slot.name == "Daily")
                #expect(slot.home == arch)
            }
        }

        @Test func theLineOffersThePartyWhenNoSlotHoldsIt() throws {
            try fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                let line = try #require(inputs().news().first)
                #expect(line.secondary?.title == "Add to party")
            }
        }

        @Test func theChooserLeadsWithWhatIsNew() throws {
            try fresh {
                ModelRouteLedger.record(glm53, on: arch, countsChat: true)
                ModelCatalogStore.record(before, for: arch)
                ModelCatalogStore.record(after, for: arch)
                let chooser = ModelChooser(
                    sources: [
                        ModelSource(
                            profileID: arch, name: "arch", backend: .openCode, models: after,
                            isCurrent: true, allowsServerDefault: true, acceptsAnyModelID: false,
                            isReachable: true)
                    ], selected: glm53)
                let first = try #require(chooser.sections.first)
                #expect(first.id == "·new")
                #expect(first.rows.compactMap(\.selection) == [glm54])
                let marked = chooser.rows.filter(\.isNew).compactMap(\.selection)
                #expect(Set(marked) == [glm54])
                #expect(marked.count >= 2)
            }
        }

        @Test func aSweepIsOwedOncePerInterval() {
            fresh {
                #expect(ModelNewsWatch.due() == 0)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: ModelNewsWatch.sweptKey)
                #expect(ModelNewsWatch.due() > ModelNewsWatch.interval - 5)
                #expect(ModelNewsWatch.due(now: Date(timeIntervalSinceNow: ModelNewsWatch.interval + 1)) == 0)
            }
        }
    }
}
