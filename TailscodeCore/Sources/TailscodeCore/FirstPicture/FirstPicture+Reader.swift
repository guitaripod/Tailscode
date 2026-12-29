import Foundation

extension FirstPicture {
    /// Who is looking at the page, which only the client knows: what making a picture costs this copy, whether
    /// the device is told when the machine is done, and whether something asked for is painted by itself then.
    public struct Reader: Sendable, Equatable {
        public enum Price: Sendable, Equatable {
            /// Pro is owned, or this copy sells nothing.
            case free
            /// The Pro week is running or has yet to start.
            case week
            case pro
        }

        public var price: Price
        public var isTold: Bool
        public var paintsFirst: Bool

        public init(price: Price = .free, isTold: Bool = false, paintsFirst: Bool = false) {
            self.price = price
            self.isTold = isTold
            self.paintsFirst = paintsFirst
        }
    }

    /// The face as `reader` should see it. What a picture costs stands beside what the download costs, before
    /// anything is downloaded.
    public func read(by reader: Reader) -> FirstPicture {
        var next = self
        switch phase {
        case .offer: next.facts.append(Fact(symbol: "tag", words: FirstPictureWords.price(reader.price)))
        case .working where reader.isTold: next.body = FirstPictureWords.told
        case .ready where reader.paintsFirst: next.body = FirstPictureWords.readyAsked
        default: break
        }
        return next
    }
}
