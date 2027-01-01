import CSpeechEngine
import Foundation
import Testing

@testable import TailscodeCore

@Suite("Speech engine")
struct SpeechEngineTests {
    @Test(
        "A locale finds the pack that hears it",
        arguments: [
            ("en-US", "en-es-it-pt.tzf", "en"), ("en_GB.UTF-8", "en-es-it-pt.tzf", "en"), ("fi", "hu-fi-et.tzf", "fi"),
            ("no", "nl-sv-no-da-is-af.tzf", "no-Bokmål"), ("nn-NO", "nl-sv-no-da-is-af.tzf", "no-Nynorsk"),
            ("pt-BR", "en-es-it-pt.tzf", "pt"), ("zh-Hant-TW", "zh.tzf", "zh-Hant"), ("zh-TW", "zh.tzf", "zh-Hant"),
            ("zh-CN", "zh.tzf", "zh-Hans"), ("zh-Hant-HK", "yue.tzf", "yue"), ("yue-CN", "yue.tzf", "yue"),
            ("sr-Latn-RS", "bg-sr-hr-bs-sl-mk.tzf", "sr_latn"), ("ckb", "ku.tzf", "ku-Sorani"),
        ])
    func finds(identifier: String, pack: String, code: String) {
        let found = SpeechPack.hearing(identifier)
        #expect(found?.pack.id == pack)
        #expect(found?.code == code)
    }

    @Test("A language no pack hears has none", arguments: ["ga-IE", "", "C", "tlh"])
    func findsNothing(identifier: String) {
        #expect(SpeechPack.hearing(identifier) == nil)
    }

    @Test("Every language offered is in exactly one pack")
    func packsDoNotOverlap() {
        let every = SpeechPack.all.flatMap(\.languages.keys)
        #expect(every.count == Set(every).count)
        #expect(every.count >= 70)
        #expect(every.allSatisfy { SpeechPack.language(of: $0) == $0 })
        #expect(Set(SpeechPack.all.map(\.file.sha256)).count == SpeechPack.all.count)
    }

    @Test("The checksum is SHA-256 at every length around a block")
    func checksum() throws {
        let known = [
            0: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            3: "9834876dcfb05cb167a5c24953eba58c4ac89b1adf57f28f2f9d09af107ee8f0",
            55: "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318",
            56: "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a",
            64: "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb",
            1000: "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3",
        ]
        let file = Self.scratch().appendingPathComponent("sum")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        for (length, sum) in known {
            try Data(repeating: UInt8(ascii: "a"), count: length).write(to: file)
            #expect(FilePackStore.sha256(of: file) == sum, "\(length) bytes")
        }
    }

    @Test("A pack is fetched, checked, opened and kept whole")
    func installs() async throws {
        let store = Self.store(FakeFetcher())
        defer { try? FileManager.default.removeItem(at: store.folder) }
        #expect(store.state(of: Self.pack) == .absent)
        try await Self.install(on: store)
        #expect(store.state(of: Self.pack) == .installed)
        let paths = try #require(store.paths(of: Self.pack))
        #expect(try Data(contentsOf: paths.pack).count == 6_400)
        #expect(try String(contentsOf: paths.detector, encoding: .utf8).hasPrefix("voice detector\n"))
        #expect(store.bytesOnDisk(of: Self.pack) == 7_000)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path).count == 2, "nothing half done stays")
        store.remove(Self.pack)
        #expect(store.state(of: Self.pack) == .absent)
    }

