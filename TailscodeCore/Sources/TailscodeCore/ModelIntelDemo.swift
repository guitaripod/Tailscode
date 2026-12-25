import Foundation

/// A fixed week for the demo world, the selftests and the screenshots: the demo catalog's models
/// with the facts OpenRouter might publish, so every surface that reads the world's facts has
/// something true-looking and identical to draw on every machine.
public enum ModelIntelDemo {
    public static func book(now: Date = Date()) -> ModelIntelBook {
        func day(_ ago: Double) -> Date { now.addingTimeInterval(-ago * 86_400) }
        let rows: [ModelIntel] = [
            ModelIntel(
                key: "", name: "Claude Opus 5", openRouterID: "anthropic/claude-opus-5", released: day(80),
                contextLength: 1_000_000, inputPrice: 5, outputPrice: 25, intelligence: 59, codingAgent: 66,
                weekTokens: 11e12, weekChange: 0.42, rank: 3),
            ModelIntel(
                key: "", name: "Claude Sonnet 5", openRouterID: "anthropic/claude-sonnet-5", released: day(74),
                contextLength: 1_000_000, inputPrice: 3, outputPrice: 15, intelligence: 55, codingAgent: 61,
                weekTokens: 3.1e12, weekChange: 0.06, rank: 9),
            ModelIntel(
                key: "", name: "Claude Haiku 4.5", openRouterID: "anthropic/claude-haiku-4.5", released: day(400),
                contextLength: 200_000, inputPrice: 1, outputPrice: 5, intelligence: 37,
                weekTokens: 1.2e12, weekChange: -0.08, rank: 16),
            ModelIntel(
                key: "", name: "Kimi K3", openRouterID: "moonshotai/kimi-k3", released: day(40),
                contextLength: 1_048_576, inputPrice: 0.6, outputPrice: 8.1, intelligence: 47, codingAgent: 52, openWeights: true,
                weekTokens: 7.4e12, weekChange: 0.65, rank: 5),
            ModelIntel(
                key: "", name: "GLM-5 Air", openRouterID: "z-ai/glm-5-air", released: day(4),
                contextLength: 1_048_576, inputPrice: 0.4, outputPrice: 1.6, intelligence: 40, codingAgent: 44, openWeights: true,
                weekTokens: 1.9e12, rank: 12),
            ModelIntel(
                key: "", name: "DeepSeek V4 Flash", openRouterID: "deepseek/deepseek-v4-flash", released: day(120),
                contextLength: 1_048_576, inputPrice: 0.05, outputPrice: 0.2, intelligence: 38, codingAgent: 41, openWeights: true,
                weekTokens: 69e12, weekChange: -0.37, rank: 1),
            ModelIntel(
                key: "", name: "DeepSeek V4 Pro", openRouterID: "deepseek/deepseek-v4-pro", released: day(120),
                contextLength: 1_048_576, inputPrice: 0.9, outputPrice: 3.5, intelligence: 50, codingAgent: 55, openWeights: true,
                weekTokens: 2.2e12, weekChange: 0.12, rank: 10),
            ModelIntel(
                key: "", name: "GPT-5.6 Luna", openRouterID: "openai/gpt-5.6-luna", released: day(60),
                contextLength: 400_000, inputPrice: 0.4, outputPrice: 3.2, intelligence: 45, codingAgent: 50,
                weekTokens: 8.1e12, weekChange: 0.12, rank: 4),
            ModelIntel(
                key: "", name: "Mistral Large 3", openRouterID: "mistralai/mistral-large-3", released: day(200),
                contextLength: 262_144, inputPrice: 0.5, outputPrice: 1.5, intelligence: 33, openWeights: true,
                expires: now.addingTimeInterval(20 * 86_400), weekTokens: 0.3e12, weekChange: -0.2, rank: 40),
            ModelIntel(
                key: "", name: "Ergo 1.0", openRouterID: "amazon/ergo-1.0", released: day(10),
                contextLength: 1_048_576, inputPrice: 1, outputPrice: 3, intelligence: 38, codingAgent: 39, openWeights: true,
                weekTokens: 3.9e12, weekChange: 3.54, rank: 7),
        ]
        var entries: [String: ModelIntel] = [:]
        for row in rows {
            guard let key = ModelIntel.key(for: row.openRouterID) else { continue }
            entries[key] = ModelIntel(
                key: key, name: row.name, openRouterID: row.openRouterID, released: row.released,
                contextLength: row.contextLength, inputPrice: row.inputPrice, outputPrice: row.outputPrice,
                intelligence: row.intelligence, codingAgent: row.codingAgent, openWeights: row.openWeights, expires: row.expires,
                weekTokens: row.weekTokens, weekChange: row.weekChange, rank: row.rank)
        }
        return ModelIntelBook(
            entries: entries, fetchedAt: now, weekEnding: day(1), weekTotal: 228e12, free: gifts(now: now))
    }

    /// What the demo's services give away: four its fleet can run and two it cannot yet.
    private static func gifts(now: Date) -> [FreeModel] {
        let rows: [(FreeModel.Service, String, String, Int)] = [
            (.openRouter, "z-ai/glm-5-air:free", "GLM-5 Air", 1_048_576),
            (.zen, "deepseek-v4-flash-free", "DeepSeek V4 Flash", 200_000),
            (.zen, "ergo-1.0-free", "Ergo 1.0", 262_144),
            (.zen, "big-pickle", "Big Pickle", 200_000),
            (.zen, "kimi-k3-free", "Kimi K3", 262_144),
            (.openRouter, "mistralai/mistral-large-3:free", "Mistral Large 3", 262_144),
        ]
        return rows.compactMap { service, id, name, context in
            ModelIntel.key(for: id).map {
                FreeModel(service: service, id: id, name: name, key: $0, contextLength: context, readAt: now)
            }
        }
    }
}
