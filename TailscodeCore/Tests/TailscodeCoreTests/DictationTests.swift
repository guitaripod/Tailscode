import CodingAgentKit
import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import Testing

@testable import TailscodeCore

@Suite("Dictation: where the words go")
struct DictationInsertionTests {
    @Test("A take joins the word before it with one space, and only where it needs one")
    func spacing() {
        #expect(DictationInsertion(before: "Fix", after: "").compose(settled: "the bug", heard: "").text == "Fix the bug")
        #expect(DictationInsertion(before: "Fix ", after: "").compose(settled: "the bug", heard: "").text == "Fix the bug")
        #expect(DictationInsertion(before: "(", after: ")").compose(settled: "see above", heard: "").text == "(see above)")
        #expect(DictationInsertion(before: "Done", after: "").compose(settled: ", thanks", heard: "").text == "Done, thanks")
        #expect(DictationInsertion(before: "a", after: "b").compose(settled: "middle", heard: "").text == "a middle b")
        #expect(DictationInsertion(before: "a", after: ".").compose(settled: "middle", heard: "").text == "a middle.")
    }

    @Test("A take that starts a sentence gets a capital; one in the middle keeps the engine's case")
    func capitals() {
        #expect(DictationInsertion(before: "", after: "").compose(settled: "rename it", heard: "").text == "Rename it")
        #expect(DictationInsertion(before: "Done. ", after: "").compose(settled: "next", heard: "").text == "Done. Next")
        #expect(DictationInsertion(before: "Done.", after: "").compose(settled: "next", heard: "").text == "Done. Next")
        #expect(DictationInsertion(before: "Line\n", after: "").compose(settled: "next", heard: "").text == "Line\nNext")
        #expect(DictationInsertion(before: "Please ", after: "").compose(settled: "rename it", heard: "").text == "Please rename it")
        #expect(DictationInsertion(before: "Use ", after: "").compose(settled: "Swift", heard: "").text == "Use Swift")
        #expect(DictationInsertion(before: "", after: "").compose(settled: "", heard: "heard first").text == "Heard first")
    }

    @Test("The heard tail is measured in UTF-16 and in scalars, after the settled words")
    func ranges() {
        let composition = DictationInsertion(before: "Café", after: "!").compose(settled: "is open", heard: "now 🎉")
        #expect(composition.text == "Café is open now 🎉!")
        #expect(composition.lead == "Café ")
        #expect(composition.settled == "is open ")
        #expect(composition.heard == "now 🎉")
        #expect(composition.heardUTF16 == NSRange(location: 13, length: 6))
        #expect(composition.heardScalars == 13..<18)
        #expect(composition.caretUTF16 == 19)
        #expect(composition.takeUTF16 == NSRange(location: 5, length: 14))
    }

    @Test("Nothing heard leaves the box exactly as it was")
    func empty() {
        let insertion = DictationInsertion(before: "keep", after: " this")
        #expect(insertion.compose(settled: "", heard: "").text == "keep this")
        #expect(insertion.original == "keep this")
    }

    @Test("Two runs of words join with one space, and punctuation hugs the word before")
    func joining() {
        #expect(DictationText.join("one", "two") == "one two")
        #expect(DictationText.join("one ", "two") == "one two")
        #expect(DictationText.join("one", ". Two") == "one. Two")
        #expect(DictationText.join("", "two") == "two")
        #expect(DictationText.wordCount("a  b\nc") == 3)
    }
}

@Suite("Dictation: one control, two hands")
struct DictationPressTests {
    @Test("A tap opens the microphone hands-free and leaves it open; the next press stops it")
    func tap() {
        var press = DictationPress()
        #expect(press.down(at: 0, listening: false) == .open)
        #expect(press.tick(at: 0.1) == .none)
        #expect(press.up(at: 0.1) == .none)
        #expect(press.tick(at: 0.4) == .none)
        #expect(press.down(at: 2, listening: true) == .stop)
        #expect(press.tick(at: 2.5) == .none)
        #expect(press.up(at: 2.6) == .none)
    }

    @Test("A press still down at the threshold engages its hold once, and letting go ends the take")
    func hold() {
        var press = DictationPress()
        #expect(press.down(at: 0, listening: false) == .open)
        #expect(!press.isHeld(at: 0.2))
        #expect(press.tick(at: 0.2) == .none)
        #expect(!press.isEngaged)
        #expect(press.tick(at: 0.29) == .becomeHeld)
        #expect(press.isEngaged)
        #expect(press.tick(at: 0.5) == .none)
        #expect(press.isHeld(at: 0.5))
        #expect(press.up(at: 1.5) == .stop)
        #expect(!press.isEngaged)
    }

    @Test("A press taken away ends the way a lifted one would: a tap's take stays, a hold's ends")
    func abandon() {
        var tap = DictationPress()
        #expect(tap.down(at: 0, listening: false) == .open)
        #expect(tap.abandon(at: 0.1) == .none)
        var hold = DictationPress()
        #expect(hold.down(at: 0, listening: false) == .open)
        #expect(hold.tick(at: 0.3) == .becomeHeld)
        #expect(hold.abandon(at: 0.5) == .stop)
        #expect(!hold.isDown)
    }

    @Test("What the hand did shows before the session says it back")
    func pressedOverlay() {
        let open = DictationSnapshot(phase: .listening, mode: .handsFree)
        #expect(open.pressed(engaged: true, arm: nil).mode == .held)
        #expect(open.pressed(engaged: false, arm: .cancel).arm == .cancel)
        #expect(open.pressed(engaged: false, arm: .cancel).mode == .held)
        #expect(open.pressed(engaged: false, arm: nil) == open)
        let ended = DictationSnapshot(phase: .settling, mode: .handsFree)
        #expect(ended.pressed(engaged: true, arm: .send) == ended)
    }

