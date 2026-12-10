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

        private let flash = ModelSelection(
            providerID: "opencode", modelID: "opencode-go/deepseek-v4.1-flash")
        private let opus = ModelSelection(providerID: "anthropic", modelID: "opus")

        /// What an agent a machine hosts offers, as its server lists it: the agent is the
        /// provider and its name rides on each model.
        private func hosted(_ agent: String, _ name: String) -> [ModelInfo] {
            [
                ModelInfo(
                    id: "opencode-go/deepseek-v4.1-flash", name: "DeepSeek V4.1 Flash 1017",
                    providerID: agent, variants: ["low", "medium", "high"], contextWindow: 256_000,
                    agentName: name),
                ModelInfo(id: "xai/grok-4.7", name: "Grok 4.7", providerID: agent, agentName: name),
            ]
        }

        private let claude = [
            ModelInfo(id: "opus", name: "Opus", providerID: "anthropic", variants: ["low", "high"])
        ]

        /// Three machines with one server each: the desk runs Claude Code, opencode and Oh My Pi,
        /// the laptop Claude Code and opencode, the studio Claude Code alone. The chat in hand is
        /// on one of them, with one agent.
        private func fleet(
            current: String = "desk", with engine: ChatEngine = .agent("omp")
        ) -> [ModelSource] {
            let machines: [(String, [ModelInfo])] = [
                ("studio", claude),
                ("desk", claude + hosted("opencode", "opencode") + hosted("omp", "Oh My Pi")),
                ("laptop", claude + hosted("opencode", "opencode")),
            ]
            return machines.map { id, models in
                ModelSource(
                    profileID: id, name: id, backend: .claudeCode, models: models,
                    isCurrent: id == current, allowsServerDefault: true, acceptsAnyModelID: true,
                    isReachable: true, engine: id == current ? engine : .open)
            }.sorted { lhs, _ in lhs.isCurrent }
        }

        private let used: [String: ModelRouteUse] = [
            "desk": ModelRouteUse(chats: 241, last: 30),
            "laptop": ModelRouteUse(chats: 34, last: 20),
        ]

        private func cards(
            _ slot: PartySlot, current: String = "desk", with engine: ChatEngine = .agent("omp"),
            uses: [String: ModelRouteUse]? = nil
        ) -> [PartyCard] {
            let uses = uses ?? used
            return PartyReading.cards(
                slots: [slot, nil, nil, nil, nil, nil], sources: fleet(current: current, with: engine),
                model: nil, effort: nil, agentOptions: [], uses: { _ in uses })
        }

        @Test func aSlotRunsWhereThePersonUsesItNotOnTheFirstMachineThatOffersIt() {
            let slot = PartySlot(preset: ModelPreset(selection: flash, effort: .level("high")))
            let card = cards(slot, current: "studio", with: .own)[0]
            #expect(card.profileID == "desk" && !card.isHere)
            #expect(card.server == "desk" && card.machine == "desk")
            #expect(card.place == "desk\u{00A0}· opencode")
            #expect(card.title == "opencode · deepseek-v4.1-flash" && card.level == "high")
            #expect(card.routes.first?.detail == "opencode · OpenCode Go · Subscription · 241 of your chats")
            #expect(card.routes.map(\.profileID) == ["desk", "laptop"])
            #expect(card.routes.map(\.use.chats) == [241, 34] && card.hasRoutes)
        }

        @Test func aTakeStaysInTheChatOnlyWithTheAgentThatRunsTheModel() {
            let slot = PartySlot(preset: ModelPreset(selection: flash, effort: .level("high")))
            let withOpencode = cards(slot, current: "laptop", with: .agent("opencode"))[0]
            #expect(withOpencode.profileID == "laptop" && withOpencode.isHere && withOpencode.machine == nil)
            let unsaid = cards(slot, current: "laptop", with: .open)[0]
            #expect(unsaid.profileID == "laptop" && unsaid.isHere, "a chat that has said nothing takes any agent")
            let withClaude = cards(slot, current: "laptop", with: .own)[0]
            #expect(withClaude.profileID == "desk" && !withClaude.isHere && withClaude.machine == "desk")
            let withPi = cards(slot)[0]
            #expect(withPi.profileID == "desk" && !withPi.isHere && !withPi.isInUse)
            #expect(
                withPi.machine == "desk with opencode",
                "the chat's own machine, with the agent that runs the model: a take is a new chat there")
            #expect(withPi.spoken.contains("on desk with opencode") && !withPi.spoken.contains("where you are"))
        }

        @Test func claudesOwnModelSwitchesAClaudeChatOnAnyMachineInPlace() {
            let slot = PartySlot(preset: ModelPreset(selection: opus, effort: .level("high")))
            let onStudio = cards(slot, current: "studio", with: .own)[0]
            #expect(onStudio.profileID == "studio" && onStudio.isHere)
            let withOpencode = cards(slot, current: "laptop", with: .agent("opencode"))[0]
            #expect(withOpencode.profileID == "desk" && withOpencode.machine == "desk")
            let onlyHere = cards(slot, current: "laptop", with: .agent("opencode"), uses: [:])[0]
            #expect(onlyHere.profileID == "laptop" && onlyHere.machine == "laptop with Claude Code")
        }

        @Test func anAgentAServerHostsRunsOnlyWhatItsCatalogLists() {
            let sources = fleet(current: "laptop", with: .agent("opencode"))
            let laptop = sources.first { $0.profileID == "laptop" }!
            let studio = sources.first { $0.profileID == "studio" }!
            let unlisted = ModelPreset(
                selection: ModelSelection(providerID: "opencode", modelID: "opencode-go/kimi-k3"),
                effort: .keep)
            #expect(!ModelPresetCycle.holdsDoor(unlisted, on: laptop))
            #expect(ModelPresetCycle.resolve(unlisted, on: laptop) == nil)
            #expect(ModelRoutes.of(unlisted, among: sources, uses: [:]).isEmpty)
            let alias = ModelPreset(
                selection: ModelSelection(providerID: "anthropic", modelID: "fable"), effort: .keep)
            #expect(ModelPresetCycle.holdsDoor(alias, on: studio), "Claude Code reads its own names unlisted")
            let agentsOnly = ModelSource(
                profileID: "pi", name: "pi", backend: .claudeCode, models: hosted("omp", "Oh My Pi"),
                isCurrent: false, allowsServerDefault: true, acceptsAnyModelID: true)
            #expect(!ModelPresetCycle.holdsDoor(alias, on: agentsOnly), "a machine without Claude Code runs none of it")
        }

        @Test func aModelAnAgentRunsGoesThroughTheDoorItsNameSays() {
            let desk = fleet().first { $0.profileID == "desk" }!
            #expect(ModelDoorKind.of(flash, in: desk.models) == .subscription)
            #expect(ModelDoorKind.of(opus, in: desk.models) == .key)
            let bare = ModelInfo(id: "default", name: "Hermes", providerID: "hermes", agentName: "Hermes")
            #expect(ModelDoorKind.of(bare.selection, in: [bare]) == .agent)
            let chooser = ModelChooser(sources: [desk], selected: nil, recents: [], favorites: [], pins: [])
            let doors = Dictionary(uniqueKeysWithValues: chooser.doors.map { ($0.providerID, $0.kind) })
            #expect(doors["opencode"] == .agent && doors["omp"] == .agent && doors["anthropic"] == .key)
        }

        @Test func aSlotFiledOnAServerKeepsItWhateverTheLedgerSays() {
            let filed = PartySlot(
                preset: ModelPreset(selection: flash, effort: .level("high")), home: "laptop")
            let card = cards(filed, current: "studio", with: .own)[0]
            #expect(card.profileID == "laptop" && card.home == "laptop")
            let gone = PartySlot(
                preset: ModelPreset(selection: flash, effort: .level("high")), home: "removed")
            #expect(cards(gone, current: "studio", with: .own)[0].profileID == "desk")
        }

        @Test func aFiledSlotIsNamedOnItsServerAndSaysWhereATakeRunsNow() {
            let filed = PartySlot(
                preset: ModelPreset(selection: opus, effort: .level("high")), home: "studio")
            let kept = cards(filed, current: "desk", with: .own)[0]
            #expect(
                kept.server == "studio" && kept.profileID == "desk" && !kept.isHere,
                "the card names the server it is filed on; the take stays in the chat in hand")
            #expect(kept.machine == nil && kept.resolved?.selection == opus)
            #expect(kept.routes.filter(kept.isFiled).map(\.profileID) == ["studio"])
            #expect(kept.routes.filter(kept.runsNow).map(\.profileID) == ["desk"])
            let moved = cards(filed, current: "desk", with: .agent("opencode"))[0]
            #expect(moved.server == "studio" && moved.profileID == "studio" && moved.machine == "studio")
            #expect(moved.routes.filter(moved.isFiled).map(\.profileID) == ["studio"])
            #expect(moved.routes.filter(moved.runsNow).isEmpty, "filed and taken there: one tick, no second mark")
            let following = cards(
                PartySlot(preset: ModelPreset(selection: opus, effort: .level("high"))),
                current: "desk", with: .agent("opencode"))[0]
            #expect(following.routes.filter(following.isFiled).isEmpty)
            #expect(following.routes.filter(following.runsNow).map(\.profileID) == [following.profileID])
        }

        @Test func filingASlotOnAnotherServerChangesTheNameOnTheCard() {
            fresh {
                let pair = ModelPreset(selection: flash, effort: .level("high"))
                #expect(ModelParty.place(pair, home: "desk") == .placed(0))
                let before = cards(ModelParty.slots()[0]!, current: "desk", with: .agent("opencode"))
                #expect(before[0].server == "desk" && before[0].machine == nil)
                ModelParty.setHome(slot: 0, "laptop")
                let after = cards(ModelParty.slots()[0]!, current: "desk", with: .agent("opencode"))[0]
                #expect(
                    after.server == "laptop" && after.profileID == "desk",
                    "the card names the server it was filed on, while the take runs in the chat")
                #expect(after.place == "laptop\u{00A0}· opencode")
                #expect(
                    after.machine == nil,
                    "a take stays in the chat in hand on the same agent and door")
                #expect(after.routes.filter(after.isFiled).map(\.profileID) == ["laptop"])
                #expect(after.routes.filter(after.runsNow).map(\.profileID) == ["desk"])
                let sources = fleet(current: "desk", with: .agent("opencode"))
                let peek = PartyReading.peek(
                    after, sources: sources, selected: nil, effort: nil, agentOptions: [],
                    contextTokens: nil)
                #expect(
                    peek?.detail.hasPrefix("laptop") == true,
                    "the hold reads the server the card names, not the one the take runs on")
                ModelParty.setHome(slot: 0, nil)
                let following = cards(ModelParty.slots()[0]!, current: "desk", with: .agent("opencode"))[0]
                #expect(following.server == "desk" && following.machine == nil, "on none it follows the chat")
            }
        }

        @Test func aRecentNamesTheServerItWasPickedOnWhileTheTakeStaysInHand() {
            let recents = PartyReading.recents(
                slots: [nil, nil, nil, nil, nil, nil],
                sources: fleet(current: "desk", with: .agent("opencode")), recent: [flash],
                homes: { _ in "laptop" }, uses: { _ in self.used })
            #expect(recents.first?.server == "laptop" && recents.first?.profileID == "laptop")
            #expect(recents.first?.machine == nil && recents.first?.place == "laptop\u{00A0}· opencode")
        }

        @Test func aModelNeverUsedAnywhereStaysInTheChatInHand() {
            let slot = PartySlot(preset: ModelPreset(selection: flash, effort: .keep))
            let card = cards(slot, current: "laptop", with: .agent("opencode"), uses: [:])[0]
            #expect(card.profileID == "laptop" && card.isHere)
            #expect(card.routes.last?.detail.hasSuffix("never used here") == true)
        }

        @Test func aNamedCardLeadsItsPlaceWithTheModelAndLevelsReadAsWords() {
            let named = PartySlot(
                preset: ModelPreset(selection: flash, effort: .server), name: "Cheap")
            let card = cards(named)[0]
            #expect(card.title == "Cheap" && card.level == "server decides")
            #expect(card.place.contains("deepseek-v4.1-flash") && card.place.hasSuffix("· desk\u{00A0}· opencode"))
            let kept = cards(PartySlot(preset: ModelPreset(selection: flash, effort: .keep)))[0]
            #expect(kept.level == "your level" && kept.bars == 0)
        }

        @Test func theLedgerIsSeededFromThePicksEveryChatAlreadyHolds() {
            fresh {
                let defaults = UserDefaults.standard
                for chat in ["a", "b", "c"] {
                    defaults.set(flash.rawValue, forKey: ModelRouteLedger.pickPrefix + "desk/\(chat)")
                }
                defaults.set(flash.rawValue, forKey: ModelRouteLedger.pickPrefix + "laptop/z")
                defaults.set(flash.rawValue, forKey: ModelRouteLedger.pickPrefix + "studio")
                ModelRouteLedger.forget()
                let uses = ModelRouteLedger.uses(of: flash)
                #expect(uses["desk"]?.chats == 3 && uses["laptop"]?.chats == 1)
                #expect(uses["studio"] == nil, "a server's last pick is no chat")
                #expect(ModelRouteLedger.chats(of: flash) == 4)
                ModelRouteLedger.forget()
                UserDefaults.standard.set(true, forKey: ModelRouteLedger.seededKey)
                #expect(ModelRouteLedger.uses(of: flash).isEmpty, "seeding happens once")
            }
        }

        @Test func aPickCountsAChatOnceAndRemembersWhereTheRecentCameFrom() {
            fresh {
                ModelPreferenceStore.recordPick(flash, sessionKey: "desk/one", contextID: "desk")
                ModelPreferenceStore.recordPick(flash, sessionKey: "desk/one", contextID: "desk")
                ModelPreferenceStore.recordPick(flash, sessionKey: "desk/two", contextID: "desk")
                #expect(ModelRouteLedger.use(of: flash, on: "desk")?.chats == 2)
                #expect(RecentModelsStore.home(of: flash) == "desk")
                ModelPreferenceStore.recordPick(flash, sessionKey: nil, contextID: "laptop")
                #expect(ModelRouteLedger.use(of: flash, on: "laptop")?.chats == 0)
                #expect(RecentModelsStore.home(of: flash) == "laptop")
            }
        }

        @Test func aRecentRunsWhereItWasPickedAndSaysServerThenDoor() {
            let recents = PartyReading.recents(
                slots: [nil, nil, nil, nil, nil, nil], sources: fleet(), recent: [flash],
                effort: "high", homes: { _ in "laptop" }, uses: { _ in self.used })
            #expect(recents.first?.profileID == "laptop" && recents.first?.machine == "laptop")
            #expect(recents.first?.place == "laptop\u{00A0}· opencode")
            #expect(recents.first?.title == "opencode · deepseek-v4.1-flash" && recents.first?.level == "high")
            let unfiled = PartyReading.recents(
                slots: [nil, nil, nil, nil, nil, nil], sources: fleet(), recent: [flash],
                homes: { _ in nil }, uses: { _ in self.used })
            #expect(unfiled.first?.profileID == "desk")
            #expect(
                unfiled.first?.machine == "desk with opencode",
                "a recent another agent on the chat's own machine runs is a new chat with that agent")
            let running = PartyReading.recents(
                slots: [nil, nil, nil, nil, nil, nil],
                sources: fleet(current: "desk", with: .agent("opencode")),
                recent: [flash], running: flash, homes: { _ in nil }, uses: { _ in self.used })
            #expect(running.isEmpty, "what the chat runs is said by the bar above, not again here")
        }

        @Test func aSlotKeepsItsHomeAcrossAWriteAndAnOldPartyReadsWithoutOne() {
            fresh {
                let pair = ModelPreset(selection: flash, effort: .level("high"))
                #expect(ModelParty.place(pair, home: "desk") == .placed(0))
                #expect(ModelParty.slots()[0]?.home == "desk")
                #expect(ModelParty.place(pair, home: "desk") == .placed(0))
                #expect(ModelParty.place(pair, home: "laptop") == .placed(1))
                ModelParty.setHome(slot: 0, nil)
                #expect(ModelParty.slots()[0]?.home == nil)
                ModelParty.setHome(slot: 0, "studio")
                ModelParty.move(1, to: 0)
                #expect(ModelParty.slots()[0]?.home == "laptop")
                #expect(ModelParty.slots()[1]?.home == "studio")
            }
        }

        private func switcher(
            _ purpose: PartySwitcher.Purpose = .take, slots: [PartySlot?] = [], carries: Bool = true,
            with engine: ChatEngine = .agent("omp")
        ) -> PartySwitcher {
            PartySwitcher(
                sources: fleet(with: engine), running: nil, effort: "high", agentOptions: [],
                purpose: purpose, slots: slots, recents: [], uses: [flash.rawValue: used],
                carriesChat: carries)
        }

        @Test func searchListsAModelOnceForEachAgentWithEveryRouteAndTakesTheUsedOne() {
            var found = switcher()
            found.search("deep")
            #expect(found.rows.map(\.title) == ["Oh My Pi · deepseek-v4.1-flash", "opencode · deepseek-v4.1-flash"])
            #expect(found.rows[0].stays && found.rows[0].others == nil)
            #expect(found.consequence == "Switches this chat")
            found.move(by: 1)
            let row = found.rows[1]
            #expect(row.routes.count == 2 && row.others == "2 routes")
            #expect(row.route.profileID == "desk" && !row.stays)
            #expect(row.pick.profileID == "desk" && row.pick.selection == flash)
            #expect(row.level == "high" && row.preset.effort == .level("high"))
            #expect(
                found.consequence == "Continues on desk with opencode, and your chat comes along as a brief")
            var turned = found.turn()
            #expect(turned && found.rows[1].route.profileID == "laptop")
            #expect(found.consequence == "Continues on laptop, and your chat comes along as a brief")
            turned = found.turn()
            #expect(turned && found.rows[1].route.profileID == "desk")
            var mine = switcher(with: .agent("opencode"))
            mine.search("deep")
            let own = mine.rows.first { $0.pick.selection == flash }
            #expect(own?.stays == true && own?.route.profileID == "desk", "the chat's own agent switches in place")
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
            #expect(found.rows.map(\.title) == ["Oh My Pi · Grok 4.7", "opencode · Grok 4.7"])
            #expect(found.rows[0].stays, "the chat's own agent's model stays in the chat in hand")
            found.search("zzzz")
            #expect(found.rows.isEmpty && found.emptyLine?.contains("zzzz") == true)
            let fill = switcher(.fill(4), slots: [nil, held, nil, nil, nil, nil])
            #expect(fill.sections.map(\.id) == ["models", "more"])
            #expect(
                fill.rows.first?.slot == 1 && fill.sections[0].rows.count == 1,
                "filling a slot, the model used most leads whether or not another slot holds it")
            #expect(fill.consequence == "Files it in slot 5, on desk")
            var asking = switcher(carries: false)
            asking.search("deep")
            asking.move(by: 1)
            #expect(asking.consequence == "Asks desk with opencode")
        }

        @Test func theInspectorListsEveryRouteAndARouteRevealsItsRow() {
            var chooser = ModelChooser(
                sources: fleet(current: "studio", with: .own), selected: nil, recents: [],
                favorites: [], pins: [])
            chooser.search("deep")
            guard let reading = chooser.inspector(
                effort: "high", slots: [nil, nil, nil, nil, nil, nil],
                uses: [flash.rawValue: used], speed: { _ in nil })
            else {
                Issue.record("a catalog row has an inspector")
                return
            }
            #expect(reading.title == "opencode · deepseek-v4.1-flash" && reading.id == flash.rawValue)
            #expect(reading.routes.map(\.profileID) == ["desk", "laptop"])
            #expect(reading.route == "desk·" + flash.rawValue)
            #expect(reading.rungs.map(\.id) == ["low", "medium", "high", "·server"] && reading.rung == "high")
            #expect(reading.facts.contains { $0.label == "your chats" && $0.value == "275" })
            #expect(reading.tags.first == "Subscription", "the plan the agent runs it on, not the agent")
            #expect(reading.consequence.hasPrefix("Continues on"))
            let revealed = chooser.reveal(reading.routes[1])
            #expect(revealed && chooser.machine == "laptop" && chooser.focused?.selection == flash)
        }

        @Test func theBarSaysWhatRunsAndAMeterWalksItsLevels() {
            let now = PartyReading.now(
                sources: fleet(current: "desk", with: .agent("opencode")), model: flash,
                effort: "medium", agentOptions: [],
                slots: [PartySlot(preset: ModelPreset(selection: flash, effort: .level("medium")))])
            #expect(now?.title == "opencode · deepseek-v4.1-flash")
            #expect(now?.place == "desk\u{00A0}· opencode")
            #expect(
                now?.rungs.map(\.id) == ["low", "medium", "high", "ultracode", "·server"],
                "the party's ladder carries the power where the model's agent answers it")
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
