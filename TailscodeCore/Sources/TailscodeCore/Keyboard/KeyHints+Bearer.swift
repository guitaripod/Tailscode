import Foundation

extension KeyHints {
    /// What something was when it was given its letters. The app goes on drawing under a hand that is
    /// about to type them, so a row is made again, or its view is handed on to whatever came up in its
    /// place, and by this the letters find what they were put on.
    public struct Bearer: Hashable, Sendable {
        /// What sort of control it is.
        public let kind: String
        /// What it reads or is called.
        public let name: String
        /// The row it stands in, by a name that stays when what the row says does not.
        public let home: String?

        public init(kind: String, name: String, home: String?) {
            self.kind = kind
            self.name = name
            self.home = home
        }
    }

    /// Where each of `gone` stands among `found` now, if it stands anywhere: the one of its kind in the
    /// same row that reads the same or, what it read having changed, the only one of its kind left there.
    /// Where two could be meant neither is, for the letters must never press another thing than the one
    /// they were read on.
    public static func find(_ gone: [Bearer], among found: [Bearer]) -> [Int?] {
        var places = [Int?](repeating: nil, count: gone.count)
        var free = Set(found.indices)
        func settle(by trait: (Bearer) -> [String?]?) {
            let asking = Dictionary(grouping: gone.indices.filter { places[$0] == nil }) { trait(gone[$0]) }
            let there = Dictionary(grouping: free) { trait(found[$0]) }
            for (trait, askers) in asking where trait != nil && askers.count == 1 {
                guard let one = there[trait], one.count == 1 else { continue }
                places[askers[0]] = one[0]
                free.remove(one[0])
            }
        }
        settle { [$0.kind, $0.name, $0.home] }
        settle { bearer in bearer.home.map { [bearer.kind, $0] } }
        return places
    }
}