    @Test("A hold that engages while the engine wakes already shows as held, and a chord hold is told how a key ends it")
    func wakingHold() {
        let waking = DictationSnapshot(phase: .waking, mode: .handsFree).pressed(engaged: true, arm: nil)
        #expect(DictationFace.read(readiness: .ready, snapshot: waking) == .listening(.held, .none))
        let held = DictationSnapshot(phase: .listening, mode: .held)
        let byKey = DictationReading.hint(
            face: .listening(.held, .none), snapshot: held, now: 0, surface: .pointer, chord: nil, heldByKey: true)
        #expect(byKey?.text == "Release to keep · esc cancels")
        let byPointer = DictationReading.hint(
            face: .listening(.held, .none), snapshot: held, now: 0, surface: .pointer, chord: nil)
        #expect(byPointer?.text == "Release to keep · drag left to cancel")
        let byTouch = DictationReading.hint(face: .listening(.held, .none), snapshot: held, now: 0, surface: .touch, chord: nil)
        #expect(byTouch?.text == "Release to keep · ‹ slide to cancel")
    }

    @Test("A hold whose tick came late still ends its take on release")
    func lateTick() {
        var press = DictationPress()
        #expect(press.down(at: 0, listening: false) == .open)
        #expect(press.up(at: 0.4) == .stop)
    }

    @Test("Auto-repeat is a press already down, and a lost press never leaves the microphone open")
    func repeatsAndAbandon() {
        var press = DictationPress()
        #expect(press.down(at: 0, listening: false) == .open)
        #expect(press.down(at: 0.05, listening: true) == .none)
        #expect(press.abandon(at: 0.4) == .stop)
        #expect(press.abandon(at: 0.5) == .none)
        #expect(!press.isDown)
    }

    @Test("Sliding away arms a cancel and reaching Send arms a send")
    func slide() {
        let distance = DictationSlide.touchCancelDistance
        #expect(DictationSlide.arm(travelled: -10, overSend: false, cancelDistance: distance) == .none)
        #expect(DictationSlide.arm(travelled: -72, overSend: false, cancelDistance: distance) == .cancel)
        #expect(DictationSlide.arm(travelled: 30, overSend: true, cancelDistance: distance) == .send)
    }
}

@Suite("Dictation: the chat's own words")
struct DictationShaperTests {
    private let shaper = DictationShaper(
        DictationVocabulary(
            terms: ["ComposerView.swift", "ComposerView", "snake_case_name", "TailscodeCore", "v2.0.1", "button"],
            commands: ["compact", "goal"]))

    @Test("A spoken run snaps to the file the chat knows")
    func files() {
        #expect(shaper.shape("Rename composer view dot swift now", atStart: false) == "Rename ComposerView.swift now")
        #expect(shaper.shape("Open Composer View.swift.", atStart: false) == "Open ComposerView.swift.")
        #expect(shaper.shape("in composer view, please", atStart: false) == "in ComposerView, please")
        #expect(shaper.shape("the tailscode core package", atStart: false) == "the TailscodeCore package")
        #expect(shaper.shape("rename snake underscore case underscore name", atStart: false) == "rename snake_case_name")
    }

    @Test("Plain words are left alone, and a miss leaves the words as heard")
    func misses() {
        #expect(shaper.shape("press the button", atStart: false) == "press the button")
        #expect(shaper.shape("composer and view", atStart: false) == "composer and view")
        #expect(shaper.shape("", atStart: true) == "")
    }

    @Test("Slash and a known command at the start of the box become the command")
    func commands() {
        #expect(shaper.shape("Slash compact", atStart: true) == "/compact")
        #expect(shaper.shape("slash goal ship the release", atStart: true) == "/goal ship the release")
        #expect(shaper.shape("slash compact", atStart: false) == "slash compact")
        #expect(shaper.shape("slash deploy", atStart: true) == "slash deploy")
    }
}

@Suite("Dictation: vocabulary from the transcript's tail")
struct DictationVocabularyTests {
    private func message(_ parts: [MessagePart.Kind], role: MessageRole = .assistant) -> ChatMessage {
        ChatMessage(
            id: UUID().uuidString, role: role, agentType: .claudeCode,
            parts: parts.enumerated().map { MessagePart(id: "p\($0.offset)", kind: $0.element) }, createdAt: Date())
    }

    @Test("Files the agent touched, code words and the project are read, newest first")
    func reads() {
        let read = ToolCall(
            id: "1", name: "Read", status: .completed,
            input: .object(["file_path": .string("/repo/Tailscode/Chat/ComposerView.swift")]))
        let edit = ToolCall(
            id: "2", name: "Edit", status: .completed,
            input: .object(["file_path": .string("/repo/TailscodeCore/DictationShaper.swift")]))
        let messages = [
            message([.tool(read), .text("The PromptEditor holds the caret.")]),
            message([.text("Look at snake_case_value and the README.")], role: .user),
            message([.tool(edit)]),
        ]
        let vocabulary = DictationVocabulary.read(
            messages: messages, project: "Tailscode", branch: "master", commands: ["compact"], models: ["Opus 5.5"])
        #expect(vocabulary.terms.first == "Tailscode")
        #expect(vocabulary.terms.contains("DictationShaper.swift"))
        #expect(vocabulary.terms.contains("ComposerView"))
        #expect(vocabulary.terms.contains("PromptEditor"))
        #expect(vocabulary.terms.contains("snake_case_value"))
        #expect(!vocabulary.terms.contains("README"))
        #expect(vocabulary.terms.firstIndex(of: "DictationShaper.swift")! < vocabulary.terms.firstIndex(of: "ComposerView.swift")!)
        #expect(vocabulary.commands == ["compact"])
        #expect(vocabulary.phrases.contains("ComposerView"))
        #expect(!vocabulary.phrases.contains("ComposerView.swift"))
    }

