import Foundation
import MidgarStage
import TailscodeCore

extension ProStage {
    /// One thing Pro adds, as the hero's tour shows it: a card of its own, named after it.
    enum Benefit: String, Sendable, Hashable, CaseIterable {
        case steering
        case servers
        case activities
        case cloud
        case avatars
        case devices
        case delegate

        /// The benefit a row of the Pro screen's list stands for, told by the row's symbol. Nil for a row the tour
        /// has no card for.
        init?(perkSymbol: String) {
            switch perkSymbol {
            case ProSteering.perk.symbol: self = .steering
            case "server.rack": self = .servers
            case ProOffer.activitySymbol: self = .activities
            case CloudPlans.perk.symbol: self = .cloud
            case AvatarGate.symbol: self = .avatars
            case "macbook.and.iphone": self = .devices
            case DelegateEntryPoint.symbol: self = .delegate
            default: return nil
            }
        }

        /// The benefit a card of the tour shows, read from the front of its id.
        init?(cardID: String) {
            guard let name = cardID.split(separator: Self.idSeparator, maxSplits: 1).first else { return nil }
            self.init(rawValue: String(name))
        }

        /// The id of this benefit's card as drawn from `signature`, which names everything the card was drawn from,
        /// so a hero keeps the cards it has until one of those changes.
        func cardID(drawnFrom signature: String) -> String {
            rawValue + String(Self.idSeparator) + signature
        }

        private static let idSeparator: Character = "|"
    }

    /// The hero as a tour of Pro: a card for each benefit, hung so the first is in front and the rest follow in the
    /// order the screen lists them, and the person's machines, which the cards are drawn with.
    struct Tour: Sendable, Hashable {
        var stops: [Benefit]
        var machines: [Machine]
    }

    /// The tour for a screen that lists `perkSymbols`, in that order. A screen a gate opened starts on the card of
    /// what that gate sells: the hand is turned to it, which keeps every card's neighbours, since the hand goes
    /// round.
    ///
    /// - Parameter leading: the benefit the gate that opened the screen sells; nil when the person opened it
    ///   themselves.
    static func tour(of perkSymbols: [String], leading: Benefit?, machines: [Machine]) -> Subject {
        let listed = perkSymbols.compactMap(Benefit.init(perkSymbol:))
        guard !listed.isEmpty else { return subject(gate: nil, machines: machines) }
        let start = leading.flatMap(listed.firstIndex(of:)) ?? 0
        return .tour(Tour(stops: Array(listed[start...] + listed[..<start]), machines: Array(machines.prefix(handSize))))
    }

    /// The hero's height where it tours Pro: room for cards tall enough to read.
    static let tourHeight: CGFloat = 172
}
