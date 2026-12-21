import TailscodeCore
import UIKit

/// Where a peek is aimed: one agent and what the board already knows of it, so the sheet has a
/// header the moment it opens and a listing to fall back on while nothing is watching it.
struct AgentsPeekTarget {
    let key: String
    let profileID: String
    let sessionID: String
    let title: String
    let machine: String
    let chip: ModelChip?
    let crest: AgentCrest?
    var row: AgentRow?

    init(row: AgentRow) {
        key = row.id
        profileID = row.profileID
        sessionID = row.sessionID
        title = row.title
        machine = row.machine
        chip = row.chip
        crest = row.crest
        self.row = row
    }

    init(ask card: AgentAskCard) {
        key = card.id
        profileID = card.profileID
        sessionID = card.sessionID
        title = card.title
        machine = card.machine
        chip = card.chip
        crest = card.crest
        row = nil
    }

    init(tile: WallTile) {
        key = tile.id
        profileID = tile.profileID
        sessionID = tile.sessionID
        title = tile.title
        machine = tile.machine
        chip = tile.chip
        crest = tile.crest
        row = nil
    }
}

extension AgentBoard {
    func row(_ id: String) -> AgentRow? {
        working.first { $0.id == id } ?? background.first { $0.id == id }
    }

    func ask(_ id: String) -> AgentAskCard? { needsYou.first { $0.id == id } }

    func finish(_ id: String) -> AgentFinish? { finished.first { $0.id == id } }
}

@MainActor
enum AgentsLayout {
    static func isLarge(_ traits: UITraitCollection) -> Bool {
        traits.preferredContentSizeCategory.isAccessibilityCategory
    }
}