    @Test("A quick ask knows what is copied, its machine's commands and its model, with no transcript")
    func notes() {
        let vocabulary = DictationVocabulary.read(
            messages: [], commands: ["review"], models: ["qwen3-coder:30b"],
            notes: ["error: cannot find 'MacDictationHost' in scope at QuickAskPanel.swift:12"])
        #expect(vocabulary.terms.contains("MacDictationHost"))
        #expect(vocabulary.terms.contains("QuickAskPanel.swift"))
        #expect(vocabulary.terms.contains("qwen3-coder:30b"))
        #expect(vocabulary.commands == ["review"])
        #expect(DictationVocabulary.read(messages: [], notes: [String(repeating: "Word ", count: 5_000) + "LateName"])
            .terms.contains("LateName") == false)
    }

    @Test("Only the tail is read, and Apple's engine gets at most a hundred phrases")
    func bounded() {
        let messages = (0..<200).map { index in message([.text("Symbol\(index)Name here")]) }
        let vocabulary = DictationVocabulary.read(messages: messages)
        #expect(vocabulary.terms.contains("Symbol199Name"))
        #expect(!vocabulary.terms.contains("Symbol100Name"))
        let many = DictationVocabulary(terms: (0..<250).map { "Term\($0)Word" })
        #expect(many.phrases.count == DictationVocabulary.phraseLimit)
    }

    @Test("Code-shaped words are told from prose")
    func shapes() {
        #expect(DictationVocabulary.isCodeShaped("ComposerView"))
        #expect(DictationVocabulary.isCodeShaped("snake_case"))
        #expect(DictationVocabulary.isCodeShaped("main.swift"))
        #expect(DictationVocabulary.isCodeShaped("gpt4o"))
        #expect(!DictationVocabulary.isCodeShaped("Hello"))
        #expect(!DictationVocabulary.isCodeShaped("e.g"))
        #expect(!DictationVocabulary.isCodeShaped("https://x.com"))
    }
}

@Suite("Dictation: a take")
struct DictationSessionTests {
    private func session(
        _ recognizer: any DictationRecognizer = DictationDemoRecognizer(wordDelay: 0.01),
        capture: any VoiceAudioCapture = DictationDemoCapture(), atStart: Bool = false
    ) -> DictationSession {
        DictationSession(
            capture: capture, recognizer: recognizer, language: "en-US", vocabulary: DictationDemoRecognizer.vocabulary,
            atStartOfBox: atStart)
    }

    @Test("A take listens, settles and keeps its words, snapped to the chat's terms")
    func keeps() async {
        let take = session()
        await take.open(mode: .handsFree)
        #expect(await eventually { await take.current().phase == .listening })
        #expect(await eventually { await take.current().words.contains("ComposerView.swift so the hold") })
        let result = await take.finish()
        #expect(result.text.contains("ComposerView.swift"))
        guard case .kept(let words) = result.end else {
            Issue.record("expected kept, got \(result.end)")
            return
        }
        #expect(words > 5)
        #expect(await take.current().phase == .idle)
    }

    @Test("A cancelled take leaves nothing behind")
    func cancels() async {
        let take = session()
        await take.open(mode: .held)
        #expect(await eventually { await take.current().wordCount > 2 })
        await take.setArm(.cancel)
        #expect(await take.current().arm == .cancel)
        let result = await take.cancel()
        #expect(result == DictationTake(text: "", end: .discarded))
    }

    @Test("A hands-free take arms nothing until its hold engages")
    func armsOnlyWhenHeld() async {
        let take = session()
        await take.open(mode: .handsFree)
        await take.setArm(.cancel)
        #expect(await take.current().arm == .none)
        await take.setMode(.held)
        #expect(await take.current().mode == .held)
        await take.setArm(.cancel)
        #expect(await take.current().arm == .cancel)
        _ = await take.cancel()
    }

    @Test("A take with no words ends as nothing heard")
    func silence() async {
        let take = session(DictationDemoRecognizer(script: "", wordDelay: 0.01))
        await take.open(mode: .handsFree)
        let result = await take.finish()
        #expect(result.end == .nothingHeard)
    }

    @Test("Audio heard before the engine wakes is handed over, not dropped")
    func buffers() async {
        let engine = SlowRecognizer(wake: 0.3)
        let take = session(engine)
        await take.open(mode: .held)
        try? await Task.sleep(nanoseconds: 150_000_000)
        let result = await take.finish()
        #expect(engine.acceptedBeforeEnd >= 1)
        #expect(result.text == "heard you")
    }

    @Test("Send goes with the words shown and does not wait for a slow engine's last pass")
    func sendsWithoutWaiting() async {
        let engine = StallingRecognizer(stall: 120)
        let take = session(engine)
        await take.open(mode: .handsFree)
        #expect(await eventually { await take.current().words == "almost there" })
        let started = ContinuousClock.now
        let result = await take.finish(sending: true)
        let waited = ContinuousClock.now - started
        #expect(result == DictationTake(text: "almost there", end: .sent(words: 2)))
        #expect(waited < .seconds(60), "the engine stalls two minutes; a send that waited for it would too")
        #expect(engine.wasAborted)
    }

    @Test("Keeping a take still waits for the engine's last words")
    func keepsWaitForLastWords() async {
        let take = session(StallingRecognizer(stall: 0.3))
        await take.open(mode: .handsFree)
        #expect(await eventually { await take.current().words == "almost there" })
        let result = await take.finish()
        #expect(result == DictationTake(text: "almost there now", end: .kept(words: 3)))
    }

