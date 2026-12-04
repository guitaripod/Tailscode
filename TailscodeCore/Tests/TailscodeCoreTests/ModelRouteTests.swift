import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// One model, many routes: which server a slot, a recent and a search row run on when several
/// servers offer the same model through the same door. Nested under `DeviceStores` because the
/// ledger, the party and the recents live in the one shared `UserDefaults`.
extension DeviceStores {
    @Suite struct ModelRouteTests {
        private static let keys = [
            "tailscode.modelParty", "tailscode.modelParty.seedRetired", "tailscode.modelPresets",
            "tailscode.favoriteModels", "tailscode.recentModels", "tailscode.recentModels.homes",
            ModelRouteLedger.storageKey, ModelRouteLedger.seededKey,
        ]

        private func fresh(_ body: () throws -> Void) rethrows {
            let defaults = UserDefaults.standard
            let picks = defaults.dictionaryRepresentation().keys.filter {
                $0.hasPrefix(ModelRouteLedger.pickPrefix)
            }
            let all = Self.keys + picks
            let saved = all.map { defaults.object(forKey: $0) }
            all.forEach { defaults.removeObject(forKey: $0) }
            ModelRouteLedger.forget()
            defer {
                let made = defaults.dictionaryRepresentation().keys.filter {
                    $0.hasPrefix(ModelRouteLedger.pickPrefix)
                }
                made.forEach { defaults.removeObject(forKey: $0) }
                for (key, value) in zip(all, saved) {
                    if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
                }
                ModelRouteLedger.forget()
            }
            try body()
        }

        private let flash = ModelSelection(providerID: "opencode-go", modelID: "deepseek-v4.1-flash")

        private func catalog(_ extra: [ModelInfo] = []) -> [ModelInfo] {
            [
                ModelInfo(
                    id: "deepseek-v4.1-flash", name: "DeepSeek V4.1 Flash 1017", providerID: "opencode-go",
                    variants: ["low", "medium", "high"], contextWindow: 256_000),
                ModelInfo(id: "grok-4.7", name: "Grok 4.7", providerID: "xai"),
            ] + extra
        }

        private func source(
            _ id: String, _ name: String, _ backend: AgentType, current: Bool = false,
            models: [ModelInfo]? = nil
        ) -> ModelSource {
            ModelSource(
                profileID: id, name: name, backend: backend, models: models ?? catalog(),
                isCurrent: current, allowsServerDefault: true,
                acceptsAnyModelID: backend == .claudeCode, isReachable: true)
        }

        /// The fleet the bug was reported on: a chat on the desk's Oh My Pi, with the same door on
        /// the desk's opencode and the laptop's, and a Claude Code server that has none of it.
        private func fleet(current: String = "desk-omp") -> [ModelSource] {
            let all = [
                source(
                    "laptop-cc", "laptop", .claudeCode,
                    models: [ModelInfo(id: "opus", name: "Opus", providerID: "anthropic", variants: ["low", "high"])]),
                source("desk-omp", "desk", .omp, models: catalog([ModelInfo(id: "pennyroyal", name: "Pennyroyal", providerID: "llama-swap")])),
                source("desk-oc", "desk", .openCode),
                source("laptop-oc", "laptop", .openCode),
            ]
            return all.map { one in
                ModelSource(
                    profileID: one.profileID, name: one.name, backend: one.backend, models: one.models,
                    isCurrent: one.profileID == current, allowsServerDefault: true,
                    acceptsAnyModelID: one.acceptsAnyModelID, isReachable: true)
            }.sorted { lhs, _ in lhs.isCurrent }
        }

        private let used: [String: ModelRouteUse] = [
            "desk-oc": ModelRouteUse(chats: 241, last: 30),
            "laptop-oc": ModelRouteUse(chats: 34, last: 20),
        ]

        private func cards(
            _ slot: PartySlot, current: String = "desk-omp", uses: [String: ModelRouteUse]? = nil
        ) -> [PartyCard] {
            let uses = uses ?? used
            return PartyReading.cards(
                slots: [slot, nil, nil, nil, nil, nil], sources: fleet(current: current), model: nil,
                effort: nil, agentOptions: [], uses: { _ in uses })
        }

