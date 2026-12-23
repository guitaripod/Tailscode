@preconcurrency import Foundation

func vimKey(_ name: String) -> VimKey {
    switch name {
    case "<Esc>": return VimKey(isEscape: true)
    case "<CR>": return VimKey(isEnter: true)
    case "<BS>": return VimKey(isBackspace: true)
    case "<lt>": return VimKey(character: "<")
    case "<Left>": return VimKey(named: .left)
    case "<Right>": return VimKey(named: .right)
    case "<Up>": return VimKey(named: .up)
    case "<Down>": return VimKey(named: .down)
    case "<Home>": return VimKey(named: .home)
    case "<End>": return VimKey(named: .end)
    case "<Del>": return VimKey(named: .delete)
    default:
        if name.hasPrefix("<C-"), let character = name.dropFirst(3).first { return VimKey(character: character, control: true) }
        return VimKey(character: name.first)
    }
}

/// Where a key that only moves the caret leaves it, as a text view goes by lines: up and down keep
/// the column the first of them set out from.
func moved(_ characters: [Character], _ cursor: Int, _ key: VimKey.Named, _ aim: inout Int?) -> Int {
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
        let column = aim ?? cursor - start
        aim = column
        return min(above + column, start - 1)
    case .down:
        guard end < characters.count else { return cursor }
        let below = characters[(end + 1)...].firstIndex(of: "\n") ?? characters.count
        let column = aim ?? cursor - start
        aim = column
        return min(end + 1 + column, below)
    case .delete: return cursor
    }
}

/// The text view's half: what it does with a key vim lets through.
func edit(_ text: String, _ cursor: Int, _ key: VimKey, _ aim: inout Int?) -> (String, Int) {
    var characters = Array(text)
    var cursor = cursor
    if key.named != .up, key.named != .down { aim = nil }
    if key.isEnter {
        characters.insert("\n", at: cursor)
        cursor += 1
    } else if key.isBackspace {
        if cursor > 0 { characters.remove(at: cursor - 1); cursor -= 1 }
    } else if let named = key.named {
        if named == .delete, cursor < characters.count { characters.remove(at: cursor) }
        cursor = moved(characters, cursor, named, &aim)
    } else if let character = key.character, !key.control {
        characters.insert(character, at: cursor)
        cursor += 1
    }
    return (String(characters), cursor)
}

/// Whether an edit put words of one line on another, rather than only taking whole lines away.
func joins(_ before: String, _ after: String) -> Bool {
    let old = before.split(separator: "\n", omittingEmptySubsequences: false)
    let new = after.split(separator: "\n", omittingEmptySubsequences: false)
    guard new.count < old.count else { return false }
    let top = zip(old, new).prefix { $0 == $1 }.count
    let bottom = zip(old.reversed(), new.reversed()).prefix { $0 == $1 }.count
    return top + bottom < new.count
}

let decoder = JSONDecoder()
struct Case: Decodable { let t: String; let c: Int; let k: [String]; let clip: String? }