    @Test("A download that is not what was pinned is refused and leaves nothing")
    func refusesDamage() async throws {
        let store = Self.store(FakeFetcher(damage: true))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        await #expect(throws: (any Error).self) { try await Self.install(on: store) }
        guard case .failed = store.state(of: Self.pack) else {
            Issue.record("a damaged pack must read as failed")
            return
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path).isEmpty)
    }

    @Test("A cancelled download is absent again and can start over")
    func cancels() async throws {
        let fetcher = FakeFetcher(isHeld: true)
        let store = Self.store(fetcher)
        defer { try? FileManager.default.removeItem(at: store.folder) }
        store.install(Self.pack)
        guard case .installing = store.state(of: Self.pack) else {
            Issue.record("a started pack must read as installing")
            return
        }
        store.cancel(Self.pack)
        #expect(store.state(of: Self.pack) == .absent)
        fetcher.isHeld = false
        try await Self.install(on: store)
        #expect(store.state(of: Self.pack) == .installed)
    }

    @Test("A pack nobody used for months goes, and the voice detector stays")
    func prunes() async throws {
        let store = Self.store(FakeFetcher())
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try await Self.install(on: store)
        let leftover = store.folder.appendingPathComponent("\(UUID().uuidString)-test.tzf.part")
        try Data(count: 9).write(to: leftover)
        store.prune()
        #expect(FileManager.default.fileExists(atPath: leftover.path), "it may be another copy's download")
        store.prune(now: Date().addingTimeInterval(SpeechPackStore.keep - 86_400))
        #expect(store.state(of: Self.pack) == .installed)
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
        store.prune(now: Date().addingTimeInterval(SpeechPackStore.keep + 86_400))
        #expect(store.state(of: Self.pack) == .absent)
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path).count == 1)
    }

    @Test("Sound comes out at two thirds of the rate, the voice kept and what would fold over it gone")
    func resamples() {
        func level(of tone: Double) -> (level: Double, count: Int) {
            var sound = SpeechSound()
            let samples = (0..<24_000).map { Int16(16_000 * sin(2 * .pi * tone * Double($0) / 24_000)) }
            var out: [Float] = []
            var start = 0
            for length in [1, 7, 1_920, 333, 24_000] {
                let piece = samples[start..<min(start + length, samples.count)]
                out += sound.hear(piece.withUnsafeBytes { Data($0) })
                start += piece.count
            }
            out += sound.finish()
            let middle = out[1_000..<15_000]
            let mean = middle.reduce(0.0) { $0 + Double($1) * Double($1) } / Double(middle.count)
            return ((mean * 2).squareRoot() * 32_768 / 16_000, out.count)
        }
        for tone in [200.0, 1_000, 3_000, 6_000] {
            let heard = level(of: tone)
            #expect(abs(heard.level - 1) < 0.02, "\(tone) Hz came out at \(heard.level)")
            #expect(abs(heard.count - 16_000) <= 1)
        }
        #expect(level(of: 10_000).level < 0.003)
    }

    @Test("Cutting the sound differently changes nothing")
    func resamplesInAnyPieces() {
        let samples = (0..<9_600).map { Int16(truncatingIfNeeded: ($0 * 7_919) % 20_000 - 10_000) }
        func hear(_ size: Int) -> [Float] {
            var sound = SpeechSound()
            var out: [Float] = []
            for start in stride(from: 0, to: samples.count, by: size) {
                out += sound.hear(samples[start..<min(start + size, samples.count)].withUnsafeBytes { Data($0) })
            }
            return out + sound.finish()
        }
        let whole = hear(samples.count)
        for size in [1, 2, 3, 5, 1_920] { #expect(hear(size) == whole) }
    }

    @Test("A voice comes out at one loudness however quiet it went in, never clipped, however it is cut")
    func levels() {
        func voice(_ height: Float) -> [Float] {
            (0..<48_000).map { height * sin(Float($0) * 0.08) * ($0 % 16_000 < 10_000 ? 1 : 0.001) }
        }
        func leveled(_ samples: [Float], _ size: Int) -> [Float] {
            var level = SpeechLevel()
            let pieces = stride(from: 0, to: samples.count, by: size).flatMap {
                level.hear(Array(samples[$0..<min($0 + size, samples.count)]))
            }
            return pieces + level.finish()
        }
        for height in [Float(0.004), 0.03, 0.3, 1] {
            let out = leveled(voice(height), 1_280)
            #expect(out.count == 48_000)
            let peak = out[35_000..<42_000].map(abs).max() ?? 0
            #expect(peak > 0.1 && peak < 0.25, "\(height) came out at \(peak)")
            #expect(out.allSatisfy { abs($0) <= 0.91 })
            #expect(leveled(voice(height), 777) == out)
        }
        let room = (0..<48_000).map { _ in Float.random(in: -0.0002...0.0002) }
        #expect(leveled(room, 1_280).allSatisfy { abs($0) < 0.02 }, "an empty room stays quiet")
    }

    @Test("The engine's events become what a take is told")
    func readsEvents() {
        let json = """
            [{"type":"commit","words":[{"text":"Fix","start":0,"end":1},{"text":"it.","start":1,"end":2}]},
             {"type":"eou","at":1.0,"p":0.9},
             {"type":"partial","open":[{"text":"Then","start":2,"end":3}],"tail":[{"text":"run...","start":3,"end":4}]}]
            """
        #expect(SpeechWords.live(json) == [.final("Fix it."), .volatile("Then run")])
        #expect(SpeechWords.live("not json").isEmpty)
        let cut = #"[{"type":"commit","words":[{"text":"and","start":0,"end":1},{"text":"then...","start":1,"end":2}]}]"#
        #expect(SpeechWords.live(cut, isLast: true) == [.final("and then")])
        let chinese = #"[{"text":"你","start":0,"end":1},{"text":"好","start":1,"end":2,"join":true}]"#
        #expect(SpeechWords.sentence(chinese) == .final("你好"))
    }

    @Test("Chinese and Japanese sentences meet without a space")
    func joinsUnspaced() {
        #expect(DictationText.join("你好。", "世界") == "你好。世界")
        #expect(DictationText.join("はい", "そうです") == "はいそうです")
        #expect(DictationText.join("Fix it.", "Then run") == "Fix it. Then run")
        #expect(DictationText.join("运行", "make") == "运行 make")
    }

    @Test("Send waits for an engine that has said nothing of the last sentence yet")
    func sendWaitsForAWholeSentence() async {
        let take = DictationSession(
            capture: SpeechSilence(), recognizer: SentenceRecognizer(after: 0.8), language: "en",
            vocabulary: .empty, atStartOfBox: true)
        await take.open(mode: .handsFree)
        #expect(await take.finish(sending: true) == DictationTake(text: "Every word", end: .sent(words: 2)))
    }

    @Test("The system's ears stand in until a pack is here, and for what no pack hears")
    func routes() async throws {
        let store = Self.store(FakeFetcher(isHeld: true))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        let own = TinyDictationRecognizer(store: store, keepWarm: 1)
        let both = DeviceDictation(own: own, system: SystemStandIn(isReady: true), store: store)
        #expect(await both.readiness(language: "en-US") == .ready)
        #expect(await both.readiness(language: "ga") == .ready)
        #expect(await both.languages().contains("ga"))
        #expect(await both.language(for: "ga", hint: nil) == "ga")
        let alone = DeviceDictation(own: own, system: nil, store: store)
        #expect(await alone.language(for: "ga", hint: nil) == nil)
        guard TinyDictationRecognizer.isBuiltIn else { return }
        let waiting = DeviceDictation(own: own, system: SystemStandIn(isReady: false), store: store)
        let bytes = try #require(SpeechPack.hearing("en")?.pack.bytes)
        #expect(await waiting.readiness(language: "en-US") == .needsDownload(bytes: bytes))
        #expect(await alone.readiness(language: "en-US") == .needsDownload(bytes: bytes))
    }

    static let voice = SpeechPack.published(
        name: "voice", bytes: 42, sha256: "9b23e6949039de41f27684c170ad82089e38014abae22093f6cd5d75d5d41cd8")
    static let pack = SpeechPack(
        name: "test", bytes: 65, sha256: "44e540468d4e140d2dec0a5e35347020f1462d0ad9799376b84e5cccdc09dfa1",
        languages: ["en": "en"])

    static func scratch() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("speech-\(UUID().uuidString)", isDirectory: true)
    }

    private static func store(_ fetcher: FakeFetcher) -> SpeechPackStore {
        SpeechPackStore(folder: scratch(), detector: voice, fetcher: fetcher)
    }

    private static func install(on store: SpeechPackStore) async throws {
        let (states, told) = AsyncStream<SpeechPackStore.State>.makeStream()
        let watch = store.watch { _, state in told.yield(state) }
        defer { store.unwatch(watch) }
        store.install(pack)
        for await state in states {
            switch state {
            case .installed: return
            case .failed(let reason): throw DictationEngineError.failed(reason)
            case .absent, .installing: continue
            }
        }
    }
}