        @Test func aSlotRunsWhereThePersonUsesItNotOnTheFirstServerThatOffersIt() {
            let slot = PartySlot(preset: ModelPreset(selection: flash, effort: .level("high")))
            let card = cards(slot)[0]
            #expect(card.profileID == "desk-oc")
            #expect(card.server == "desk · opencode" && card.machine == "desk · opencode")
            #expect(card.place == "desk\u{00A0}· opencode\u{00A0}· OpenCode\u{00A0}Go")
            #expect(card.title == "DeepSeek V4.1 Flash 1017" && card.level == "high")
            #expect(card.routes.map(\.profileID) == ["desk-omp", "desk-oc", "laptop-oc"])
            #expect(card.routes.map(\.use.chats) == [0, 241, 34] && card.hasRoutes)
        }

        @Test func aTakeStaysInTheChatOnlyOnTheSameAgentWithTheSameDoor() {
            let slot = PartySlot(preset: ModelPreset(selection: flash, effort: .level("high")))
            let onLaptop = cards(slot, current: "laptop-oc")[0]
            #expect(onLaptop.profileID == "laptop-oc" && onLaptop.isHere && onLaptop.machine == nil)
            let onClaude = cards(slot, current: "laptop-cc")[0]
            #expect(onClaude.profileID == "desk-oc" && !onClaude.isHere)
        }

        @Test func aSlotFiledOnAServerKeepsItWhateverTheLedgerSays() {
            let filed = PartySlot(
                preset: ModelPreset(selection: flash, effort: .level("high")), home: "desk-omp")
            let card = cards(filed)[0]
            #expect(card.profileID == "desk-omp" && card.isHere && card.home == "desk-omp")
            let gone = PartySlot(
                preset: ModelPreset(selection: flash, effort: .level("high")), home: "removed")
            #expect(cards(gone)[0].profileID == "desk-oc")
        }

        @Test func aModelNeverUsedAnywhereStaysInTheChatInHand() {
            let slot = PartySlot(preset: ModelPreset(selection: flash, effort: .keep))
            let card = cards(slot, uses: [:])[0]
            #expect(card.profileID == "desk-omp" && card.isHere)
            #expect(card.routes.first?.detail.hasSuffix("never used here") == true)
        }

        @Test func aNamedCardLeadsItsPlaceWithTheModelAndLevelsReadAsWords() {
            let named = PartySlot(
                preset: ModelPreset(selection: flash, effort: .server), name: "Cheap")
            let card = cards(named)[0]
            #expect(card.title == "Cheap" && card.level == "server decides")
            #expect(card.place.hasPrefix("DeepSeek\u{00A0}V4.1\u{00A0}Flash\u{00A0}1017\u{00A0}· desk"))
            let kept = cards(PartySlot(preset: ModelPreset(selection: flash, effort: .keep)))[0]
            #expect(kept.level == "your level" && kept.bars == 0)
        }

        @Test func theLedgerIsSeededFromThePicksEveryChatAlreadyHolds() {
            fresh {
                let defaults = UserDefaults.standard
                for chat in ["a", "b", "c"] {
                    defaults.set(flash.rawValue, forKey: ModelRouteLedger.pickPrefix + "desk-oc/\(chat)")
                }
                defaults.set(flash.rawValue, forKey: ModelRouteLedger.pickPrefix + "laptop-oc/z")
                defaults.set(flash.rawValue, forKey: ModelRouteLedger.pickPrefix + "desk-omp")
                ModelRouteLedger.forget()
                let uses = ModelRouteLedger.uses(of: flash)
                #expect(uses["desk-oc"]?.chats == 3 && uses["laptop-oc"]?.chats == 1)
                #expect(uses["desk-omp"] == nil, "a server's last pick is no chat")
                #expect(ModelRouteLedger.chats(of: flash) == 4)
                ModelRouteLedger.forget()
                UserDefaults.standard.set(true, forKey: ModelRouteLedger.seededKey)
                #expect(ModelRouteLedger.uses(of: flash).isEmpty, "seeding happens once")
            }
        }

