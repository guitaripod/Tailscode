import Foundation

/// The same picture by another painter: a draft made at home and the one the cloud finished from it, or one
/// brief painted by two of them. The stage goes from one to the other in one press, in the same place, which is how two
/// pictures are compared on a screen that has room for one.
public enum CloudPair {
    /// A picture and what it was asked for with, where that is known.
    public struct Side: Sendable, Equatable {
        public let exhibit: ImageGenExhibit
        public let ask: ImageGenAsk?

        public init(_ exhibit: ImageGenExhibit, ask: ImageGenAsk?) {
            self.exhibit = exhibit
            self.ask = ask
        }
    }

    /// The other half of a pair, or nil for a picture that has none.
    ///
    /// A finished picture and its draft belong together before anything else does. Otherwise it is the newest one
    /// asked for with the same words and the same starting pictures where another painter made it: the next painter
    /// in their order, so that pressing again goes round all of them.
    ///
    /// - Parameter shelf: where to look, the newest first.
    public static func other(of side: Side, on shelf: [Side]) -> ImageGenExhibit? {
        if let draft = side.draft {
            return shelf.first { $0.exhibit.id != side.exhibit.id && $0.isPicture(draft) }?.exhibit
        }
        if let finished = shelf.first(where: { $0.draft.map(side.isPicture) == true }) { return finished.exhibit }
        let alike = shelf.filter { $0.exhibit.id != side.exhibit.id && side.isAskedAlike($0) }
        return side.exhibit.source.others.lazy.compactMap { source in alike.first { $0.exhibit.source == source } }
            .first?.exhibit
    }
}

extension CloudPair.Side {
    /// The picture this one was finished from.
    fileprivate var draft: ImageGenReference? { ask?.isFinishing == true ? ask?.references.first : nil }

    fileprivate func isPicture(_ reference: ImageGenReference) -> Bool {
        if case .made(let picture) = exhibit, !picture.path.isEmpty,
            (picture.path as NSString).lastPathComponent == (reference.path as NSString).lastPathComponent
        {
            return true
        }
        return exhibit.reference().isSame(as: reference)
    }

    fileprivate func isAskedAlike(_ other: Self) -> Bool {
        guard exhibit.source != other.exhibit.source, let ask, let theirs = other.ask, ask.hasWords,
            !ask.isFinishing, !theirs.isFinishing
        else { return false }
        return ask.prompt == theirs.prompt && ask.references.count == theirs.references.count
            && zip(ask.references, theirs.references).allSatisfy { $0.isSame(as: $1) }
    }
}

extension ImageGenAsk {
    /// Whether the cloud is to finish the picture this starts from rather than to change it.
    public var isFinishing: Bool { finishes == true && cloud != nil && !references.isEmpty }

    /// The same picture made larger and cleaner in the cloud, from the picture itself and what it was asked for
    /// with. What that one started from is in it already and stays here.
    public func finishing(_ picture: ImageGenReference, at size: CloudSize) -> ImageGenAsk {
        var ask = inCloud(size)
        ask.references = [picture]
        ask.finishes = true
        return ask
    }

    /// Everything the cloud is told in words: it reads no list of what to leave out, and has no switch for
    /// finishing a picture.
    public var cloudWords: String {
        let unwanted = negative.trimmingCharacters(in: .whitespacesAndNewlines)
        return (isFinishing ? CloudWords.finishing(prompt) : prompt)
            + (unwanted.isEmpty ? "" : CloudWords.leavingOut(unwanted))
    }
}

extension ImageGenJob {
    /// Whether it was painted and this device had no room to keep it, which no other painter can help with.
    public var lacksRoomHere: Bool {
        failure == ImageGenJobWords.noRoom(machine: endpoint.shortName)
            || failure == DeviceImageError.noStorage.sentence
    }
}

extension CloudCatalog.Model {
    /// The sizes a picture can be finished at: everything over the ordinary one, and over its own where the cloud
    /// made it. None where the cloud starts from no picture.
    public func finishes(_ made: CloudMade?) -> [CloudCatalog.Size] {
        guard references > 0 else { return [] }
        let order = CloudSize.allCases
        let own = order.firstIndex(of: made?.size ?? .oneK) ?? 0
        return sizes.filter { (order.firstIndex(of: $0.size) ?? 0) > own }
    }
}
