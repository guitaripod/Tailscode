import Foundation

/// Which pictures are versions of one picture, told from their names.
///
/// An agent that works on a picture writes it again and again: `home-v1.png`, `home-v2.png`,
/// `pass3/home.png`, `home_final_2.png`. What those names share once the counting is taken out is the
/// picture itself, and two files that share it are two versions of it. The folder counts too, so
/// `ios/home.png` and `mac/home.png` stay two pictures while `pass1/home.png` and `pass2/home.png`
/// are one.
public enum PictureSeries {
    /// Remembered for the paths asked about lately: a turn's pictures are asked about again for every
    /// word that follows them.
    public static func key(of path: String) -> String {
        if let known = lock.withLock({ keys[path] }) { return known }
        let key = read(path)
        lock.withLock {
            if keys.count >= capacity { keys.removeAll(keepingCapacity: true) }
            keys[path] = key
        }
        return key
    }

    /// The same for a video or a song, whose name also says how it was packed: `intro.av1.mp4` and
    /// `intro.mp4` are one clip.
    public static func clipKey(of path: String) -> String {
        let name = PictureShowing.basename(path)
        var words = name.split(whereSeparator: { ".-_ ".contains($0) })
        guard words.count > 1 else { return key(of: path) }
        words.removeLast()
        while words.count > 1, let last = words.last, packings.contains(last.lowercased()) { words.removeLast() }
        return key(of: path.dropLast(name.count) + words.joined(separator: "-") + ".clip")
    }

    private static let packings: Set<String> = [
        "av1", "avc", "hevc", "h264", "h265", "x264", "x265", "vp8", "vp9", "prores", "aac", "opus",
    ]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var keys: [String: String] = [:]
    private static let capacity = 4096

    private static func read(_ path: String) -> String {
        let name = PictureShowing.basename(path)
        let stem = name.lastIndex(of: ".").map { name[..<$0] } ?? name[...]
        let folder = path.dropLast(name.count).split(separator: "/").last ?? ""
        return words(in: folder) + "/" + words(in: stem)
    }

    /// The words of a name that do not count anything, joined.
    private static func words(in name: Substring) -> String {
        var kept: [String] = []
        for word in pieces(of: name) where !counts(word) { kept.append(word) }
        return kept.joined(separator: "-")
    }

    /// A name cut where a separator stands and where letters turn to digits or back.
    private static func pieces(of name: Substring) -> [String] {
        var pieces: [String] = []
        var piece = ""
        var wasDigit = false
        for character in name.lowercased() {
            guard character.isLetter || character.isNumber else {
                if !piece.isEmpty { pieces.append(piece) }
                piece = ""
                continue
            }
            let isDigit = character.isNumber
            if !piece.isEmpty, isDigit != wasDigit {
                pieces.append(piece)
                piece = ""
            }
            piece.append(character)
            wasDigit = isDigit
        }
        if !piece.isEmpty { pieces.append(piece) }
        return pieces
    }

    private static func counts(_ word: String) -> Bool {
        word.allSatisfy(\.isNumber) || marks.contains(word)
    }

    /// What a name says when it numbers a try, not a subject. "before" and "after" are not here: a
    /// pair to compare is two pictures.
    private static let marks: Set<String> = [
        "v", "ver", "version", "pass", "round", "try", "take", "iter", "iteration", "attempt", "rev",
        "draft", "final", "fixed", "fix", "copy", "latest", "new", "old", "again", "redo", "retry", "wip",
    ]
}