/// The real engine on real packs: `TAILSCODE_SPEECH_FOLDER` names a folder laid out as the app's own is.
@Suite("Speech engine, live", .enabled(if: ProcessInfo.processInfo.environment["TAILSCODE_SPEECH_FOLDER"] != nil), .serialized)
struct SpeechEngineLiveTests {
    @Test("Hears a clip live and by the sentence, twice over", arguments: [false, true])
    func hears(whole: Bool) async throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TAILSCODE_SPEECH_FOLDER"] ?? "")
        let engine = TinyDictationRecognizer(store: SpeechPackStore(folder: folder), keepWarm: 5, alwaysWhole: whole)
        for _ in 0..<2 {
            let stream = try await engine.begin(language: "en-US", vocabulary: ["Tailscode"])
            for start in stride(from: 0, to: Self.clip.count, by: 3_840) {
                await engine.accept(Self.clip[start..<min(start + 3_840, Self.clip.count)])
            }
            await engine.end()
            var words = ""
            for try await heard in stream {
                if case .final(let text) = heard { words = DictationText.join(words, text) }
            }
            #expect(words.lowercased().contains("still declining"), "heard \"\(words)\"")
        }
        #expect(await engine.lastWordsAllowance() == (whole ? TinyDictationRecognizer.sentenceAllowance : 0))
        let stream = try await engine.begin(language: "en", vocabulary: [])
        await engine.accept(Self.clip)
        await engine.abort()
        for try await heard in stream { Issue.record("said \(heard) after it was dropped") }
    }

    @Test("A device that was too busy to keep up is timed again, but not at once")
    func pace() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TAILSCODE_SPEECH_FOLDER"] ?? "")
        let (pack, code) = try #require(SpeechPack.hearing("en"))
        let paths = try #require(SpeechPackStore(folder: folder).paths(of: pack))
        let model = try #require(ts_speech_model_open(paths.pack.path, paths.detector.path, 1, nil, 0))
        defer { ts_speech_model_free(model) }
        let suite = "speech-pace-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let name = "timed-\(suite)"
        let now = ProcessInfo.processInfo.systemUptime
        #expect(!SpeechPace.isDue(name, defaults: defaults), "nothing was timed yet")
        SpeechPace.askAgain(model, pack: name, language: code, defaults: defaults)
        defaults.set([name: SpeechPace.live - 1], forKey: SpeechPace.key)
        #expect(!SpeechPace.keepsUp(model, pack: name, language: code, defaults: defaults), "an answer stands for a while")
        #expect(!SpeechPace.isDue(name, now: now + 60, defaults: defaults))
        #expect(SpeechPace.isDue(name, now: now + SpeechPace.patience + 60, defaults: defaults))
        defaults.set([name: SpeechPace.live + 1], forKey: SpeechPace.key)
        #expect(!SpeechPace.isDue(name, now: now + SpeechPace.patience + 60, defaults: defaults), "a fast one is never asked")
    }

    /// Real recordings through the whole path a take uses, scored against what was read: `TAILSCODE_SPEECH_CLIPS`
    /// names a folder with `<language>.tsv` as FLEURS writes it and `<language>/<name>.pcm` at 24 kHz.
    @Test("Hears recordings as well as the engine alone does", arguments: [("en_us", 0.14), ("fi_fi", 0.16)], [false, true])
    func scores(set: (name: String, limit: Double), whole: Bool) async throws {
        guard let root = ProcessInfo.processInfo.environment["TAILSCODE_SPEECH_CLIPS"].map(URL.init(fileURLWithPath:)) else { return }
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent(set.name).path) else { return }
        let table = try String(contentsOf: root.appendingPathComponent("\(set.name).tsv"), encoding: .utf8)
        var read: [String: String] = [:]
        for row in table.split(separator: "\n") {
            let cells = row.split(separator: "\t", omittingEmptySubsequences: false)
            read[String(cells[1]).replacingOccurrences(of: ".wav", with: ".pcm")] = String(cells[3])
        }
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TAILSCODE_SPEECH_FOLDER"] ?? "")
        let engine = TinyDictationRecognizer(store: SpeechPackStore(folder: folder), keepWarm: 5, alwaysWhole: whole)
        var (wrong, total, seconds) = (0, 0, 0.0)
        let started = ContinuousClock.now
        for name in try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(set.name).path).sorted() {
            guard let words = read[name].map(Self.plain) else { continue }
            let sound = try Data(contentsOf: root.appendingPathComponent("\(set.name)/\(name)"))
            let heard = Self.plain(try await Self.hear(sound, with: engine, language: String(set.name.prefix(2))))
            wrong += Self.distance(words, heard)
            total += words.count
            seconds += Double(sound.count) / 48_000
        }
        let rate = Double(wrong) / Double(max(total, 1))
        let spent = (ContinuousClock.now - started) / .seconds(1)
        print("speech score \(set.name) \(whole ? "whole" : "live"): \(String(format: "%.1f", rate * 100))% of \(total) words, \(Int(seconds / spent))x")
        #expect(total > 200 && rate < set.limit)
    }

    private static func hear(_ sound: Data, with engine: TinyDictationRecognizer, language: String) async throws -> String {
        let stream = try await engine.begin(language: language, vocabulary: [])
        for start in stride(from: 0, to: sound.count, by: 3_840) {
            await engine.accept(sound[start..<min(start + 3_840, sound.count)])
        }
        await engine.end()
        var words = ""
        for try await heard in stream {
            if case .final(let text) = heard { words = DictationText.join(words, text) }
        }
        return words
    }

    private static func plain(_ text: String) -> [String] {
        String(text.lowercased().replacingOccurrences(of: "'", with: "").map { $0.isLetter || $0.isNumber ? $0 : " " })
            .split(separator: " ").map(String.init)
    }

    private static func distance(_ one: [String], _ other: [String]) -> Int {
        var row = Array(0...other.count)
        for (index, word) in one.enumerated() {
            var corner = row[0]
            row[0] = index + 1
            for place in other.indices {
                let kept = corner + (word == other[place] ? 0 : 1)
                corner = row[place + 1]
                row[place + 1] = min(kept, row[place] + 1, corner + 1)
            }
        }
        return row[other.count]
    }

    /// The spoken clip at 24 kHz, as a microphone would hand it over.
    private static let clip: Data = {
        let samples = SpeechPaceClip.samples
        let raised = (0..<(samples.count - 1) * 3 / 2).map { index -> Int16 in
            let place = Double(index) * 2 / 3
            let low = Int(place)
            return Int16((Double(samples[low]) + Double(samples[low + 1] - samples[low]) * (place - Double(low))) * 32_767)
        }
        return raised.withUnsafeBytes { Data($0) }
    }()
}

