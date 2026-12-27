import CodingAgentKit
import TailscodeCore
import UIKit

/// What the face's panel says about its chat, read afresh whenever the chat moves. Only what is drawn is here: the
/// menus behind it are built as they open.
struct FacePanelReading: Equatable {
    /// A verb of the turn, with the weight it is drawn at.
    enum Turn: Hashable {
        case stop
        case stopWork
        case nudge(String)
        case regenerate
    }

    /// One of the four places a chat's quieter verbs are filed under.
    enum Place: CaseIterable {
        case project, agent, goTo, chat
    }

    /// The turn's verbs a row at a time, the first of a row the one that leads it.
    var turn: [[Turn]] = []
    var mind = Mind()
    var hasAnswer = false
    /// The one live fact under each place's name.
    var facts: [Place: String] = [:]

    /// Who answers and how hard.
    struct Mind: Equatable {
        var agent = ""
        var model = ModelDialPill.Content(modelWord: "", chip: nil, effort: nil, options: [], choosesModel: false)
        var details: [String] = []
        /// Whether slots of the party can be taken here, or the catalog is all there is to open.
        var hasParty = false

        /// The model where there is one to name, or whoever answers.
        var title: String { model.modelWord.isEmpty ? agent : model.modelWord }
        var subtitle: String {
            ((model.modelWord.isEmpty ? [] : [agent]) + details).filter { !$0.isEmpty }.joined(separator: " · ")
        }
        var hasLadder: Bool { ModelEffort.isOffered(options: model.options) }
    }

    /// The rows of the turn: a stop alone on its line while something runs, and once the chat is quiet the nudges
    /// with another go beside them.
    static func turn(isBusy: Bool, canStop: Bool, hasWork: Bool, nudges: [String], canRegenerate: Bool) -> [[Turn]] {
        var rows: [[Turn]] = []
        if isBusy {
            if canStop { rows.append([.stop]) }
            if hasWork { rows.append([.stopWork]) }
            return rows
        }
        if hasWork { rows.append([.stopWork]) }
        let quiet = nudges.map(Turn.nudge) + (canRegenerate ? [.regenerate] : [])
        if !quiet.isEmpty { rows.append(quiet) }
        return rows
    }
}