while let line = readLine(strippingNewline: true) {
    guard let one = try? decoder.decode(Case.self, from: Data(line.utf8)) else { print("{}"); continue }
    let engine = VimEngine()
    var clipboard = one.clip
    engine.reset(to: "ab", cursor: 0, mode: .normal)
    _ = engine.handle(VimKey(character: "x"), text: "ab", cursor: 0)
    engine.reset(to: one.t, cursor: one.c, mode: .normal)
    engine.offerClipboard(clipboard ?? "")
    var text = one.t
    var cursor = engine.document.cursor
    var left = false
    var sent = false
    var still: [Int] = []
    var rested = text
    var bare = false
    var unturned = false
    var stray = false
    var wraps = false
    var emptied = false
    var joined = false
    var surrounds = false
    var hollow = false
    var lined = false
    var vain = false
    var repeated = false
    var undid: [Int] = []
    var aim: Int?
    for (index, name) in one.k.enumerated() where name != "<Ignore>" {
        let before = text
        defer { joined = joined || joins(before, text) }
        defer {
            if !engine.mode.types, !engine.mode.isVisual, engine.command.isIdle {
                if text == rested { still.append(index) }
                rested = text
            }
        }
        let key = vimKey(name)
        if text.isEmpty, !engine.mode.types, "dcDCSsxXR".contains(name) || engine.mode.isVisual && "pPyY".contains(name) { bare = true }
        if name == ".", let shape = engine.lastChange?.visual, shape.toLineEnd, shape.lines == 0, engine.cursor.column > 1 { stray = true }
        if !engine.mode.types, engine.command.op == nil, engine.command.wait == nil, name == "u" || name == "<C-r>" { undid.append(index) }
        let takes = !engine.mode.types && ([.delete, .change, .yank].contains(engine.command.op) || "xXDCYs".contains(name)
            || engine.mode.isVisual && "ydc".contains(name))
        defer { if takes, engine.command.isIdle, engine.copied == nil { emptied = true } }
        defer { if name == ".", engine.copied == nil { repeated = true } }
        if engine.mode.types {
            if key.isEnter { stray = true }
            if key.named == .delete, cursor == text.count { vain = true }
        } else {
            if key.isEnter, engine.mode.isVisual, engine.command.wait == .replace { stray = true }
            if name == "U" && !engine.mode.isVisual || name == "?" && engine.command.isIdle { stray = true }
            if key.control && name != "<C-r>" { stray = true }
        }
        if case .surround = engine.command.wait { surrounds = true }
        if case .insertRegister = engine.command.wait, let register = key.character,
            let content = engine.registers.content(of: register), content.isLines || content.lines.count > 1 { lined = true }
        if name == "s", engine.command.op == .yank, engine.text.lines[engine.cursor.line].isEmpty { hollow = true }
        if name == "V", engine.mode == .normal, engine.command.op == nil, engine.command.wait == nil, engine.command.count != nil,
            engine.lastShape == nil { stray = true }
        if name == "S", engine.command.wait == nil, engine.mode.isVisual || engine.command.op == .yank || engine.command.op == .change {
            wraps = true
        }
        if engine.mode.isVisual, engine.command.wait == nil, "pP".contains(name), let register = engine.command.register,
            engine.registers.content(of: register) == nil { stray = true }
        defer { if name == ".", text == before { unturned = true } }
        let turns = [.lower, .upper, .toggle, .rotate].contains(engine.command.op)
        defer { if turns, engine.command.isIdle, text == before { unturned = true } }
        let isBorrowed = engine.borrowed != nil
        defer { if isBorrowed, engine.mode.types, text == before { still.append(index) } }
        if engine.readsClipboard(key) { engine.offerClipboard(clipboard ?? "") }
        switch engine.handle(key, text: text, cursor: cursor) {
        case .handled:
            text = engine.document.text
            cursor = engine.document.cursor
        case .passThrough: (text, cursor) = edit(text, cursor, key, &aim)
        case .send: sent = true
        case .leave: left = true
        }
        if let copied = engine.copied { clipboard = copied }
        if case .surround(.wrap(.characters(let start, let end))) = engine.command.wait, start >= end { hollow = true }
    }
    var out: [String: Any] = ["t": text, "c": cursor, "m": engine.mode.rawValue, "p": engine.pending, "clip": clipboard ?? ""]
    if engine.mode.isVisual { out["v"] = engine.text.offset(of: engine.anchor) }
    out["still"] = still
    out["wraps"] = wraps
    out["emptied"] = emptied
    out["joined"] = joined
    out["surrounds"] = surrounds
    out["hollow"] = hollow
    out["lined"] = lined
    out["vain"] = vain
    out["repeated"] = repeated
    out["undid"] = undid
    out["bare"] = bare
    out["unturned"] = unturned
    out["stray"] = stray || sent
    if left { out["left"] = true }
    if sent { out["sent"] = true }
    let data = try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
    FileHandle.standardOutput.write(data + Data([10]))
}
