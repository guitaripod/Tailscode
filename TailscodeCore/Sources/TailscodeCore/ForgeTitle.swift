import Foundation

/// The first line of a clip's words, cut to a title. The board is rebuilt on every key, so this reads
/// only as far into the words as the title shows.
enum ForgeTitle {
    private static let length = 72

    static func of(_ prompt: String) -> String {
        let line = prompt.drop(while: \.isWhitespace).prefix(while: { !$0.isNewline })
        let shown = line.prefix(length + 1)
        guard !shown.isEmpty else { return Localized.text("New video") }
        if shown.count > length, line.dropFirst(length).contains(where: { !$0.isWhitespace }) {
            return String(shown.prefix(length - 1)) + "…"
        }
        return String(shown.prefix(length)).trimmingCharacters(in: .whitespaces)
    }
}