        @Test func aPickCountsAChatOnceAndRemembersWhereTheRecentCameFrom() {
            fresh {
                ModelPreferenceStore.recordPick(flash, sessionKey: "desk-oc/one", contextID: "desk-oc")
                ModelPreferenceStore.recordPick(flash, sessionKey: "desk-oc/one", contextID: "desk-oc")
                ModelPreferenceStore.recordPick(flash, sessionKey: "desk-oc/two", contextID: "desk-oc")
                #expect(ModelRouteLedger.use(of: flash, on: "desk-oc")?.chats == 2)
                #expect(RecentModelsStore.home(of: flash) == "desk-oc")
                ModelPreferenceStore.recordPick(flash, sessionKey: nil, contextID: "laptop-oc")
                #expect(ModelRouteLedger.use(of: flash, on: "laptop-oc")?.chats == 0)
                #expect(RecentModelsStore.home(of: flash) == "laptop-oc")
            }
        }

        @Test func aRecentRunsWhereItWasPickedAndSaysServerThenDoor() {
            let recents = PartyReading.recents(
                slots: [nil, nil, nil, nil, nil, nil], sources: fleet(), recent: [flash],
                effort: "high", homes: { _ in "laptop-oc" }, uses: { _ in self.used })
            #expect(recents.first?.profileID == "laptop-oc")
            #expect(recents.first?.place == "laptop\u{00A0}· opencode\u{00A0}· OpenCode\u{00A0}Go")
            #expect(recents.first?.title == "DeepSeek V4.1 Flash 1017" && recents.first?.level == "high")
            let unfiled = PartyReading.recents(
                slots: [nil, nil, nil, nil, nil, nil], sources: fleet(), recent: [flash],
                homes: { _ in nil }, uses: { _ in self.used })
            #expect(unfiled.first?.profileID == "desk-oc")
            let running = PartyReading.recents(
                slots: [nil, nil, nil, nil, nil, nil], sources: fleet(current: "desk-oc"),
                recent: [flash], running: flash, homes: { _ in nil }, uses: { _ in self.used })
            #expect(running.isEmpty, "what the chat runs is said by the bar above, not again here")
        }

        @Test func aSlotKeepsItsHomeAcrossAWriteAndAnOldPartyReadsWithoutOne() {
            fresh {
                let pair = ModelPreset(selection: flash, effort: .level("high"))
                #expect(ModelParty.place(pair, home: "desk-oc") == .placed(0))
                #expect(ModelParty.slots()[0]?.home == "desk-oc")
                #expect(ModelParty.place(pair, home: "desk-oc") == .placed(0))
                #expect(ModelParty.place(pair, home: "laptop-oc") == .placed(1))
                ModelParty.setHome(slot: 0, nil)
                #expect(ModelParty.slots()[0]?.home == nil)
                ModelParty.setHome(slot: 0, "desk-omp")
                ModelParty.move(1, to: 0)
                #expect(ModelParty.slots()[0]?.home == "laptop-oc")
                #expect(ModelParty.slots()[1]?.home == "desk-omp")
            }
        }

        private func switcher(
            _ purpose: PartySwitcher.Purpose = .take, slots: [PartySlot?] = [], carries: Bool = true
        ) -> PartySwitcher {
            PartySwitcher(
                sources: fleet(), running: nil, effort: "high", agentOptions: [], purpose: purpose,
                slots: slots, recents: [], uses: [flash.rawValue: used], carriesChat: carries)
        }

        @Test func searchListsAModelOnceWithEveryRouteAndTakesTheUsedOne() {
            var found = switcher()
            found.search("deep")
            #expect(found.rows.count == 1)
            let row = found.rows[0]
            #expect(row.routes.count == 3 && row.others == "3 routes")
            #expect(row.route.profileID == "desk-oc" && !row.stays)
            #expect(row.pick.profileID == "desk-oc" && row.pick.selection == flash)
            #expect(row.level == "high" && row.preset.effort == .level("high"))
            #expect(found.consequence?.hasPrefix("Continues on desk · opencode") == true)
            var turned = found.turn()
            #expect(turned && found.rows[0].route.profileID == "laptop-oc")
            turned = found.turn()
            #expect(turned && found.rows[0].route.profileID == "desk-omp")
            #expect(found.rows[0].stays && found.consequence == "Switches this chat")
            turned = found.turn()
            #expect(turned && found.rows[0].route.profileID == "desk-oc")
        }