private final class FakeFetcher: FilePackFetching, @unchecked Sendable {
    private static let files = [
        "voice.gz": "H4sIAAAAAAAC/yvLz0xOVUhJLUlNLskv4iob5Y5yqcEFABd6qgZYAgAA",
        "test.tzf.gz":
            "H4sIAAAAAAAC/+3HsQ0AEAAEwN4UVvuIKIho7G8OyV13qSt73IxeT9oscXd3d3d3d3d3d3d3//wPr8/GlAAZAAA=",
    ]
    private let damage: Bool
    var isHeld: Bool

    init(damage: Bool = false, isHeld: Bool = false) {
        self.damage = damage
        self.isHeld = isHeld
    }

    func fetch(_ url: URL, to destination: URL, quietly: Bool, progress: @escaping @Sendable (Int64) -> Void) async throws {
        while isHeld { try await Task.sleep(for: .milliseconds(5)) }
        var data = Data(base64Encoded: Self.files[url.lastPathComponent] ?? "") ?? Data()
        if damage, let last = data.indices.last { data[last - 12] ^= 1 }
        try data.write(to: destination)
        progress(Int64(data.count))
    }
}

private final class SentenceRecognizer: DictationRecognizer, @unchecked Sendable {
    private let delay: TimeInterval
    private var output: AsyncThrowingStream<DictationHeard, Error>.Continuation?