    @Test("A microphone that says no ends the take as can't hear you")
    func denied() async {
        let take = session(capture: RefusingCapture())
        await take.open(mode: .handsFree)
        #expect(await take.current().ended == .problem(.microphoneDenied))
        #expect(await take.current().phase == .idle)
    }

    @Test("A microphone taken mid-take keeps the words heard so far")
    func taken() async {
        let capture = DictationDemoCapture()
        let take = session(capture: capture)
        await take.open(mode: .handsFree)
        #expect(await eventually { await take.current().wordCount > 3 })
        await capture.stop()
        #expect(await eventually { await take.current().ended == .problem(.taken) })
        #expect(await take.current().settled.split(separator: " ").count > 3)
    }

    @Test("The face reads the take first and the engine second")
    func faces() {
        var listening = DictationSnapshot(phase: .listening, mode: .held, arm: .cancel)
        #expect(DictationFace.read(readiness: .ready, snapshot: listening) == .listening(.held, .cancel))
        #expect(DictationFace.read(readiness: .ready, snapshot: listening).tone == .danger)
        listening.phase = .idle
        #expect(DictationFace.read(readiness: .needsDownload(bytes: 10), snapshot: listening) == .needsModel)
        #expect(DictationFace.read(readiness: .downloading(0.3), snapshot: listening) == .preparing(0.3))
        #expect(DictationFace.read(readiness: .unavailable(.microphoneDenied), snapshot: listening).symbol == "mic.slash")
        #expect(DictationFace.read(readiness: .ready, snapshot: listening, available: false) == .hidden)
        #expect(DictationFace.ready.isTakeable && !DictationFace.needsModel.isTakeable)
        #expect(!DictationFace.blocked(.microphoneDenied).isTakeable && !DictationFace.preparing(0.4).isTakeable)
        #expect(DictationBars.heights(level: 0, time: 1).allSatisfy { $0 == DictationBars.floor })
        #expect(DictationBars.heights(level: 1, time: 1, reduceMotion: true)[2] == 1)
    }

    @Test("The hint says what is true, with the right verb for the surface")
    func hints() {
        let open = DictationSnapshot(phase: .listening, mode: .handsFree, startedAt: 0)
        let face = DictationFace.listening(.handsFree, .none)
        #expect(DictationReading.hint(face: face, snapshot: open, now: 7.4, surface: .touch, chord: nil)?.timer == "0:07")
        #expect(DictationReading.hint(face: face, snapshot: open, now: 7, surface: .touch, chord: nil)?.text == "Tap to stop")
        #expect(DictationReading.hint(face: face, snapshot: open, now: 7, surface: .pointer, chord: "⌃⇧D")?.text.contains("⌃⇧D") == true)
        let discarded = DictationSnapshot(ended: .discarded)
        #expect(DictationReading.hint(face: .ready, snapshot: discarded, now: 0, surface: .touch, chord: nil)?.offersUndo == true)
        #expect(DictationReading.hint(face: .ready, snapshot: DictationSnapshot(ended: .kept(words: 3)), now: 0, surface: .touch, chord: nil) == nil)
        #expect(DictationReading.announce(.kept(words: 1)) == "Added 1 word")
    }

    @Test("The dictation cues are felt and fall back to a canned impact")
    func haptics() {
        for cue in [HapticCue.listen, .hold, .listenEnd] {
            #expect(!HapticRecipe.beats(for: cue).isEmpty)
            #expect(HapticFallback.of(cue, strength: 1) != nil)
            #expect(HapticCue.Group.everyday.cues.contains(cue))
        }
        #expect(HapticRecipe.scaled(.listen, strength: 0.1).count == 1)
    }

    @Test("⌃⇧D dictates from the composer")
    func chord() {
        let definition = ShortcutRegistry.definition("composer.dictate")
        #expect(definition?.action == .dictate)
        #expect(definition?.defaults == ["ctrl+shift+d"])
    }
}

private final class SlowRecognizer: DictationRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private let wake: TimeInterval
    private var accepted = 0
    private var continuation: AsyncThrowingStream<DictationHeard, Error>.Continuation?

    init(wake: TimeInterval) {
        self.wake = wake
    }

    var acceptedBeforeEnd: Int { lock.withLock { accepted } }

    func language(for choice: String?, hint: String?) async -> String? { "en-US" }
    func readiness(language: String) async -> DictationReadiness { .ready }
    func prepare(language: String) -> AsyncThrowingStream<Double?, Error> { AsyncThrowingStream { $0.finish() } }
    func languages() async -> [String] { ["en-US"] }

    func begin(language: String, vocabulary: [String]) async throws -> AsyncThrowingStream<DictationHeard, Error> {
        try await Task.sleep(nanoseconds: UInt64(wake * 1_000_000_000))
        let (stream, continuation) = AsyncThrowingStream<DictationHeard, Error>.makeStream()
        lock.withLock { self.continuation = continuation }
        return stream
    }

    func accept(_ pcm: Data) async {
        lock.withLock { accepted += 1 }
    }

    func end() async {
        lock.withLock {
            if accepted > 0 { continuation?.yield(.final("heard you")) }
            continuation?.finish()
        }
    }

    func abort() async {
        lock.withLock { continuation?.finish() }
    }
}

