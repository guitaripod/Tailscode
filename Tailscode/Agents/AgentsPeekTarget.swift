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

    /// The peek of a tile: the board's own row or card when the tower has one, so its facts are
    /// there, and the tile's own words when it has not.
    init(tile: WallTile, board: AgentBoard) {
        if let row = board.row(tile.id) {
            self.init(row: row)
        } else if let card = board.ask(tile.id) {
            self.init(ask: card)
        } else {
            self.init(tile: tile)
        }
    }
}

@MainActor
enum AgentsLayout {
    static func isLarge(_ traits: UITraitCollection) -> Bool {
        traits.preferredContentSizeCategory.isAccessibilityCategory
    }
}
