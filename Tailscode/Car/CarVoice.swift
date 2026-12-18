import AVFoundation
import MidgarCore
import TailscodeCore
import UIKit

/// Car mode's mouth: one line at a time in the system's best voice for the app's language, each led by its earcon, over
/// music that dips and a podcast that pauses. The audio session is the one navigation prompts use and is held only
/// while a line is being said, so the car's own audio comes straight back between lines.
@MainActor
final class CarVoice: NSObject, AVSpeechSynthesizerDelegate {
    enum Earcon {
        case needsYou
        case done
        case failed
        case none
    }

    struct Line: Equatable {
        let text: String
        let earcon: Earcon
        let urgent: Bool
    }

    private let synthesizer = AVSpeechSynthesizer()
    private var queue: [Line] = []
    private var speaking: Line?
    private(set) var lastSaid: String?
    private var chime: AVAudioPlayer?
    private var sessionActive = false
    private var muted: Bool
    private lazy var voice: AVSpeechSynthesisVoice? = Self.bestVoice()
    var onIdle: (() -> Void)?

    init(muted: Bool = false) {
        self.muted = muted
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }

    var isSpeaking: Bool { speaking != nil || !queue.isEmpty }

    /// Queues a line. An urgent one goes ahead of everything not yet begun.
    func say(_ text: String, earcon: Earcon = .none, urgent: Bool = false) {
        let line = Line(text: text, earcon: earcon, urgent: urgent)
        MidgarLog.info("car says: \(text)", category: .ui)
        UIAccessibility.post(notification: .announcement, argument: text)
        if urgent, let index = queue.firstIndex(where: { !$0.urgent }) {
            queue.insert(line, at: index)
        } else {
            queue.append(line)
        }
        next()
    }

    func again() {
        guard let lastSaid else { return }
        say(lastSaid)
    }

    /// Stops the line being said and everything waiting.
    func hush() {
        queue.removeAll()
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
        speaking = nil
        release()
    }

    private func next() {
        guard speaking == nil, !queue.isEmpty else { return }
        let line = queue.removeFirst()
        speaking = line
        lastSaid = line.text
        guard !muted else {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(200 + line.text.count * 8))
                self?.finished()
            }
            return
        }
        hold()
        playEarcon(line.earcon)
        let utterance = AVSpeechUtterance(string: line.text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        utterance.preUtteranceDelay = line.earcon == .none ? 0 : 0.42
        utterance.postUtteranceDelay = 0.12
        synthesizer.speak(utterance)
    }

    private func finished() {
        speaking = nil
        if queue.isEmpty {
            release()
            onIdle?()
        } else {
            next()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.finished() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, self.speaking != nil else { return }
            self.finished()
        }
    }

    /// The session navigation prompts use: music ducks, spoken audio such as a podcast pauses and resumes after.
    private func hold() {
        guard !sessionActive else { return }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try session.setActive(true)
            sessionActive = true
        } catch {
            MidgarLog.error("car voice session refused: \(error)", category: .ui)
        }
    }

    private func release() {
        guard sessionActive else { return }
        sessionActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Lets go of the session before the microphone takes it, so the take starts from a session nobody holds.
    func yieldForListening() {
        hush()
    }

    private func playEarcon(_ earcon: Earcon) {
        let pcm: Data
        switch earcon {
        case .needsYou: pcm = VoiceChime.attention()
        case .done: pcm = VoiceChime.finished()
        case .failed: pcm = VoiceChime.attention() + VoiceChime.attention()
        case .none: return
        }
        chime = try? AVAudioPlayer(data: Self.wave(pcm))
        chime?.volume = 0.9
        chime?.play()
    }

    /// PCM16 mono at the chimes' rate, wrapped as a WAV file the system player reads.
    private static func wave(_ pcm: Data) -> Data {
        let rate = UInt32(VoicePCM.sampleRate)
        var header = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { header.append(contentsOf: $0) }
        }
        header.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + pcm.count))
        header.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(rate)
        append(rate * 2)
        append(UInt16(2))
        append(UInt16(16))
        header.append(contentsOf: Array("data".utf8))
        append(UInt32(pcm.count))
        return header + pcm
    }

    /// The richest installed voice for the app's language: premium, then enhanced, then the default.
    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let language = Bundle.main.preferredLocalizations.first ?? Locale.current.identifier
        let code = AVSpeechSynthesisVoice.currentLanguageCode()
        let wanted = code.hasPrefix(String(language.prefix(2))) ? code : language
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language == wanted || $0.language.hasPrefix(String(wanted.prefix(2)))
        }
        let ranked = candidates.sorted { lhs, rhs in
            if lhs.quality != rhs.quality { return lhs.quality.rawValue > rhs.quality.rawValue }
            return lhs.language == wanted && rhs.language != wanted
        }
        return ranked.first { !$0.voiceTraits.contains(.isNoveltyVoice) } ?? AVSpeechSynthesisVoice(language: wanted)
    }
}
