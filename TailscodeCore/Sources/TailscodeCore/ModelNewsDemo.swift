import CodingAgentKit
import Foundation

/// Catalog news over the demo fleet (`ModelChooserDemo`), for the shots and the self-tests that
/// draw the strip, the spark and the New section: a newer model, a replacement, and a model a
/// slot runs that left. Planting puts the device's own news aside and `restore` puts it back.
public enum ModelNewsDemo {
    nonisolated(unsafe) private static var saved: Data??

    public static func items(now: Date = Date(), on profileID: String = "arch") -> [ModelNewsItem] {
        let moment = now.timeIntervalSince1970
        return [
            ModelNewsItem(
                kind: .arrived, profileID: profileID,
                selection: ModelSelection(providerID: "zhipu", modelID: "glm-5-air"), name: "GLM-5 Air",
                after: ModelSelection(providerID: "zhipu", modelID: "glm-4.6-air"), afterName: "GLM-4.6 Air",
                at: moment - 60),
            ModelNewsItem(
                kind: .arrived, profileID: profileID,
                selection: ModelSelection(providerID: "moonshot", modelID: "kimi-k3"), name: "Kimi K3",
                after: ModelSelection(providerID: "moonshot", modelID: "kimi-k2.5"), afterName: "Kimi K2.5",
                replaces: true, at: moment - 3_600),
            ModelNewsItem(
                kind: .gone, profileID: profileID,
                selection: ModelSelection(providerID: "google", modelID: "gemini-3.5-pro-preview-0731"),
                name: "Gemini 3.5 Pro", at: moment - 7_200),
        ]
    }

    public static func plant(now: Date = Date(), on profileID: String = "arch") {
        if saved == nil { saved = .some(UserDefaults.standard.data(forKey: ModelNews.storageKey)) }
        ModelNews.replaceAll(items(now: now, on: profileID))
    }

    public static func restore() {
        guard let held = saved else { return }
        saved = nil
        ModelNews.replaceAll(
            held.flatMap { try? JSONDecoder().decode([ModelNewsItem].self, from: $0) } ?? [])
    }
}
