import CodingAgentKit
import Foundation

/// Who says in a notice what finished work came to, and the asking of it where this device writes the
/// notice itself. It is the model the person filed as theirs and the switch that lets it tell turns in
/// short (`NeuralGistSetting`): one choice, not another to make.
///
/// The model inside the device never writes one: a notice is made while the app is behind another or
/// not running, which is when that model may not be asked.
public enum NoticeGist {
    /// The longest a notice this device writes waits for its summary. Whatever woke the app gives it
    /// half a minute for everything.
    public static let patience: TimeInterval = 12

    /// The filed model as a server is told of it, or nil where there is none it may ask: the switch is
    /// off, none is filed, or the filed one is at no address of the person's own network.
    public static func writer(
        filed: ImageGenHelper? = YourModelStore.current(), isOn: Bool = NeuralGistSetting.isOn,
        language: String? = NeuralGistAsk.appLanguage
    ) -> NoticeWriter? {
        guard isOn, let filed, !filed.isOnDevice, YourModelStore.isPrivate(filed),
            PrivateAddress.base(filed.address) != nil
        else { return nil }
        return NoticeWriter(address: filed.address, model: filed.model, language: language)
    }

    /// The notice with what its work came to, or as it was where no model answers in time. Only work
    /// that finished is told: a failure and a question are quoted word for word.
    public static func told(
        _ wire: NoticeWire, title: String, work: FinishedWork? = nil, by writer: NoticeWriter? = writer(),
        teller: FinishedWorkTeller = FinishedWorkTeller(), within patience: TimeInterval = patience
    ) async -> NoticeWire {
        guard wire.kind == .done, wire.gist == nil, let writer else { return wire }
        let work = work ?? FinishedWork(title: title, prompts: [wire.prompt].compactMap(\.self), answer: wire.text ?? "")
        guard let gist = await teller.summary(of: work, by: writer, within: patience) else { return wire }
        var told = wire
        told.gist = gist
        return told
    }

    /// The work since the person last asked for something, read from a conversation this device holds.
    public static func work(in state: ConversationState, title: String) -> FinishedWork {
        let start = state.messages.lastIndex { $0.role == .user }
        let answers = state.messages[(start.map { $0 + 1 } ?? 0)...].filter { $0.role == .assistant }
        let said = answers.flatMap(\.parts).compactMap { part -> String? in
            guard case .text(let text) = part.kind, !text.allSatisfy(\.isWhitespace) else { return nil }
            return text
        }
        let steps = LiveActivityReading.turnCalls(in: state).compactMap(\.summary.title)
        return FinishedWork(
            title: title, prompts: start.map { [state.messages[$0].text] } ?? [], notes: Array(said.dropLast()),
            steps: steps, answer: said.last ?? "")
    }
}