private final class StallingRecognizer: DictationRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private let stall: TimeInterval
    private var heard = false
    private var aborted = false
    private var continuation: AsyncThrowingStream<DictationHeard, Error>.Continuation?

    init(stall: TimeInterval = 5) {
        self.stall = stall
    }

    var wasAborted: Bool { lock.withLock { aborted } }

    func language(for choice: String?, hint: String?) async -> String? { "en-US" }
    func readiness(language: String) async -> DictationReadiness { .ready }
    func prepare(language: String) -> AsyncThrowingStream<Double?, Error> { AsyncThrowingStream { $0.finish() } }
    func languages() async -> [String] { ["en-US"] }

    func begin(language: String, vocabulary: [String]) async throws -> AsyncThrowingStream<DictationHeard, Error> {
        let (stream, continuation) = AsyncThrowingStream<DictationHeard, Error>.makeStream()
        lock.withLock { self.continuation = continuation }
        return stream
    }

    func accept(_ pcm: Data) async {
        lock.withLock {
            guard !heard else { return }
            heard = true
            continuation?.yield(.volatile("almost there"))
        }
    }

    func end() async {
        let deadline = ContinuousClock.now + .seconds(stall)
        while ContinuousClock.now < deadline, !wasAborted {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        lock.withLock {
            guard !aborted else { return }
            continuation?.yield(.final("almost there now"))
            continuation?.finish()
        }
    }

    func abort() async {
        lock.withLock {
            aborted = true
            continuation?.finish()
        }
    }
}

private final class RefusingCapture: VoiceAudioCapture, @unchecked Sendable {
    var level: Double { 0 }
    func start() async throws -> AsyncStream<Data> { throw VoiceAudioError.microphoneDenied }
    func stop() async {}
}

@Suite("Dictation: a server for the second pass")
struct DictationServerTests {
    @Test("An address is a base URL, with a scheme and no /v1 tail")
    func addresses() {
        #expect(DictationServer.normalise("arch:8080") == "http://arch:8080")
        #expect(DictationServer.normalise("  http://arch:8080/  ") == "http://arch:8080")
        #expect(DictationServer.normalise("https://arch/v1/") == "https://arch")
        #expect(DictationServer.normalise("https://arch/v1/audio") == "https://arch/v1/audio")
        #expect(DictationServer.normalise("not a host") == nil)
        #expect(DictationServer.normalise("ftp://arch") == nil)
        #expect(DictationServer.normalise("") == nil)
    }

    @Test("The probe is a spoken WAV, not an empty request")
    func probeClip() {
        #expect(DictationProbeClip.wav.count == 42_490)
        #expect(String(data: DictationProbeClip.wav.prefix(4), encoding: .ascii) == "RIFF")
        let rate = DictationProbeClip.wav[24..<28].reversed().reduce(0) { $0 << 8 | Int($1) }
        #expect(rate == 16_000)
    }

    @Test("A take becomes a WAV a server reads")
    func wav() {
        let pcm = Data(repeating: 7, count: 48_000)
        let wav = DictationWAV.pcm16(pcm)
        #expect(wav.count == pcm.count + 44)
        #expect(String(data: wav.prefix(4), encoding: .ascii) == "RIFF")
        #expect(String(data: wav[8..<12], encoding: .ascii) == "WAVE")
        #expect(wav.suffix(pcm.count) == pcm)
        let rate = wav[24..<28].reversed().reduce(0) { $0 << 8 | Int($1) }
        #expect(rate == 24_000)
    }

