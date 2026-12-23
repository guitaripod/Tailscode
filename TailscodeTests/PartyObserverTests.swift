import CodingAgentKit
import Foundation
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// The party at the head of the list observes stores that change wherever their caller is. A store
/// that posted from a background task used to run the main-actor observer there, which traps.
@MainActor
struct PartyObserverTests {
    /// What a watch heard, counted where it is heard.
    private final class Ear {
        var heard = 0
    }

    private func settled(_ name: Notification.Name, after post: @escaping @Sendable () -> Void) async {
        let (heard, sink) = AsyncStream.makeStream(of: Void.self)
        let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
            sink.yield()
        }
        defer { NotificationCenter.default.removeObserver(token) }
        await Task.detached { post() }.value
        for await _ in heard { break }
    }

    @Test func aCatalogStoredInTheBackgroundIsHeardOnTheMainThread() async {
        let ear = Ear()
        let watch = PartyWatch { ear.heard += 1 }
        let profile = "party-observer-" + UUID().uuidString
        defer { ModelCatalogStore.forget(profile) }
        let models = [ModelInfo(id: "m", name: "M", providerID: "p")]
        await settled(ModelCatalogStore.didChange) { ModelCatalogStore.store(models, for: profile) }
        #expect(ear.heard > 0)
        withExtendedLifetime(watch) {}
    }

    @Test func aPartyChangedInTheBackgroundIsHeardOnTheMainThread() async {
        let ear = Ear()
        let watch = PartyWatch { ear.heard += 1 }
        let saved = UserDefaults.standard.string(forKey: "tailscode.modelParty")
        defer {
            if let saved {
                UserDefaults.standard.set(saved, forKey: "tailscode.modelParty")
            } else {
                UserDefaults.standard.removeObject(forKey: "tailscode.modelParty")
            }
        }
        let preset = ModelPreset(
            selection: ModelSelection(providerID: "p", modelID: "party-observer-" + UUID().uuidString),
            effort: .server)
        await settled(ModelParty.didChange) { _ = ModelParty.place(preset) }
        #expect(ear.heard > 0)
        withExtendedLifetime(watch) {}
    }
}
