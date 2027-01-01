#if os(macOS) || os(Linux)
    import CodingAgentKit
    import Foundation
    import LocalKit
    import Testing

    @testable import TailscodeCore

    #if canImport(FoundationNetworking)
        import FoundationNetworking
    #endif

    /// How well and how fast a model tells real turns in short, asked both ways the app knows: the whole log, which
    /// the model cuts into stages itself, and the log already cut into parts, which it only names.
    ///
    /// `TAILSCODE_TELLING_BENCH='http://127.0.0.1:8099|name' swift test --filter LiveTellingBench`. The turns are the
    /// latest ones in `~/.claude/projects`, read where they lie and sent only to the address named; `_COUNT` says how
    /// many (22), `_STEPS` how long each is at least, `_BUDGET` how many characters of the log a parted ask may hold and `_OUT` a folder each run's words
    /// are left in to be read.
    @Suite("Telling real turns on a real model")
    struct LiveTellingBench {
        static let environment = ProcessInfo.processInfo.environment

        struct Turn: Sendable {
            let name: String
            let model: NeuralBrainModel
            let prompt: String?
            let answer: String?
        }

        struct Outcome: Sendable {
            let turn: String
            let gist: NeuralGist?
            let raw: String
            let log: String
            let seconds: Double
            let prompt: Int
            let answer: Int
        }

        @Test("It tells them", .enabled(if: environment["TAILSCODE_TELLING_BENCH"] != nil))
        func tells() async throws {
            let parts = (Self.environment["TAILSCODE_TELLING_BENCH"] ?? "").split(separator: "|").map(String.init)
            let (address, model) = (try #require(parts.first), parts.count > 1 ? parts[1] : "")
            let count = Self.environment["TAILSCODE_TELLING_BENCH_COUNT"].flatMap(Int.init) ?? 22
            let budget = Self.environment["TAILSCODE_TELLING_BENCH_BUDGET"].flatMap(Int.init) ?? NeuralGistAsk.logBudget
            let ways = (Self.environment["TAILSCODE_TELLING_BENCH_WAYS"] ?? "whole,parted").split(separator: ",")
            let turns = try await Self.turns(count)
            for way in ways {
                let parted = way == "parted"
                var outcomes: [Outcome] = []
                for turn in turns {
                    let account = turn.model.account(answer: turn.answer, prompt: turn.prompt)
                    let steps = turn.model.steps.count
                    let ask =
                        parted
                        ? NeuralGistAsk.makeParted(
                            account: account, stepCount: steps, running: false, prompt: turn.prompt, answer: turn.answer,
                            language: nil, budget: budget)
                        : NeuralGistAsk.make(
                            account: account, stepCount: steps, running: false, prompt: turn.prompt, answer: turn.answer,
                            told: nil, language: nil)
                    guard let ask else { continue }
                    outcomes.append(await Self.send(ask, turn: turn.name, to: address, model: model))
                }
                try Self.report(outcomes, model: model, way: String(way))
            }
        }

        /// A model at an address asked to tidy the way the device's own is, so the two are judged by one check.
        struct Tidier: CleanDeviceModel {
            let address: String
            let model: String
            var name: String { model }
            let place = "here"
            let isAvailable = true
            let mayTell = true
            let isWarm = false

            func clean(_ ask: CleanAsk) async -> CleanAnswer? {
                guard let url = URL(string: address + "/v1/chat/completions") else { return nil }
                return (try? await NeuralGistURLTransport().post(url, body: ask.body(model: model))).flatMap {
                    ask.read(completion: $0)
                }
            }
        }

        /// The other three things a small model is put to: replies tidied at each stop and checked as the app checks
        /// them, and a few words grown into a picture's brief.
        @Test("It tells the sample of the Your model page", .enabled(if: environment["TAILSCODE_TELLING_BENCH"] != nil))
        func tellsTheSample() async throws {
            let parts = (Self.environment["TAILSCODE_TELLING_BENCH"] ?? "").split(separator: "|").map(String.init)
            let helper = ImageGenHelper(address: try #require(parts.first), model: parts.count > 1 ? parts[1] : "")
            print("SAMPLE " + (NeuralGistSample.ask(parted: true)?.user ?? ""))
            for _ in 0..<6 {
                let gist = await NeuralGistSample.write(helper: helper)
                print("SAMPLE \(gist?.title ?? "nothing") | \(gist?.now ?? "")")
                #expect(gist != nil)
            }
        }

        @Test("It tidies replies and writes briefs", .enabled(if: environment["TAILSCODE_TELLING_BENCH"] != nil))
        func tidiesAndWrites() async throws {
            let parts = (Self.environment["TAILSCODE_TELLING_BENCH"] ?? "").split(separator: "|").map(String.init)
            let (address, model) = (try #require(parts.first), parts.count > 1 ? parts[1] : "")
            let count = Self.environment["TAILSCODE_TELLING_BENCH_COUNT"].flatMap(Int.init) ?? 22
            let replies = try await Self.turns(count).compactMap(\.answer).filter { CleanText.words($0) > 60 }
            let desk = CleanDesk(helper: { nil }, isReady: { _ in false }, duty: DeviceModelDuty(), cache: .disabled)
            var words = ""
            for level in [CleanLevel.edited, .briefing, .telegram, .grunt] {
                var verdicts: [String: Int] = [:]
                var times: [Double] = []
                for reply in replies {
                    let read = await desk.measure(
                        reply, level: level, recipe: .standard, with: Tidier(address: address, model: model))
                    verdicts[read.verdict, default: 0] += 1
                    times.append(read.seconds)
                    words += "## \(level.id) \(read.verdict)\n\(read.model?.text ?? read.answer?.text ?? "-")\n\n"
                }
                let median = times.sorted()[times.count / 2]
                print("TIDY \(model) \(level.id):", verdicts.map { "\($0.key) \($0.value)" }.sorted().joined(separator: ", "),
                    String(format: "median %.1f s", median))
            }
            let briefs = ["a lighthouse in a storm", "my cat as an astronaut", "poster for a jazz night", "minimal app icon of a whale",
                "two friends hiking at sunrise, film photo"]
            for brief in briefs {
                let began = Date()
                let read = try? await ImageGenEnhancer(helper: ImageGenHelper(address: address, model: model)).enhance(brief)
                let length = read.map { ImageGenBrief.words(in: $0.prompt) } ?? 0
                print("BRIEF \(model) \(length) words in \(String(format: "%.1f", Date().timeIntervalSince(began))) s: \(brief)")
                words += "## brief \(brief)\n\(read?.prompt ?? "-")\n\n"
            }
            guard let folder = Self.environment["TAILSCODE_TELLING_BENCH_OUT"] else { return }
            try words.write(toFile: folder + "/\(model)-tidy.txt", atomically: true, encoding: .utf8)
        }

        static func send(_ ask: NeuralGistAsk, turn: String, to address: String, model: String) async -> Outcome {
            var request = URLRequest(url: URL(string: address + "/v1/chat/completions")!)
            request.httpMethod = "POST"
            request.timeoutInterval = 300
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = ask.body(model: model)
            let began = Date()
            let data = (try? await QuietAsk.data(for: request, session: .shared).data) ?? Data()
            let took = Date().timeIntervalSince(began)
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let usage = object?["usage"] as? [String: Any]
            let choice = (object?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any]
            return Outcome(
                turn: turn, gist: ask.read(completion: data, writer: model, place: ""),
                raw: choice?["content"] as? String ?? String(decoding: data.prefix(400), as: UTF8.self), log: ask.user,
                seconds: took, prompt: (usage?["prompt_tokens"] as? NSNumber)?.intValue ?? 0,
                answer: (usage?["completion_tokens"] as? NSNumber)?.intValue ?? 0)
        }

        /// What is wrong with a telling that was read: what a person would notice at a glance.
        static func faults(_ outcome: Outcome) -> [String] {
            guard let gist = outcome.gist else { return ["unread"] }
            var found: [String] = []
            let names = gist.stages.map { $0.says.lowercased() }
            if Set(names).count < names.count { found.append("repeats") }
            if !(2...10).contains(gist.title.split(separator: " ").count) { found.append("title") }
            if names.contains(where: { $0.split(separator: " ").count < 2 }) { found.append("thin") }
            let words = ([gist.title, gist.now] + gist.stages.map(\.says)).joined(separator: " ")
            if words.range(of: #"\b([Tt]he (agent|assistant|team|developer)|[Pp]art \d)\b"#, options: .regularExpression) != nil {
                found.append("names who")
            }
            let log = outcome.log.lowercased()
            let named = words.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "." && $0 != "_" })
                .filter { $0.contains(where: \.isNumber) || $0.dropFirst().contains(where: \.isUppercase) }
                .map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
            if let invented = named.first(where: { !log.contains($0) }) { found.append("invents \(invented)") }
            return found
        }

        static func report(_ outcomes: [Outcome], model: String, way: String) throws {
            let read = outcomes.filter { $0.gist != nil }
            let clean = outcomes.filter { faults($0).isEmpty }
            let times = outcomes.map(\.seconds).sorted()
            func at(_ share: Double) -> String {
                times.isEmpty ? "-" : String(format: "%.1f", times[min(times.count - 1, Int(Double(times.count) * share))])
            }
            let prompt = outcomes.map(\.prompt).reduce(0, +) / max(1, outcomes.count)
            let answer = outcomes.map(\.answer).reduce(0, +) / max(1, outcomes.count)
            print(
                "TELLING \(model) \(way): read \(read.count)/\(outcomes.count), clean \(clean.count), median \(at(0.5)) s, p90 \(at(0.9)) s, tokens \(prompt) in \(answer) out"
            )
            let faulty = Dictionary(grouping: outcomes.flatMap(faults)) { $0.split(separator: " ").first.map(String.init) ?? "" }
            print("TELLING \(model) \(way) faults:", faulty.map { "\($0.key) \($0.value.count)" }.sorted().joined(separator: ", "))
            guard let folder = environment["TAILSCODE_TELLING_BENCH_OUT"] else { return }
            var text = ""
            for outcome in outcomes {
                text += "## \(outcome.turn) \(String(format: "%.1f", outcome.seconds)) s  \(faults(outcome).joined(separator: "; "))\n"
                guard let gist = outcome.gist else {
                    text += "RAW \(outcome.raw)\n\n"
                    continue
                }
                text += "\(gist.title)\n\(gist.now)\n"
                for stage in gist.stages { text += "  \(stage.from)-\(stage.to) \(stage.says)\n" }
                text += "\n"
            }
            try text.write(toFile: folder + "/\(model)-\(way).txt", atomically: true, encoding: .utf8)
        }

        /// The latest settled turns worth telling, at most two of one chat, so one long day is not the whole bench.
        static func turns(_ count: Int) async throws -> [Turn] {
            let home = FileManager.default.homeDirectoryForCurrentUser
            let backend = LocalBackend(folder: home.appendingPathComponent(".claude/projects"), readsNamedFiles: false)
            let least = environment["TAILSCODE_TELLING_BENCH_STEPS"].flatMap(Int.init) ?? NeuralGistPolicy.fewestSteps
            var turns: [Turn] = []
            for session in try await backend.listSessions().sorted(by: { $0.updatedAt > $1.updatedAt }).dropFirst(6) {
                guard turns.count < count else { break }
                guard let messages = try? await backend.messages(for: session.id) else { continue }
                let told = NeuralTurns.partition(messages: messages, running: false).filter {
                    $0.steps.count >= least
                }
                for turn in told.suffix(2) {
                    let prompt = messages.firstIndex { turn.memberMessageIDs.contains($0.id) }.flatMap { first in
                        messages[..<first].last { $0.role == .user }?.text
                    }
                    let wanted = Set(turn.answerPartIDs)
                    let answer = messages.filter { turn.memberMessageIDs.contains($0.id) }.flatMap { message in
                        message.parts.compactMap { part -> String? in
                            guard wanted.contains("\(message.id):\(part.id)"), case .text(let text) = part.kind else { return nil }
                            return text
                        }
                    }
                    turns.append(
                        Turn(
                            name: "\(session.id.prefix(6))#\(turn.steps.count)", model: NeuralBrainModel(turn: turn),
                            prompt: prompt, answer: answer.isEmpty ? nil : answer.joined(separator: "\n")))
                }
            }
            return Array(turns.prefix(count))
        }
    }
#endif
