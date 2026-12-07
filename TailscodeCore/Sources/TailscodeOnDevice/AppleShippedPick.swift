#if canImport(FoundationModels)
import Foundation
import FoundationModels
import TailscodeCore

/// Apple's on-device model picking the commit a person means, from the same numbered list a
/// person's own model is given. Guided generation holds the answer to the numbers on the list, at
/// most three of them, and one sentence, so it can never name a commit that is not there; the
/// answer is then read through `ShippedAsk.read`, which checks it the way every other answer is
/// checked.
@available(iOS 26.0, macOS 26.0, *)
extension AppleGistModel: ShippedDeviceReader {
    /// A sentence of sixteen words and three numbers took well under sixty tokens.
    static let pickTokens = 96

    public func pick(_ ask: ShippedAsk) async -> ShippedAsk.Verdict? {
        guard ask.count > 1, let schema = Self.pickSchema(count: ask.count) else { return nil }
        let model = SystemLanguageModel.default
        let room = Self.contextSize(model) - Self.pickTokens - Self.schemaTokens
        guard await Self.tokens(ask.system + ask.user, model: model) <= room else { return nil }
        let session = LanguageModelSession(model: model, instructions: ask.system)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: Self.pickTokens)
        guard let response = try? await session.respond(to: ask.user, schema: schema, options: options),
            let best = try? response.content.value([String].self, forProperty: "best")
        else { return nil }
        let why = (try? response.content.value(String.self, forProperty: "why")) ?? ""
        let numbers = best.compactMap(Int.init)
        guard let data = try? JSONSerialization.data(withJSONObject: ["best": numbers, "why": why]) else {
            return nil
        }
        return ask.read(String(decoding: data, as: UTF8.self))
    }

    /// The numbers on the list, at most three of them, and one sentence.
    static func pickSchema(count: Int) -> GenerationSchema? {
        let number = DynamicGenerationSchema(name: "Number", anyOf: (1...count).map(String.init))
        let root = DynamicGenerationSchema(
            name: "Pick",
            properties: [
                .init(
                    name: "best",
                    schema: DynamicGenerationSchema(arrayOf: number, minimumElements: 0, maximumElements: 3)),
                .init(name: "why", schema: DynamicGenerationSchema(type: String.self)),
            ])
        return try? GenerationSchema(root: root, dependencies: [])
    }
}
#endif
