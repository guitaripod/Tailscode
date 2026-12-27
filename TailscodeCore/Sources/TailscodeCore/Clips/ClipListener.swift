import CodingAgentKit
import Foundation

/// Where in a recording somebody speaks: stretches of sound between silences, none longer than an
/// engine settles well, so that each is heard by itself and its words have a time.
public enum SpeechStretches {
    public static let rate = 24_000
    static let window = 480
    static let silence = 0.55
    static let longest = 14.0
    static let shortest = 0.25

    /// The stretches of 16-bit mono sound at 24 kHz, as sample ranges.
    public static func find(in samples: [Int16]) -> [Range<Int>] {
        let loudness = stride(from: 0, to: samples.count, by: window).map { start -> Double in
            let end = min(start + window, samples.count)
            let sum = samples[start..<end].reduce(0.0) { $0 + Double($1) * Double($1) }
            return (sum / Double(end - start)).squareRoot()
        }
        guard let peak = loudness.max(), peak > 250 else { return [] }
        let quiet = loudness.sorted()[loudness.count / 5]
        let floor = max(120, min(peak * 0.12, max(quiet * 2.2, 120)))
        let gap = Int(silence * Double(rate) / Double(window))
        let cap = Int(longest * Double(rate) / Double(window))
        var stretches: [Range<Int>] = []
        var start: Int?
        var last = 0
        for (index, level) in loudness.enumerated() {
            if level > floor {
                if start == nil { start = index }
                last = index
            }
            guard let began = start, index - last >= gap || index - began >= cap else { continue }
            stretches.append(began..<(last + 1))
            start = nil
        }
        if let start { stretches.append(start..<(last + 1)) }
        let pad = 5
        return stretches.compactMap { stretch in
            guard Double(stretch.count * window) / Double(rate) >= shortest else { return nil }
            let from = max(0, stretch.lowerBound - pad) * window
            return from..<min(samples.count, (stretch.upperBound + pad) * window)
        }
    }
}

/// Hears what is said in a video with the engine this device dictates with, and only where that
/// engine is already installed: a clip never starts a download, and nothing of it leaves the device
/// to be heard.
public struct ClipListener: ClipHearing {
    /// The most of a recording that is listened to.
    public static let longest: TimeInterval = 900

    private let recognizer: @Sendable () -> (any DictationRecognizer)?
    private let language: @Sendable () -> String?
    private let sound: @Sendable (URL, TimeInterval) async -> [Int16]

    /// `sound` answers a file's first stretch of sound as 16-bit mono at 24 kHz, empty for a video
    /// without any.
    public init(
        recognizer: @escaping @Sendable () -> (any DictationRecognizer)?,
        language: @escaping @Sendable () -> String? = { DictationPreferences.language },
        sound: @escaping @Sendable (URL, TimeInterval) async -> [Int16]
    ) {
        self.recognizer = recognizer
        self.language = language
        self.sound = sound
    }

    public func words(in file: URL) async -> [SpokenLine] {
        guard let recognizer = recognizer(),
            let language = await recognizer.language(for: language(), hint: nil),
            await recognizer.readiness(language: language) == .ready
        else { return [] }
        let samples = await sound(file, Self.longest)
        var lines: [SpokenLine] = []
        for stretch in SpeechStretches.find(in: samples) {
            if Task.isCancelled { return lines }
            let text = await Self.hear(Array(samples[stretch]), with: recognizer, language: language)
            guard !text.isEmpty else { continue }
            lines.append(
                SpokenLine(at: Double(stretch.lowerBound) / Double(SpeechStretches.rate), text: text))
        }
        return lines
    }

    private static func hear(
        _ samples: [Int16], with recognizer: any DictationRecognizer, language: String
    ) async -> String {
        guard let stream = try? await recognizer.begin(language: language, vocabulary: []) else { return "" }
        let reading = Task { () -> String in
            var (settled, heard) = ("", "")
            do {
                for try await one in stream {
                    switch one {
                    case .volatile(let text): heard = text
                    case .final(let text): (settled, heard) = (DictationText.join(settled, text), "")
                    case .revision(let text): (settled, heard) = (text, "")
                    }
                }
            } catch {
                return settled
            }
            return heard.isEmpty ? settled : DictationText.join(settled, heard)
        }
        for start in stride(from: 0, to: samples.count, by: 4800) {
            let piece = samples[start..<min(start + 4800, samples.count)]
            await recognizer.accept(piece.withUnsafeBytes { Data($0) })
        }
        await recognizer.end()
        return await reading.value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