    init(after delay: TimeInterval) { self.delay = delay }

    func language(for choice: String?, hint: String?) async -> String? { "en" }
    func readiness(language: String) async -> DictationReadiness { .ready }
    func prepare(language: String) -> AsyncThrowingStream<Double?, Error> { AsyncThrowingStream { $0.finish() } }
    func languages() async -> [String] { ["en"] }
    func accept(_ pcm: Data) async {}
    func abort() async { output?.finish() }
    func lastWordsAllowance() async -> TimeInterval { 4 }

    func begin(language: String, vocabulary: [String]) async throws -> AsyncThrowingStream<DictationHeard, Error> {
        let (stream, output) = AsyncThrowingStream<DictationHeard, Error>.makeStream()
        self.output = output
        return stream
    }

    func end() async {
        try? await Task.sleep(for: .seconds(delay))
        output?.yield(.final("Every word"))
        output?.finish()
    }
}

private struct SystemStandIn: DictationRecognizer {
    let isReady: Bool

    func language(for choice: String?, hint: String?) async -> String? { choice }
    func readiness(language: String) async -> DictationReadiness { isReady ? .ready : .needsDownload(bytes: nil) }
    func prepare(language: String) -> AsyncThrowingStream<Double?, Error> { AsyncThrowingStream { $0.finish() } }
    func languages() async -> [String] { ["en-US", "ga"] }
    func begin(language: String, vocabulary: [String]) async throws -> AsyncThrowingStream<DictationHeard, Error> {
        AsyncThrowingStream { $0.finish() }
    }
    func accept(_ pcm: Data) async {}
    func end() async {}
    func abort() async {}
}

private final class SpeechSilence: VoiceAudioCapture, @unchecked Sendable {
    let level = 0.0
    func start() async throws -> AsyncStream<Data> { AsyncStream { $0.yield(Data(count: 3_840)) } }
    func stop() async {}
}