        @Test func searchPutsThePartyFirstAndOpensOnWhatIsUsedMost() {
            let held = PartySlot(preset: ModelPreset(selection: flash, effort: .level("low")))
            var found = switcher(slots: [nil, held, nil, nil, nil, nil])
            #expect(found.sections.map(\.id) == ["party", "more"] && found.rows.first?.slot == 1)
            #expect(found.rows.first?.level == "low", "a slot runs at its own level")
            #expect(
                Set(found.rows.map(\.title)).count == found.rows.count,
                "the list an empty field opens on names a model once, in the party or under it")
            found.search("gr")
            #expect(found.rows.map(\.title) == ["Grok 4.7"])
            #expect(found.rows[0].stays, "a model never used stays in the chat in hand")
            found.search("zzzz")
            #expect(found.rows.isEmpty && found.emptyLine?.contains("zzzz") == true)
            let fill = switcher(.fill(4), slots: [nil, held, nil, nil, nil, nil])
            #expect(fill.sections.map(\.id) == ["models", "more"])
            #expect(
                fill.rows.first?.slot == 1 && fill.sections[0].rows.count == 1,
                "filling a slot, the model used most leads whether or not another slot holds it")
            #expect(fill.consequence == "Files it in slot 5, on desk · opencode")
            var asking = switcher(carries: false)
            asking.search("deep")
            #expect(asking.consequence == "Asks desk · opencode")
        }

        @Test func theInspectorListsEveryRouteAndARouteRevealsItsRow() {
            var chooser = ModelChooser(
                sources: fleet(), selected: nil, recents: [], favorites: [], pins: [])
            chooser.search("deep")
            guard let reading = chooser.inspector(
                effort: "high", slots: [nil, nil, nil, nil, nil, nil],
                uses: [flash.rawValue: used], speed: { _ in nil })
            else {
                Issue.record("a catalog row has an inspector")
                return
            }
            #expect(reading.title == "DeepSeek V4.1 Flash 1017" && reading.id == flash.rawValue)
            #expect(reading.routes.map(\.profileID) == ["desk-omp", "desk-oc", "laptop-oc"])
            #expect(reading.route == "desk-omp·" + flash.rawValue)
            #expect(reading.rungs.map(\.id) == ["low", "medium", "high", "·server"] && reading.rung == "high")
            #expect(reading.facts.contains { $0.label == "your chats" && $0.value == "275" })
            #expect(reading.consequence == "Switches this chat")
            let revealed = chooser.reveal(reading.routes[1])
            #expect(revealed && chooser.machine == "desk-oc" && chooser.focused?.selection == flash)
            #expect(chooser.inspector(uses: [:], speed: { _ in nil })?.consequence.hasPrefix("Continues on") == true)
        }

        @Test func theBarSaysWhatRunsAndAMeterWalksItsLevels() {
            let now = PartyReading.now(
                sources: fleet(current: "desk-oc"), model: flash, effort: "medium", agentOptions: [],
                slots: [PartySlot(preset: ModelPreset(selection: flash, effort: .level("medium")))])
            #expect(now?.title == "DeepSeek V4.1 Flash 1017")
            #expect(now?.place == "desk\u{00A0}· opencode\u{00A0}· OpenCode\u{00A0}Go")
            #expect(now?.rungs.map(\.id) == ["low", "medium", "high", "·server"])
            #expect(now?.rung == "medium" && now?.slot == 0)
            let options = ["low", "medium", "high"]
            #expect(PartyReading.nextLevel(after: .level("low"), options: options) == .level("medium"))
            #expect(PartyReading.nextLevel(after: .level("high"), options: options) == .server)
            #expect(PartyReading.nextLevel(after: .server, options: options) == .level("low"))
            #expect(PartyReading.nextLevel(after: .keep, options: options) == .level("low"))
            #expect(PartyReading.nextLevel(after: .keep, options: []) == nil)
        }
    }
}
