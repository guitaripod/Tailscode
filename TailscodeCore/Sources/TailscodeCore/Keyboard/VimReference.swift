import Foundation

/// Vim's own keys in the prompt box, for the sheet under `?`. Only what the engine answers is here,
/// which `VimReferenceTests` holds it to by pressing every one.
enum VimReference {
    /// One line: the keys as vim writes them, alternatives apart by spaces, and what they do.
    struct Line: Sendable {
        let keys: String
        let title: String
    }

    static var moving: [Line] {
        [
            Line(keys: "h j k l", title: Localized.text("Left, down, up and right")),
            Line(keys: "w b e", title: Localized.text("To the next word, the one before, the end of the word")),
            Line(keys: "0 ^ $", title: Localized.text("Start, first letter and end of the line")),
            Line(keys: "f t F T", title: Localized.text("To a letter on the line, or just short of it")),
            Line(keys: "; ,", title: Localized.text("The same jump again, on or back")),
            Line(keys: "{ }", title: Localized.text("To the paragraph before or after")),
            Line(keys: "gg G", title: Localized.text("First and last line")),
            Line(keys: "%", title: Localized.text("To the bracket that matches")),
            Line(keys: "/ n N", title: Localized.text("Find in the draft, then the next one or the one before")),
            Line(keys: "m '", title: Localized.text("Set a mark, and go back to it")),
        ]
    }

    static var changing: [Line] {
        [
            Line(keys: "d c y", title: Localized.text("Delete, change or copy what the next move covers")),
            Line(keys: "dd cc yy", title: Localized.text("The whole line")),
            Line(keys: "iw a( i\" ip", title: Localized.text("Inside or around a word, brackets, quotes, a paragraph")),
            Line(keys: "x s r ~", title: Localized.text("Delete, rewrite, replace or flip one letter")),
            Line(keys: "p P", title: Localized.text("Paste after or before the caret")),
            Line(keys: "> <", title: Localized.text("Indent and outdent")),
            Line(keys: "gu gU", title: Localized.text("Into small or capital letters")),
            Line(keys: "J", title: Localized.text("Join the line below")),
            Line(keys: "ys cs ds", title: Localized.text("Put quotes or brackets around, change them, take them away")),
            Line(keys: "\"", title: Localized.text("Use the register named by the next letter")),
            Line(keys: ".", title: Localized.text("The last change again")),
            Line(keys: "u ctrl+r", title: Localized.text("Undo and redo")),
        ]
    }

    static var writing: [Line] {
        [
            Line(keys: "i a", title: Localized.text("Write before or after the caret")),
            Line(keys: "I A", title: Localized.text("Write at the start or the end of the line")),
            Line(keys: "o O", title: Localized.text("Write on a new line below or above")),
            Line(keys: "R", title: Localized.text("Write over what is there")),
            Line(keys: "v V", title: Localized.text("Select letters or lines")),
            Line(keys: "gv", title: Localized.text("The last selection again")),
            Line(keys: "enter", title: Localized.text("Send the message")),
            Line(keys: "escape", title: Localized.text("Stop writing, and once more to give the keys back to the app")),
        ]
    }

    /// A command as vim's own help writes one: the letters it needs, then those that may follow.
    struct CommandName: Sendable {
        let least: String
        let whole: String

        init(_ written: String) {
            let parts = written.split(separator: "[", maxSplits: 1)
            least = String(parts[0])
            whole = least + (parts.count > 1 ? String(parts[1].dropLast()) : "")
        }

        /// Whether this is the command, cut anywhere vim lets it be cut, with or without its bang.
        func answers(to typed: String) -> Bool {
            let word = typed.hasSuffix("!") ? String(typed.dropLast()) : typed
            return word.hasPrefix(least) && whole.hasPrefix(word)
        }
    }

    /// What a hand that knows vim types after `:`, and the shortcut that comes closest to it here.
    /// Writing the file has no counterpart: the nearest thing would send an unfinished message.
    static let commands: [(names: [CommandName], does: String)] = [
        (["q[uit]", "clo[se]"], "split.close"), (["sp[lit]"], "split.down"), (["vs[plit]"], "split.right"),
        (["on[ly]"], "split.zoom"), (["new", "ene[w]"], "chat.new"), (["bn[ext]"], "chat.next"),
        (["bp[revious]"], "chat.previous"), (["ls", "buffers"], "chat.filter"), (["ter[minal]"], "pane.terminal"),
        (["se[t]"], "app.settings"), (["h[elp]"], "help.toggle"),
    ].map { names, id in (names.map(CommandName.init), id) }

    /// The same as a section of the sheet, each line naming what it does here.
    static func commandSection(of rows: [KeySheet.Row]) -> KeySheet.Section {
        let title = Localized.text("Vim's names after :")
        return KeySheet.Section(
            title: title,
            rows: commands.compactMap { command in
                guard let row = rows.first(where: { $0.id == command.does }) else { return nil }
                return KeySheet.Row(
                    id: "vim.:\(command.names[0].least)", title: row.title, group: title,
                    legends: command.names.map { KeyLegend(strokes: [[":\($0.least)"]]) }, action: row.action)
            })
    }

    static func sections(on platform: SummonPlatform) -> [KeySheet.Section] {
        [
            (Localized.text("Vim in the prompt box: move"), moving),
            (Localized.text("Vim in the prompt box: change"), changing),
            (Localized.text("Vim in the prompt box: write and select"), writing),
        ].map { title, lines in
            KeySheet.Section(
                title: title,
                rows: lines.map { line in
                    KeySheet.Row(
                        id: "vim.\(line.keys)", title: line.title, group: title,
                        legends: line.keys.split(separator: " ").map { legend(String($0), on: platform) }, action: nil)
                })
        }
    }

    /// Letters pressed one after another are one cap, the way vim writes a command. A key that has a
    /// name or is held with another is drawn as the app draws its own.
    private static func legend(_ keys: String, on platform: SummonPlatform) -> KeyLegend {
        if keys.count > 2, let chords = KeySpec.parse(keys)?.chords { return KeyLegend(chords, on: platform) }
        return KeyLegend(strokes: [[keys]])
    }
}
