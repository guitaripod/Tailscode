#if canImport(FoundationModels)
import Foundation
import FoundationModels
import TailscodeCore

/// Apple's on-device model tidying a reply, under the same rules as its tellings: asked only while
/// the app is in front and the device is cool and not saving power, and held by guided generation
/// to the one shape an ask wants, so it never writes anything but a list of sentence numbers or
/// the reply in fewer words.
@available(iOS 26.0, macOS 26.0, *)
extension AppleGistModel: CleanDeviceModel {
    public func clean(_ ask: CleanAsk) async -> CleanAnswer? {
        let model = SystemLanguageModel.default
        guard let schema = Self.cleanSchema(ask.shape) else { return nil }
        let fixed = await Self.tokens(ask.system, model: model) + Self.schemaTokens + ask.answerTokens
        let room = Self.contextSize(model) - fixed
        guard room > 300 else { return nil }
        var user = ask.user
        var used = await Self.tokens(user, model: model)
        for _ in 0..<3 where used > room {
            user = String(user.prefix(Int(Double(user.count) * Double(room) / Double(used) * 0.92)))
            used = await Self.tokens(user, model: model)
        }
        guard used <= room else { return nil }
        let session = LanguageModelSession(model: model, instructions: ask.system)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: ask.answerTokens)
        guard let response = try? await session.respond(to: user, schema: schema, options: options) else {
            return nil
        }
        var prompt: Int?
        var answer: Int?
        if #available(iOS 27.0, macOS 27.0, *) {
            prompt = response.usage.input.totalTokenCount
            answer = response.usage.output.totalTokenCount
        }
        switch ask.shape {
        case .drop(let sentences):
            let numbers = (try? response.content.value([Int].self, forProperty: "drop")) ?? []
            let drop = Set(numbers.filter { $0 >= 1 && $0 <= sentences.count }.map { sentences[$0 - 1] })
            return CleanAnswer(drop: drop, text: nil, promptTokens: prompt, answerTokens: answer)
        case .rewrite:
            guard let text = try? response.content.value(String.self, forProperty: "text") else { return nil }
            return CleanAnswer(drop: [], text: text, promptTokens: prompt, answerTokens: answer)
        }
    }

    static func cleanSchema(_ shape: CleanAsk.Shape) -> GenerationSchema? {
        let root: DynamicGenerationSchema
        switch shape {
        case .drop:
            root = DynamicGenerationSchema(
                name: "Edit",
                properties: [
                    .init(name: "drop", schema: DynamicGenerationSchema(arrayOf: DynamicGenerationSchema(type: Int.self)))
                ])
        case .rewrite:
            root = DynamicGenerationSchema(
                name: "Shorter",
                properties: [.init(name: "text", schema: DynamicGenerationSchema(type: String.self))])
        }
        return try? GenerationSchema(root: root, dependencies: [])
    }
}
#endif