    @Test("The multipart body carries the model, the hint and the audio")
    func body() {
        let wav = Data("RIFF".utf8)
        let body = DictationServerClient.body(
            boundary: "edge", wav: wav, model: "nemotron", vocabulary: ["ComposerView.swift"], language: "en-US")
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("name=\"model\"\r\n\r\nnemotron"))
        #expect(text.contains("name=\"prompt\"\r\n\r\nComposerView.swift"))
        #expect(text.contains("filename=\"take.wav\""))
        #expect(text.contains("--edge--\r\n"))
    }

    @Test("The OpenAI and local shapes both read")
    func transcripts() {
        #expect(DictationServerClient.text(in: Data(#"{"text":" hello "}"#.utf8)) == "hello")
        #expect(DictationServerClient.text(in: Data(#"{"transcription":"hi"}"#.utf8)) == "hi")
        #expect(DictationServerClient.text(in: Data(#"{"words":[]}"#.utf8)) == nil)
        #expect(
            DictationServerClient.models(in: Data(#"{"data":[{"id":"a"},{"id":"b"}]}"#.utf8))
                == ["a", "b"])
        #expect(
            DictationServerClient.models(in: Data(#"{"models":[{"name":"c"}]}"#.utf8)) == ["c"])
    }

    @Test("The choice survives a round trip and an unreadable one is this device")
    func preferences() throws {
        let server = DictationServer(address: "arch:8080", model: "nemotron", name: "Nemotron")
        let data = try JSONEncoder().encode(DictationEars.server(server))
        #expect(try JSONDecoder().decode(DictationEars.self, from: data) == .server(server))
        #expect(
            try JSONDecoder().decode(DictationEars.self, from: Data(#"{"device":{}}"#.utf8))
                == .device)
    }
}

@Suite("Dictation: the second pass replaces the first")
struct DictationEarsTests {
    @Test("The server's reading replaces the engine's when it answers in time")
    func revises() async throws {
        let ears = DictationEarsRecognizer(
            live: ScriptedLiveRecognizer(), remote: ScriptedRemote(text: "server words", delay: 0.01),
            budget: 0.3)
        let stream = try await ears.begin(language: "en-US", vocabulary: ["ComposerView.swift"])
        let collector = Task { () -> [DictationHeard] in
            var out: [DictationHeard] = []
            for try await one in stream { out.append(one) }
            return out
        }
        await ears.accept(Data(repeating: 0, count: 9_600))
        await ears.end()
        #expect(try await collector.value == [.final("local words"), .revision("server words")])
    }

    @Test("A server that is too slow changes nothing")
    func timesOut() async throws {
        let ears = DictationEarsRecognizer(
            live: ScriptedLiveRecognizer(), remote: ScriptedRemote(text: "server words", delay: 2),
            budget: 0.05)
        let stream = try await ears.begin(language: "en-US", vocabulary: [])
        let collector = Task { () -> [DictationHeard] in
            var out: [DictationHeard] = []
            for try await one in stream { out.append(one) }
            return out
        }
        await ears.accept(Data(repeating: 0, count: 9_600))
        await ears.end()
        #expect(try await collector.value == [.final("local words")])
    }

    @Test("A server that fails changes nothing either")
    func fails() async throws {
        let ears = DictationEarsRecognizer(
            live: ScriptedLiveRecognizer(), remote: ScriptedRemote(text: nil, delay: 0.01), budget: 0.3)
        let stream = try await ears.begin(language: "en-US", vocabulary: [])
        let collector = Task { () -> [DictationHeard] in
            var out: [DictationHeard] = []
            for try await one in stream { out.append(one) }
            return out
        }
        await ears.accept(Data(repeating: 0, count: 9_600))
        await ears.end()
        #expect(try await collector.value == [.final("local words")])
    }

    @Test("Aborting ends the take without waiting for the server")
    func aborts() async throws {
        let remote = ScriptedRemote(text: "late", delay: 3_600)
        let ears = DictationEarsRecognizer(
            live: ScriptedLiveRecognizer(), remote: remote, budget: 3_600)
        let stream = try await ears.begin(language: "en-US", vocabulary: [])
        let collector = Task { () -> [DictationHeard] in
            var out: [DictationHeard] = []
            for try await one in stream { out.append(one) }
            return out
        }
        await ears.accept(Data(repeating: 0, count: 9_600))
        let ending = Task(priority: .userInitiated) { await ears.end() }
        _ = await waitUntil { remote.started }
        #expect(remote.started)
        await ears.abort()
        await ending.value
        #expect(try await collector.value == [.final("local words")])
    }

    @Test("A take that ends with the server's words keeps them through the session")
    func session() async {
        let take = DictationSession(
            capture: DictationDemoCapture(), recognizer: RevisionRecognizer(), language: "en-US",
            vocabulary: .empty, atStartOfBox: false)
        await take.open(mode: .handsFree)
        let result = await take.finish()
        #expect(result.text == "server words")
    }
}

private final class ScriptedLiveRecognizer: DictationRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<DictationHeard, Error>.Continuation?
    private var aborted = false

    func language(for choice: String?, hint: String?) async -> String? { "en-US" }
    func readiness(language: String) async -> DictationReadiness { .ready }
    func prepare(language: String) -> AsyncThrowingStream<Double?, Error> {
        AsyncThrowingStream { $0.finish() }
    }
    func languages() async -> [String] { ["en-US"] }

    func begin(language: String, vocabulary: [String]) async throws
        -> AsyncThrowingStream<DictationHeard, Error>
    {
        let (stream, continuation) = AsyncThrowingStream<DictationHeard, Error>.makeStream()
        lock.withLock { self.continuation = continuation }
        return stream
    }

    func accept(_ pcm: Data) async {}

    func end() async {
        lock.withLock {
            guard !aborted else { return }
            continuation?.yield(.final("local words"))
            continuation?.finish()
        }
    }

    func abort() async {
        lock.withLock {
            aborted = true
            continuation?.finish()
        }
    }
}

private final class ScriptedRemote: DictationRemoteSettling, @unchecked Sendable {
    private let text: String?
    private let delay: TimeInterval
    private let lock = NSLock()
    private var didStart = false

    init(text: String?, delay: TimeInterval) {
        self.text = text
        self.delay = delay
    }

    var started: Bool { lock.withLock { didStart } }

    func settle(wav: Data, vocabulary: [String], language: String) async throws -> String {
        lock.withLock { didStart = true }
        try await Task.sleep(for: .seconds(delay))
        guard let text else { throw DictationServerError.noAnswer("no") }
        return text
    }
}

private final class RevisionRecognizer: DictationRecognizer, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: AsyncThrowingStream<DictationHeard, Error>.Continuation?

    func language(for choice: String?, hint: String?) async -> String? { "en-US" }
    func readiness(language: String) async -> DictationReadiness { .ready }
    func prepare(language: String) -> AsyncThrowingStream<Double?, Error> {
        AsyncThrowingStream { $0.finish() }
    }
    func languages() async -> [String] { ["en-US"] }

    func begin(language: String, vocabulary: [String]) async throws
        -> AsyncThrowingStream<DictationHeard, Error>
    {
        let (stream, continuation) = AsyncThrowingStream<DictationHeard, Error>.makeStream()
        lock.withLock { self.continuation = continuation }
        return stream
    }

    func accept(_ pcm: Data) async {}

    func end() async {
        lock.withLock {
            continuation?.yield(.volatile("local"))
            continuation?.yield(.final("local words"))
            continuation?.yield(.revision("server words"))
            continuation?.finish()
        }
    }

    func abort() async {
        lock.withLock { continuation?.finish() }
    }
}

@Suite("Dictation: the server on the wire", .serialized)
struct DictationServerWireTests {
    @Test("A probe reads the model the server lists and transcribes the spoken clip")
    func probes() async throws {
        StubTranscription.answer = { request in
            if request.url?.path.hasSuffix("/v1/models") == true {
                return (200, Data(#"{"data":[{"id":"nemotron"}]}"#.utf8))
            }
            return (200, Data(#"{"text":"dictation test"}"#.utf8))
        }
        let session = StubTranscription.session()
        let (server, answer) = try await DictationServerProbe.run("arch:8080", session: session)
        #expect(server.address == "http://arch:8080")
        #expect(server.model == "nemotron")
        #expect(server.name == "nemotron")
        #expect(answer.text == "dictation test")
        #expect(answer.milliseconds >= 0)
    }

    @Test("A server of many models is asked for the one that transcribes, in the take's language")
    func picksTheEars() async throws {
        let list = Data(
            #"{"data":[{"id":"flint"},{"id":"kokoro-tts"},{"id":"large-v3","name":"Whisper Large v3"}]}"#.utf8)
        #expect(DictationServerClient.hearingModel(in: list) == "large-v3")
        #expect(DictationServerClient.hearingModel(in: Data(#"{"data":[{"id":"nemotron"}]}"#.utf8)) == "nemotron")
        let body = DictationServerClient.body(
            boundary: "b", wav: Data(), model: "large-v3", vocabulary: [], language: "fi-FI")
        let text = String(decoding: body, as: UTF8.self)
        #expect(text.contains("name=\"language\"\r\n\r\nfi\r\n"))
    }

    @Test("Looking finds the model that hears, one in memory first, and never a voice or a chat model")
    func finds() {
        func candidate(_ model: String, _ running: Bool?, _ port: Int) -> YourModelCandidate {
            YourModelCandidate(address: "http://arch:\(port)", model: model, running: running, machine: "arch")
        }
        func server(_ port: Int, _ models: [YourModelCandidate]) -> YourModelServer {
            YourModelServer(address: "http://arch:\(port)", software: nil, machine: "arch", models: models)
        }
        let chat = server(1, [candidate("qwen3-4b", true, 1), candidate("whisper-large-v3", false, 1)])
        let warm = server(2, [candidate("parakeet-tdt", true, 2)])
        #expect(DictationEarsFinder.best([chat])?.model == "whisper-large-v3")
        #expect(DictationEarsFinder.best([chat, warm])?.model == "parakeet-tdt")
        #expect(DictationEarsFinder.best([server(3, [candidate("qwen-tts", true, 3)])]) == nil)
        #expect(!DictationEarsFinder.transcribes(["disaster-7b"]))
        #expect(DictationEarsFinder.transcribes(["nemo-asr"]))
    }

    @Test("A server is woken after a quiet while, not at every take")
    func wakes() {
        let awake = DictationServerAwake()
        let server = DictationServer(address: "arch:1", model: "w")
        let now = Date()
        #expect(!awake.isAwake(server, at: now))
        awake.note(server, at: now)
        #expect(awake.isAwake(server, at: now.addingTimeInterval(60)))
        #expect(!awake.isAwake(server, at: now.addingTimeInterval(300)))
    }

    @Test("A refusal is a refusal, not an empty transcript")
    func refuses() async {
        StubTranscription.answer = { _ in (401, Data()) }
        let session = StubTranscription.session()
        await #expect(throws: DictationServerError.rejected(401)) {
            _ = try await DictationServerProbe.run("arch:8080", session: session)
        }
    }
}

private final class StubTranscription: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answer: ((URLRequest) -> (Int, Data))?
    private static let lock = NSLock()

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubTranscription.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        let answer = Self.answer
        Self.lock.unlock()
        guard let answer, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let (code, data) = answer(request)
        let response = HTTPURLResponse(
            url: url, statusCode: code, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@Suite("Dictation: the voice as a ribbon")
struct DictationWaveTests {
    @Test("A ribbon with no voice yet is a dry floor, as wide as asked")
    func quiet() {
        let wave = DictationWave()
        let bars = wave.bars(count: 12)
        #expect(bars.count == 12)
        #expect(bars.allSatisfy { $0.height == DictationWave.floor && $0.caught })
        #expect(wave.glide(at: 5) == 0)
    }

    @Test("Each bar holds the loudest moment it covered, newest last")
    func peaks() {
        var wave = DictationWave()
        let pitch = DictationWave.pitch
        wave.feed(level: 0, words: 0, at: 0)
        wave.feed(level: 0.9, words: 0, at: pitch * 0.5)
        wave.feed(level: 0.1, words: 0, at: pitch * 0.9)
        wave.feed(level: 0, words: 0, at: pitch * 1.01)
        wave.feed(level: 0, words: 0, at: pitch * 2.01)
        let bars = wave.bars(count: 2)
        #expect(bars[0].height > 0.8)
        #expect(bars[1].height == DictationWave.floor)
    }

    @Test("A frame that arrives late closes every bar it skipped, and never more than the ribbon holds")
    func catchesUp() {
        var wave = DictationWave(capacity: 8)
        wave.feed(level: 0.5, words: 0, at: 0)
        wave.feed(level: 0.5, words: 0, at: 100)
        #expect(wave.bars(count: 8).allSatisfy { $0.height > DictationWave.floor })
        let glide = wave.glide(at: 100)
        #expect(glide >= 0 && glide < 1)
    }

    @Test("Bars heard before the last caught word dry; the bars after it stay lit")
    func caught() {
        var wave = DictationWave()
        let pitch = DictationWave.pitch
        for step in 0..<10 { wave.feed(level: 0.6, words: 0, at: Double(step) * pitch) }
        wave.feed(level: 0.6, words: 2, at: 10 * pitch)
        for step in 11..<15 { wave.feed(level: 0.6, words: 2, at: Double(step) * pitch) }
        let bars = wave.bars(count: 14)
        #expect(bars.prefix(10).allSatisfy { $0.caught })
        #expect(bars.suffix(3).allSatisfy { !$0.caught })
        wave.feed(level: 0, words: 3, at: 15 * pitch)
        #expect(wave.bars(count: 14).allSatisfy { $0.caught })
    }

    @Test("Read one by one, the bars are the ribbon's own, and the one being heard is as tall as what it has heard")
    func oneByOne() {
        var wave = DictationWave(capacity: 6)
        #expect(wave.origin == nil)
        #expect(wave.bar(0) == nil)
        let pitch = DictationWave.pitch
        for step in 0...10 { wave.feed(level: Double(step % 4) / 4, words: step / 5, at: 3 + Double(step) * 1.002 * pitch) }
        #expect(wave.newest == 10)
        let remembered = (4..<10).compactMap { wave.bar($0) }
        #expect(remembered == wave.bars(count: 6))
        #expect(wave.bar(3) == nil)
        #expect(wave.bar(11) == nil)
        let quiet = wave.bar(10)?.height ?? 0
        wave.feed(level: 1, words: 2, at: 3 + 10.5 * pitch)
        #expect((wave.bar(10)?.height ?? 0) > quiet)
        #expect(wave.bar(10)?.caught == true)
        #expect(wave.caughtThrough == 10)
    }

    @Test("Bar n opens n pitches after the first, whatever frame it was drawn on, until a stall longer than the ribbon")
    func keepsItsClock() {
        var wave = DictationWave(capacity: 6)
        let pitch = DictationWave.pitch
        wave.feed(level: 0.4, words: 0, at: 7)
        let start = wave.origin ?? 0
        #expect(abs(start - 7) < 1e-9)
        for step in 1..<40 { wave.feed(level: 0.4, words: 0, at: 7 + Double(step) * 0.0213) }
        #expect(abs((wave.origin ?? 0) - start) < 1e-9)
        let last = 7 + 39 * 0.0213
        #expect(wave.newest == Int((last - 7) / pitch))
        wave.feed(level: 0.4, words: 0, at: 60)
        #expect((wave.origin ?? 0) > start + 1)
        #expect(abs((wave.origin ?? 0) + Double(wave.newest) * pitch - 60) < 1e-9)
    }

    @Test("Only the words that teach a take's end step aside for the voice")
    func lessons() {
        func hint(_ face: DictationFace) -> DictationHint? {
            DictationReading.hint(
                face: face, snapshot: DictationSnapshot(phase: .listening, startedAt: 1), now: 4, surface: .touch, chord: nil)
        }
        #expect(hint(.waking)?.isLesson == true)
        #expect(hint(.listening(.handsFree, .none))?.isLesson == true)
        #expect(hint(.listening(.held, .none))?.isLesson == true)
        #expect(hint(.listening(.held, .cancel))?.isLesson == false)
        #expect(hint(.listening(.held, .send))?.isLesson == false)
        #expect(hint(.preparing(0.3))?.isLesson == false)
        for end in [DictationEnd.discarded, .nothingHeard, .problem(.taken), .problem(.timeUp)] {
            #expect(DictationReading.ending(end)?.isLesson == false)
        }
    }

    @Test("The time stands from the moment the microphone is asked, and never before or after a take")
    func timeKeepsItsPlace() {
        #expect(DictationReading.elapsed(DictationSnapshot(phase: .waking), 9) == "0:00")
        #expect(DictationReading.elapsed(DictationSnapshot(phase: .listening, startedAt: 4), 9.5) == "0:05")
        #expect(DictationReading.elapsed(.idle, 9) == nil)
    }

    @Test("Sinking takes every bar to the floor, and nothing stays lit")
    func sinking() {
        var wave = DictationWave()
        for step in 0..<6 { wave.feed(level: 1, words: 0, at: Double(step) * DictationWave.pitch) }
        let full = wave.bars(count: 4, sinking: 0)
        #expect(full.allSatisfy { $0.height > 0.8 })
        let half = wave.bars(count: 4, sinking: 0.5)
        #expect(zip(half, full).allSatisfy { $0.height < $1.height && $0.height > DictationWave.floor && $0.caught })
        #expect(wave.bars(count: 4, sinking: 1).allSatisfy { abs($0.height - DictationWave.floor) < 1e-9 })
    }

    @Test("Heights stay inside the box whatever the level, and a ribbon counts one bar past its width")
    func bounds() {
        for level in [-1, 0, 0.3, 1, 7, .nan, .infinity] as [Double] {
            for serial in 0..<20 {
                let height = DictationWave.height(level, serial: serial)
                #expect(height >= DictationWave.floor && height <= 1)
            }
        }
        #expect(DictationWave.count(width: 300, pitch: 6) == 51)
        #expect(DictationWave.count(width: 0, pitch: 6) == 0)
        #expect(DictationWave.count(width: .nan, pitch: 6) == 0)
    }
}

@Suite("Dictation: words that wait for the take to end")
struct DictationLandingTests {
    @Test("A key pressed mid-take lands after the take's words, where the take began")
    func typedOver() {
        let insertion = DictationInsertion(before: "Fix ", after: " now")
        let landed = insertion.land("the bug", in: "Fix x now")
        #expect(landed?.text == "Fix the bug x now")
        #expect(landed?.caretUTF16 == 11)
    }

    @Test("A box changed before the take's start gives up the place, and the caller uses the caret")
    func changedBefore() {
        let insertion = DictationInsertion(before: "Fix ", after: "")
        #expect(insertion.land("the bug", in: "Fox ") == nil)
    }

    @Test("A box left alone gets the words exactly as a finished take would")
    func untouched() {
        let insertion = DictationInsertion(before: "", after: "")
        #expect(insertion.land("rename it", in: "")?.text == insertion.compose(settled: "rename it", heard: "").text)
    }

    @Test("Words show live only when the person asks for them")
    func defaultsToClean() {
        let key = DictationPreferences.liveWordsKey
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(DictationPreferences.showsWordsLive == false)
        DictationPreferences.showsWordsLive = true
        #expect(DictationPreferences.showsWordsLive == true)
    }
}
