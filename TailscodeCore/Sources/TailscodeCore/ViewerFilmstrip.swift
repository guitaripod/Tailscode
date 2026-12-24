import Foundation

/// The strip of small tiles under a viewer that has more than one picture: which of them are built,
/// and where the strip stands so that the one being shown is in its middle.
///
/// A feed holds hundreds of pictures and only a dozen fit a screen, so a client builds the tiles
/// within `reach` of the page and no others, and moves the window when the page leaves its middle.
public enum ViewerFilmstrip {
    public static let tile = 44.0
    /// The tile of the page being shown stands wider among the others, so it is found at a glance.
    public static let chosen = 60.0
    public static let gap = 4.0
    public static let radius = 6.0
    /// How many tiles are built either side of the page being shown.
    public static let reach = 24
    /// How many pages either side of the one being shown are fetched before anybody turns to them.
    public static let ahead = 2

    /// The pictures whose tiles are built.
    public static func window(count: Int, index: Int, reach: Int = reach) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let index = min(max(0, index), count - 1)
        return max(0, index - reach)..<min(count, index + reach + 1)
    }

    /// The pages worth having before they are asked for, nearest first and the next before the
    /// previous.
    public static func neighbours(count: Int, index: Int, ahead: Int = ahead) -> [Int] {
        guard count > 1 else { return [] }
        return (1...max(1, ahead)).flatMap { [index + $0, index - $0] }.filter { (0..<count).contains($0) }
    }

    /// Where a tile starts in a strip that begins with the window's first.
    public static func offset(of index: Int, in window: Range<Int>, chosen page: Int) -> Double {
        let before = Double(index - window.lowerBound)
        return before * (tile + gap) + (window.contains(page) && page < index ? chosen - tile : 0)
    }

    public static func width(of window: Range<Int>) -> Double {
        window.isEmpty ? 0 : Double(window.count) * (tile + gap) - gap + chosen - tile
    }
}

/// The words of the viewer about the work behind a picture.
public enum ViewerWords {
    public static var gone: String { Localized.text("No longer on the server. This is the copy kept here.") }
    public static var missing: String { Localized.text("No longer on the server") }
    public static func versions(_ count: Int) -> String { Localized.text("%@ versions", "\(count)") }
    public static var allPictures: String { Localized.text("All pictures") }
}
