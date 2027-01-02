import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

extension DeviceStores {
    @Suite("Your model setup")
    struct YourModelSetupTests {
        final class Seen: @unchecked Sendable {
            private let lock = NSLock()
            private var states: [YourModelSetup.State] = []
            func add(_ state: YourModelSetup.State) { lock.withLock { states.append(state) } }
            var last: YourModelSetup.State? { lock.withLock { states.last } }
        }

        private func fresh() {
            ImageGenStore.remember(helper: nil)
            NeuralGistInvite.reset()
            NeuralGistSetting.set(true)
            ShippedSetting.set(true)
            CleanSetting.update { $0.modelTidies = true }
        }

        private func candidate(
            _ model: String, size: Double?, running: Bool? = true, pinned: Bool = false,
            software: String = "Ollama", address: String = "http://127.0.0.1:11434"
        ) -> YourModelCandidate {
            YourModelCandidate(
                address: address, model: model, parameters: size, running: running, pinned: pinned,
                software: software, machine: "This device")
        }

        private func server(_ models: [YourModelCandidate], software: String = "Ollama") -> YourModelServer {
            YourModelServer(
                address: models.first?.address ?? "http://127.0.0.1:11434", software: software,
                machine: "This device", models: models)
        }

        private func waitFor(_ setup: YourModelSetup, _ done: (YourModelSetup.State) -> Bool) async {
            for _ in 0..<200 {
                if done(setup.state) { return }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
        }

        @Test func aFindLandsOnTheModelKeptWarm() {
            fresh()
            let setup = YourModelSetup()
            let warm = candidate("pennyroyal", size: 27, pinned: true, software: "llama-swap", address: "http://127.0.0.1:8081")
            let small = candidate("qwen3:1.7b", size: 1.7)
            setup.landed([server([small]), server([warm], software: "llama-swap")])
            let state = setup.state
            #expect(state.page == .pick)
            #expect(state.chosen == warm)
            #expect(state.tookDefault)
            #expect(state.fetchesInto == nil)
        }

        @Test func theModelThisDeviceSetUpIsNotOfferedAsAnotherWay() {
            fresh()
            let setup = YourModelSetup()
            let own = YourModelServer(
                address: OwnModel.address, software: "Tailscode", machine: "This device", models: [OwnModel.candidate()])
            setup.landed([own])
            #expect(setup.state.page == .getOne)
            setup.openManual()
            #expect(setup.state.address.isEmpty)
            let lent = YourModelServer(
                address: "http://arch:8465", software: "Tailscode", machine: "arch",
                models: [OwnModel.candidate(at: "http://arch:8465", on: "arch")])
            setup.landed([own, lent])
            #expect(setup.state.chosen?.address == "http://arch:8465")
            #expect(setup.state.ranked.count == 1)
        }

        @Test func aLookFilesOnlyWhatNobodyChoseAndKeepsWhatTheStudioMayDo() throws {
            fresh()
            defer { fresh() }
            let small = candidate("qwen3:4b", size: 4)
            let large = candidate("qwen3:32b", size: 32, address: "http://macbook:11434")
            #expect(YourModelStore.adopt([server([small])])?.model == "qwen3:4b")
            YourModelStore.setStudio(false)
            let both = [server([small]), server([large])]
            let filed = try #require(YourModelStore.adopt(both))
            #expect(filed.model == "qwen3:32b" && !filed.enabled && !filed.isChosenByHand)
            #expect(YourModelStore.adopt(both.reversed()) == filed)
            YourModelStore.choose(small, byHand: true)
            #expect(YourModelStore.adopt(both)?.model == "qwen3:4b")
            YourModelStore.chooseForStudio(large)
            #expect(YourModelStore.current()?.enabled == true)
        }

        @Test func aRewriteNeverLooksPastAModelThatIsSwitchedOff() async {
            fresh()
            defer { fresh() }
            YourModelStore.choose(candidate("qwen3:4b", size: 4), byHand: true)
            YourModelStore.setStudio(false)
            let told = Told()
            let rewriter = ImageGenRewriter(home: { $0() })
            rewriter.start(
                brief: "a fox", ask: ImageGenRewriteAsk(system: "", user: ""), writers: [],
                on: {
                    told.looked()
                    return []
                }, onChange: { told.heard($0) })
            for _ in 0..<200 where told.drafts == 0 { try? await Task.sleep(nanoseconds: 10_000_000) }
            #expect(told.drafts == 1 && told.looks == 0)
            #expect(ImageGenRewriteWords.nobodyWrites == "qwen3 · off")
            #expect(YourModelStore.current()?.model == "qwen3:4b")
        }

        @MainActor @Test func aWatchHearsTheModelWhoPickedItAndTheStudioSwitchAndNothingElse() {
            fresh()
            defer { fresh() }
            let heard = Told()
            let watch = YourModelWatch { heard.looked() }
            withExtendedLifetime(watch) {
                YourModelStore.choose(candidate("qwen3:4b", size: 4), byHand: false)
                YourModelStore.choose(candidate("qwen3:4b", size: 4), byHand: true)
                ImageGenStore.remember(engine: ImageGenStore.engine(), aspect: ImageGenStore.aspect())
                YourModelStore.setStudio(false)
            }
            #expect(heard.looks == 3)
        }

        private final class Told: @unchecked Sendable {
            private let lock = NSLock()
            private var counts = (drafts: 0, looks: 0)
            var drafts: Int { lock.withLock { counts.drafts } }
            var looks: Int { lock.withLock { counts.looks } }
            func heard(_ draft: ImageGenRewriteDraft?) { lock.withLock { counts.drafts += 1 } }
            func looked() { lock.withLock { counts.looks += 1 } }
        }

        @Test func nothingFoundOffersGetOne() {
            fresh()
            let setup = YourModelSetup()
            setup.landed([])
            #expect(setup.state.page == .getOne)
            #expect(setup.state.fetchesInto == nil)
        }

        @Test func anEmptyOllamaCanFetchTheRecommendedModel() {
            fresh()
            let setup = YourModelSetup()
            setup.landed([server([])])
            #expect(setup.state.page == .getOne)
            #expect(setup.state.fetchesInto == "http://127.0.0.1:11434")
            #expect(setup.state.servers.isEmpty)
        }

        @Test func anOllamaHoldingOnlyATinyModelIsOfferedABetterOne() {
            fresh()
            let setup = YourModelSetup()
            let tiny = candidate("gemma3:1b", size: 1)
            setup.landed([server([tiny])])
            #expect(setup.state.page == .pick)
            #expect(YourModelSetup.tooSmall(tiny))
            #expect(setup.state.fetchesInto == "http://127.0.0.1:11434")
            #expect(!YourModelSetup.tooSmall(candidate("mystery", size: nil)))
        }

        @Test func anAgentIsOfferedOnceForEachMachine() {
            let saved = [
                ("bridge", "arch", "http://arch:4098"), ("opencode", "arch", "http://arch:4096"),
                ("omp", "Arch", "http://100.91.0.4:4097"), ("mac", "macbook", "http://macbook:4098"),
                ("a", "a", "http://a:1"), ("b", "b", "http://b:1"), ("c", "c", "http://c:1"),
            ].map { ConnectionProfile(id: $0.0, name: $0.1, backend: .openCode, baseURL: URL(string: $0.2)!) }
            #expect(YourModelGetOne.askable(saved).map(\.id) == ["bridge", "mac", "a", "b"])
            #expect(YourModelGetOne.askable([]).isEmpty)
        }

        @Test func choosingAnotherIsByHand() {
            fresh()
            let setup = YourModelSetup()
            let warm = candidate("qwen3:8b", size: 8)
            let other = candidate("gemma4:e4b", size: 4)
            setup.landed([server([warm, other])])
            setup.showAll(true)
            #expect(setup.state.showsAll)
            setup.choose(other)
            #expect(!setup.state.showsAll)
            #expect(!setup.state.tookDefault)
        }

        @Test func anAddressIsReadOnlyOnThePersonsOwnNetwork() {
            #expect(YourModelSetup.base("192.168.1.20:11434") == "http://192.168.1.20:11434")
            #expect(YourModelSetup.base("http://127.0.0.1:8081/v1") == "http://127.0.0.1:8081")
            #expect(YourModelSetup.base("http://127.0.0.1:8081/v1/chat/completions") == "http://127.0.0.1:8081")
            #expect(YourModelSetup.base("localhost") == "http://localhost:11434")
            #expect(YourModelSetup.base("arch.tail1234.ts.net:8081") == "http://arch.tail1234.ts.net:8081")
            #expect(YourModelSetup.base("arch:8081") == "http://arch:8081")
            #expect(YourModelSetup.base("https://api.openai.com/v1") == nil)
            #expect(YourModelSetup.base("") == nil)
            #expect(YourModelSetup.base("http://user:pw@10.0.0.2:8080") == nil)
        }

        @Test func anAddressOffTheNetworkIsRefusedWithoutAsking() {
            fresh()
            let setup = YourModelSetup()
            setup.landed([])
            setup.openManual()
            #expect(setup.state.page == .manual)
            setup.setAddress("https://api.example.com")
            setup.check()
            #expect(setup.state.check == .refused(YourModelSetupWords.notPrivate))
            setup.back()
            #expect(setup.state.page == .getOne)
        }

        @Test func theChosenModelTellsTheFilmTurnAndIsFiledWithItsUses() async throws {
            fresh()
            let transport = GistTransport()
            let setup = YourModelSetup(transport: transport)
            let seen = Seen()
            setup.onChange = { seen.add($0) }
            let warm = candidate("qwen3:32b", size: 32)
            setup.landed([server([warm])])
            setup.useChosen()
            #expect(setup.state.page == .trying)
            await waitFor(setup) { if case .told = $0.trial { return true } else { return false } }
            guard case .told(let gist, _) = setup.state.trial else {
                Issue.record("no telling: \(setup.state.trial)")
                return
            }
            #expect(gist.title == "Shipping the film")
            #expect(gist.stepCount == NeuralGistSample.stepCount)
            #expect(seen.last?.trial == setup.state.trial)
            setup.setUses(YourModelSetup.Uses(inShort: true, studio: false, shipped: false, clean: false))
            let filed = try #require(setup.finish())
            #expect(filed.model == "qwen3:32b")
            #expect(filed.chosenByHand == false)
            #expect(filed.enabled == false)
            #expect(NeuralGistSetting.isOn)
            #expect(!ShippedSetting.isOn)
            #expect(!CleanSetting.current.modelTidies)
            #expect(setup.state.page == .done)
            #expect(!NeuralGistInvite.isOpen)
            fresh()
        }

        @Test func aFailedTellingCanGoBackToTheList() async {
            fresh()
            let transport = GistTransport()
            transport.fails = true
            let setup = YourModelSetup(transport: transport)
            setup.landed([server([candidate("qwen3:8b", size: 8)])])
            setup.useChosen()
            await waitFor(setup) { if case .failed = $0.trial { return true } else { return false } }
            #expect(setup.state.trial == .failed(NeuralGistSample.failed))
            setup.back()
            #expect(setup.state.page == .pick)
            #expect(setup.state.trial == .idle)
        }

        @Test func theInviteIsMadeOnlyOverAnOutlineWithNothingFiled() {
            fresh()
            let wasMuted = NeuralGistDesk.shared.isMuted
            NeuralGistDesk.shared.isMuted = false
            defer { NeuralGistDesk.shared.isMuted = wasMuted }
            let outline = NeuralGistPane(
                phase: .told, title: "Ship the film", byline: "", now: "It shipped.", rows: [], isRunning: false,
                isRefreshing: false, stepCount: 20, isModelWritten: false)
            let told = NeuralGistPane(
                phase: .told, title: "Ship the film", byline: "Qwen", now: "It shipped.", rows: [], isRunning: false,
                isRefreshing: false, stepCount: 20, isModelWritten: true)
            #expect(NeuralGistInvite.shows(for: outline))
            #expect(!NeuralGistInvite.shows(for: told))
            #expect(!NeuralGistInvite.shows(for: nil))
            NeuralGistDesk.shared.useDevice(GistDevice())
            #expect(!NeuralGistInvite.shows(for: outline))
            NeuralGistDesk.shared.useDevice(nil)
            #expect(NeuralGistInvite.shows(for: outline))
            NeuralGistSetting.set(false)
            #expect(!NeuralGistInvite.shows(for: outline))
            NeuralGistSetting.set(true)
            ImageGenStore.remember(helper: ImageGenHelper(address: "http://127.0.0.1:11434", model: "qwen3:8b"))
            #expect(!NeuralGistInvite.shows(for: outline))
            ImageGenStore.remember(helper: nil)
            NeuralGistInvite.decline()
            #expect(!NeuralGistInvite.shows(for: outline))
            fresh()
        }

        @Test func ollamaProgressIsSaidInAPersonsWords() {
            #expect(OllamaPull.said("pulling manifest", total: 0, done: 0) == YourModelSetupWords.fetchStarting)
            #expect(OllamaPull.said("verifying sha256 digest", total: 0, done: 0) == YourModelSetupWords.fetchVerifying)
            let line = OllamaPull.said("pulling 6a0746a1ec1a", total: 2_500_000_000, done: 1_250_000_000)
            #expect(!line.contains("6a0746"))
            #expect(line.contains("GB"))
        }
    }
}
