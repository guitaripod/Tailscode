import Foundation

/// What can be done about a line the Studio has just said, on a button beside the words.
struct StudioOffer {
    let title: String
    let perform: @MainActor () -> Void
}

/// What a stage remembers about a failure for a little while rather than for ever: a machine that
/// did not answer a minute ago may answer now, and a failure held until the app quits turns one
/// bad moment into a permanent state. Anything noted here is believed for `lifetime` and then
/// asked about again.
struct StudioFailureLedger {
    static let lifetime: TimeInterval = 30

    private var noted: [String: (sentence: String, at: Date)] = [:]

    mutating func note(_ id: String, sentence: String = "", at moment: Date = Date()) {
        noted = noted.filter { moment.timeIntervalSince($0.value.at) < Self.lifetime }
        noted[id] = (sentence, moment)
    }

    func sentence(for id: String, at moment: Date = Date()) -> String? {
        guard let found = noted[id], moment.timeIntervalSince(found.at) < Self.lifetime else { return nil }
        return found.sentence
    }

    func holds(_ id: String, at moment: Date = Date()) -> Bool {
        sentence(for: id, at: moment) != nil
    }

    mutating func forget(_ id: String? = nil) {
        guard let id else {
            noted = [:]
            return
        }
        noted[id] = nil
    }
}
