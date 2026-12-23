import Foundation
import Testing

@testable import TailscodeCore

/// Runs of keys that a real Neovim was given with vim-surround beside it, and what it left in the
/// buffer. `scripts/vim-oracle.py fixture` writes them, and `fuzz` looks for new ones.
@Suite("Vim against Neovim")
struct VimNeovimTests {
    struct Case: Decodable, Sendable {
        let t: String
        let c: Int
        let k: String
        let clip: String?
        let r: Result
    }

    struct Result: Decodable, Equatable, Sendable {
        var text: String
        var cursor: Int
        var mode: String
        var clipboard: String
        var anchor: Int?

        init(text: String, cursor: Int, mode: String, clipboard: String, anchor: Int?) {
            self.text = text
            self.cursor = cursor
            self.mode = mode
            self.clipboard = clipboard
            self.anchor = anchor
        }

        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            text = try row.decode(String.self)
            cursor = try row.decode(Int.self)
            mode = try row.decode(String.self)
            clipboard = try row.decode(String.self)
            anchor = row.isAtEnd ? nil : try row.decode(Int.self)
        }
    }

    static func cases() throws -> [Case] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/vim.jsonl")
        return try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map {
            try JSONDecoder().decode(Case.self, from: Data($0.utf8))
        }
    }

    @Test("Every recorded run of keys leaves the draft, the caret, the mode and the clipboard Neovim leaves")
    func agreesWithNeovim() throws {
        let cases = try Self.cases()
        #expect(cases.count > 1000)
        for one in cases {
            let ours = Self.play(one)
            #expect(ours == one.r, "\(one.k) on \(one.t.debugDescription) at \(one.c)")
        }
    }

    /// Types a case at an engine the way a prompt box would, with a clipboard beside it.
    static func play(_ one: Case) -> Result {
        let box = VimBox("ab")
        box.type("x")
        box.engine.reset(to: one.t, cursor: one.c, mode: .normal)
        box.text = one.t
        box.cursor = box.engine.document.cursor
        box.clipboard = one.clip
        box.engine.offerClipboard(one.clip ?? "")
        box.type(one.k)
        return Result(
            text: box.text, cursor: box.cursor, mode: box.engine.mode.rawValue, clipboard: box.clipboard ?? "",
            anchor: box.engine.mode.isVisual ? box.engine.text.offset(of: box.engine.anchor) : nil)
    }
}

/// A prompt box with vim in it and no window: the text view's half of the work and a clipboard.
final class VimBox {
    let engine = VimEngine()
    var text: String
    var cursor: Int
    var clipboard: String?
    private(set) var outcomes: [VimOutcome] = []

    init(_ text: String, cursor: Int = 0, mode: VimMode = .normal) {
        self.text = text
        self.cursor = cursor
        engine.reset(to: text, cursor: cursor, mode: mode)
    }

    /// Types keys written the way vim's own mappings are: `diw`, `<Esc>`, `<C-r>`.
    @discardableResult
    func type(_ keys: String) -> VimOutcome? {
        for key in Self.keys(keys) { press(key) }
        return outcomes.last
    }

    func press(_ key: VimKey) {
        if engine.readsClipboard(key) { engine.offerClipboard(clipboard ?? "") }
        let outcome = engine.handle(key, text: text, cursor: cursor)
        switch outcome {
        case .handled:
            text = engine.document.text
            cursor = engine.document.cursor
        case .passThrough: edit(key)
        case .send, .leave: break
        }
        outcomes.append(outcome)
        if let copied = engine.copied { clipboard = copied }
    }

    private func edit(_ key: VimKey) {
        var characters = Array(text)
        if key.isEnter {
            characters.insert("\n", at: cursor)
            cursor += 1
        } else if key.isBackspace {
            guard cursor > 0 else { return }
            characters.remove(at: cursor - 1)
            cursor -= 1
        } else if let named = key.named {
            if named == .delete, cursor < characters.count { characters.remove(at: cursor) }
            cursor = moved(named, in: characters)
        } else if let character = key.character, !key.control {
            characters.insert(character, at: cursor)
            cursor += 1
        }
        text = String(characters)
    }

    /// Where a key that only moves the caret leaves it, as a text view goes by lines.
    private func moved(_ key: VimKey.Named, in characters: [Character]) -> Int {
        let start = (characters[..<cursor].lastIndex(of: "\n") ?? -1) + 1
        let end = characters[cursor...].firstIndex(of: "\n") ?? characters.count
        switch key {
        case .left: return max(0, cursor - 1)
        case .right: return min(characters.count, cursor + 1)
        case .home: return start
        case .end: return end
        case .up:
            guard start > 0 else { return cursor }
            let above = (characters[..<(start - 1)].lastIndex(of: "\n") ?? -1) + 1
            return min(above + cursor - start, start - 1)
        case .down:
            guard end < characters.count else { return cursor }
            let below = characters[(end + 1)...].firstIndex(of: "\n") ?? characters.count
            return min(end + 1 + cursor - start, below)
        case .delete: return cursor
        }
    }

    static func keys(_ words: String) -> [VimKey] {
        var keys: [VimKey] = []
        var rest = Substring(words)
        while let first = rest.first {
            if first == "<", let end = rest.firstIndex(of: ">") {
                let name = rest[rest.index(after: rest.startIndex)..<end]
                if name.first?.isLetter == true, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0 == "-") }) {
                    keys.append(named(String(name)))
                    rest = rest[rest.index(after: end)...]
                    continue
                }
            }
            keys.append(VimKey(character: first))
            rest = rest.dropFirst()
        }
        return keys
    }

    private static func named(_ name: String) -> VimKey {
        switch name {
        case "Esc": VimKey(isEscape: true)
        case "CR": VimKey(isEnter: true)
        case "BS": VimKey(isBackspace: true)
        case "lt": VimKey(character: "<")
        case "Left": VimKey(named: .left)
        case "Right": VimKey(named: .right)
        case "Up": VimKey(named: .up)
        case "Down": VimKey(named: .down)
        case "Home": VimKey(named: .home)
        case "End": VimKey(named: .end)
        case "Del": VimKey(named: .delete)
        default: VimKey(character: name.last, control: name.hasPrefix("C-"))
        }
    }
}
