import CodingAgentKit

/// Which steps of an opened run a phone draws at once.
///
/// A phone opens a run in place, inside one row of the transcript, so every step it draws is built
/// and measured in one go on the main thread. An agent can take hundreds of steps and write
/// thousands of lines, and a row that drew them all held the screen long enough for the system to
/// end the app. So a run opens on its newest steps and names how many came before; each press on
/// that line opens a page more.
public enum StepWindow {
    /// The lines of an edit a row draws before it counts the rest.
    public static let diffLines = 80
    /// The characters of one line of an edit a row draws: a minified file is a single line, and
    /// wrapping all of it costs more than every other line together.
    public static let lineCharacters = 600
    /// The lines of an edit one label draws. A row's cost grows with the square of its labels, and
    /// on iOS 18 a label's grows with the square of its lines, so neither one label a line nor one
    /// label an edit is quick: on an iPhone XS 80 lines take 25 ms at four a label, 38 ms at one and
    /// 290 ms at eighty.
    public static let labelLines = 4
    /// The lines of steps gathered before the next chunk begins.
    static let chunkLines = 60
    static let chunksPerPage = 2
    private static let rowCharacters = 48
    private static let stepLines = 3

    /// The first step drawn, given how many lines each step takes and how many pages are open.
    ///
    /// Steps are gathered into chunks from the oldest on, so where a chunk begins never moves as a
    /// run grows: a step that arrives while the reader reads takes nothing away from above it until
    /// a whole chunk has filled.
    public static func start(lines: [Int], pages: Int) -> Int {
        var starts = [0]
        var filled = 0
        for (index, count) in lines.enumerated() {
            if filled >= chunkLines {
                starts.append(index)
                filled = 0
            }
            filled += max(count, 1)
        }
        return starts[max(0, starts.count - chunksPerPage * max(pages, 1))]
    }

    /// About how many lines a call takes when its step is drawn. It reads no further than what a
    /// row would draw, because it is asked of every step of a run each time the row is made.
    public static func lines(of call: ToolCall) -> Int {
        guard call.cachedKind == .fileEdit || call.cachedKind == .fileWrite else {
            return stepLines + lines(of: call.output ?? "", limit: TranscriptBlocks.inlineLines)
        }
        let input = call.input?.objectValue
        let limit = diffLines * 2
        let texts = ["old_string", "new_string"].compactMap { input?[$0]?.stringValue }
        let written = texts.isEmpty ? [input?["content"]?.stringValue].compactMap { $0 } : texts
        return stepLines + written.reduce(0) { min(limit, $0 + lines(of: $1, limit: limit)) }
    }

    /// The lines a text wraps to on a phone, counted no further than `limit`.
    public static func lines(of text: String, limit: Int) -> Int {
        var lines = 0
        var column = 0
        for byte in text.utf8 {
            if column == 0 {
                guard lines < limit else { return limit }
                lines += 1
            }
            column = byte == UInt8(ascii: "\n") ? 0 : (column + 1) % rowCharacters
        }
        return lines
    }

    /// Where each label's share of the lines lies in their joined text, in UTF-16 units and without
    /// the line break between one label and the next.
    public static func labels(of lines: [String]) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        var start = 0
        for first in stride(from: 0, to: lines.count, by: labelLines) {
            let share = lines[first..<min(first + labelLines, lines.count)]
            let length = share.reduce(share.count - 1) { $0 + $1.utf16.count }
            ranges.append(start..<start + length)
            start += length + 1
        }
        return ranges
    }

    /// One line of an edit as a row draws it.
    public static func clipped(_ line: String) -> String {
        guard line.utf8.count > lineCharacters, line.count > lineCharacters else { return line }
        return line.prefix(lineCharacters) + "…"
    }
}
