import CodingAgentKit
import Foundation

/// One line of catalog news as every surface draws it: what (`title`), what happened where
/// (`detail`), and the one or two things worth doing about it, decided here so the phone's sheet
/// and the desks' popovers say the same sentence and offer the same buttons.
public struct ModelNewsLine: Sendable, Hashable, Identifiable {
    public enum Action: Sendable, Hashable {
        /// Switch to it: the chat in hand on its own server, or a move to the server that has it.
        case take(ModelPick)
        /// Put it in the slot that holds the model it is newer than, or that held the one that left.
        case swap(slot: Int, ModelPreset, home: String)
        /// Put it in the first hollow slot.
        case place(ModelPreset, home: String)
        /// Open the list for a slot whose model left, so another can be picked for it.
        case refill(slot: Int)
    }

    public let id: String
    public let kind: ModelNewsItem.Kind
    public let title: String
    public let detail: String
    public let chip: ModelChip?
    public let profileID: String
    public let primary: (title: String, action: Action)?
    public let secondary: (title: String, action: Action)?
    /// The whole line as a screen reader says it.
    public let spoken: String

    public static func == (lhs: ModelNewsLine, rhs: ModelNewsLine) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.detail == rhs.detail
            && lhs.primary?.title == rhs.primary?.title && lhs.secondary?.title == rhs.secondary?.title
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(detail)
    }

    /// The word a strip's heading wears for a count of lines.
    public static func heading(_ count: Int) -> String {
        count == 1 ? Localized.text("New on your servers") : Localized.text("%lld changes on your servers", count)
    }
}

extension PartyInputs {
    /// What the catalogs said lately, as lines, newest first, at most `limit`. News about a server
    /// this surface does not know is left for a surface that does.
    public func news(limit: Int = 3, now: Date = Date()) -> [ModelNewsLine] {
        let slots = ModelParty.slots()
        return ModelNews.items(now: now).compactMap { item in
            guard let source = sources.first(where: { $0.profileID == item.profileID }) else { return nil }
            return line(for: item, source: source, slots: slots)
        }.prefix(limit).map { $0 }
    }

    private func line(for item: ModelNewsItem, source: ModelSource, slots: [PartySlot?]) -> ModelNewsLine {
        let server = source.name
        let chip = ModelBadge.chip(selection: item.selection, effort: nil, catalog: source.models)
        switch item.kind {
        case .arrived:
            let detail: String
            if let after = item.afterName {
                detail = item.replaces
                    ? Localized.text("Replaces %1$@ on %2$@", after, server)
                    : Localized.text("New on %1$@ · newer than %2$@", server, after)
            } else {
                detail = Localized.text("New on %@", server)
            }
            let pick = ModelPick(
                profileID: item.profileID, selection: item.selection,
                isElsewhere: !source.isCurrent, serverName: server, modelName: item.name)
            let preset = preset(for: item.selection, profileID: item.profileID)
            let holder = item.after.flatMap { after in
                slots.firstIndex { $0?.preset.selection == after }
            }
            let secondary: (String, ModelNewsLine.Action)
            if let holder, let held = slots[holder] {
                let kept = ModelPreset(selection: item.selection, effort: held.preset.effort)
                secondary = (
                    Localized.text("Swap into slot %lld", holder + 1),
                    .swap(slot: holder, kept, home: item.profileID)
                )
            } else {
                secondary = (Localized.text("Add to party"), .place(preset, home: item.profileID))
            }
            let take = source.isCurrent ? Localized.text("Try it") : Localized.text("Try it on %@", server)
            return ModelNewsLine(
                id: item.id, kind: .arrived, title: item.name, detail: detail, chip: chip,
                profileID: item.profileID, primary: (take, .take(pick)), secondary: secondary,
                spoken: item.name + ". " + detail)
        case .gone:
            let holder = slots.firstIndex { $0?.preset.selection == item.selection }
            let detail = holder.map { Localized.text("Gone from %1$@ · slot %2$lld ran it", server, $0 + 1) }
                ?? Localized.text("Gone from %@", server)
            return ModelNewsLine(
                id: item.id, kind: .gone, title: item.name, detail: detail, chip: chip,
                profileID: item.profileID,
                primary: holder.map { (Localized.text("Pick another"), .refill(slot: $0)) },
                secondary: nil, spoken: item.name + ". " + detail)
        }
    }
}

extension ModelNewsLine.Action {
    /// Does what a press asks of the party, and answers the pick a client still has to make when
    /// the press was a take. A refill is the client's to open; it answers nil and changes nothing.
    @discardableResult
    public func applyToParty() -> PartyPlacement? {
        switch self {
        case .swap(let slot, let preset, let home):
            let held = ModelParty.slot(slot)
            ModelParty.replace(slot: slot, with: preset, name: held?.name, home: home)
            return .placed(slot)
        case .place(let preset, let home):
            return ModelParty.place(preset, home: home)
        case .take, .refill:
            return nil
        }
    }
}

extension ModelNewsLine {
    /// What a hold on the line offers, in sections. The line's own presses come first, the
    /// prominent one then the other. Taking the line off the strip is its own section, and
    /// clearing the whole strip is offered only when more than one line is showing, so a strip
    /// of one does not ask twice.
    public struct Hold: Sendable, Hashable {
        public enum Verb: Sendable, Hashable {
            case act(Action)
            case dismiss
            case dismissAll
        }

        public let title: String
        public let verb: Verb
        /// Whether the press takes news off the strip, so a menu can mark it destructive.
        public let removes: Bool
        public let section: Int
    }

    public func hold(among count: Int) -> [Hold] {
        var rows: [Hold] = []
        if let primary {
            rows.append(Hold(title: primary.title, verb: .act(primary.action), removes: false, section: 0))
        }
        if let secondary {
            rows.append(Hold(title: secondary.title, verb: .act(secondary.action), removes: false, section: 0))
        }
        let section = rows.isEmpty ? 0 : 1
        rows.append(Hold(title: Localized.text("Dismiss"), verb: .dismiss, removes: true, section: section))
        if count > 1 {
            rows.append(
                Hold(title: Localized.text("Dismiss all"), verb: .dismissAll, removes: true, section: section))
        }
        return rows
    }
}

extension ModelNewsItem {
    /// The item as a desk's notification says it: the model and where, then the sentence.
    public func notice(server: String) -> (title: String, body: String) {
        switch kind {
        case .arrived:
            let body: String
            if let after = afterName {
                body = replaces
                    ? Localized.text("Replaces %@. Open the model pill to try it.", after)
                    : Localized.text("Newer than %@, which you use. Open the model pill to try it.", after)
            } else {
                body = Localized.text("Open the model pill to try it.")
            }
            return (Localized.text("%1$@ is on %2$@", name, server), body)
        case .gone:
            return (
                Localized.text("%1$@ left %2$@", name, server),
                Localized.text("A model you use is no longer offered there.")
            )
        }
    }
}
