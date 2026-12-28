import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A transcription server found on one of the person's machines, not yet asked to transcribe.
public struct DictationEarsFind: Sendable, Equatable {
    public let address: String
    public let model: String
    public let name: String
    public let machine: String

    public init(address: String, model: String, name: String, machine: String) {
        self.address = address
        self.model = model
        self.name = name
        self.machine = machine
    }
}

/// Finding the ears a person already runs, so choosing them is one press and no typing: every
/// machine they added is asked what it serves, and the model that transcribes is offered. Looking
/// only reads lists. Nothing is loaded and no sound is sent until the person presses Use, because
/// a server that swaps models could stop the one they are working with.
public enum DictationEarsFinder {
    private static let hears = [
        "whisper", "parakeet", "canary", "voxtral", "moonshine", "sensevoice", "transcri", "speech-to-text",
    ]
    private static let hearsAsWord: Set<String> = ["asr", "stt"]
    private static let neverHears = ["tts", "text-to-speech"]

    /// Whether a model's names say it turns speech into words.
    public static func transcribes(_ names: [String]) -> Bool {
        let text = names.joined(separator: " ").lowercased()
        guard !neverHears.contains(where: text.contains) else { return false }
        if hears.contains(where: text.contains) { return true }
        let words = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.contains(where: hearsAsWord.contains)
    }

    /// The best of what a survey found: one in memory before one that would have to load, and
    /// otherwise the order the machines and their lists gave.
    public static func best(_ servers: [YourModelServer]) -> DictationEarsFind? {
        let hearing = servers.flatMap(\.models).filter { transcribes([$0.model, $0.name ?? ""]) }
        guard let chosen = hearing.first(where: { $0.running == true }) ?? hearing.first else { return nil }
        return DictationEarsFind(
            address: chosen.address, model: chosen.model, name: chosen.label, machine: chosen.machine)
    }

    public static func find(
        _ places: [YourModelSurvey.Place], session: URLSession = .shared
    ) async -> DictationEarsFind? {
        best(await YourModelSurvey.survey(await YourModelSurvey.distinct(places), session: session))
    }
}
