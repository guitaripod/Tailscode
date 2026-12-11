import CodingAgentKit
import Foundation
import Synchronization

/// The catalog folded once for as long as it stays the same catalog. Folding every server's models
/// into candidates, ranking their names and finding the gated agents is the costly part of opening
/// the chooser (about 25 ms for six hundred models on a desktop, every open), and none of it
/// depends on anything but the sources, the model the chat runs and the models the person reached
/// for. Opening the chooser again over the same catalog takes the answer kept here, and a catalog
/// that changed is folded once more and kept in its place.
final class ModelChooserFolds: Sendable {
    struct Folded: Sendable {
        let candidates: [ModelCandidate]
        let catalogIndex: ModelCatalogIndex
        let alphabet: [String: Int]
        let gatedAgents: Set<String>
    }

    private struct Entry: Sendable {
        let sources: [ModelSource]
        let preferred: ModelSelection?
        let remembered: [ModelSelection]
        let folded: Folded
    }

    static let shared = ModelChooserFolds()

    /// How many catalogs are kept: each pane on another server or another chat's model asks with
    /// a different key, and a handful covers a desk without holding every catalog ever opened.
    static let capacity = 6

    private let entries = Mutex<[Entry]>([])

    /// The fold for these inputs, from the shelf when the same inputs were folded before.
    func folded(
        sources: [ModelSource], preferred: ModelSelection?, remembered: [ModelSelection],
        fold: () -> Folded
    ) -> Folded {
        if let kept = entries.withLock({ list in
            list.first { $0.preferred == preferred && $0.remembered == remembered && $0.sources == sources }
        }) {
            return kept.folded
        }
        let made = fold()
        let entry = Entry(sources: sources, preferred: preferred, remembered: remembered, folded: made)
        entries.withLock { list in
            list.removeAll { $0.preferred == preferred && $0.remembered == remembered && $0.sources == sources }
            list.insert(entry, at: 0)
            if list.count > Self.capacity { list.removeLast(list.count - Self.capacity) }
        }
        return made
    }
}
