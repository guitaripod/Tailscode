import Foundation
import Testing

@testable import TailscodeCore

@Suite("Keys that step aside, and what follows a first key")
struct KeyStandingTests {
    private let shipped = ShortcutSet.build(overrides: [:])

    private func chords(_ spec: String) -> [KeyChord] { KeySpec.parse(spec)!.chords }

    @Test("Every shipped key reaches its own action in every context it is written for")
    func shippedKeysReach() {
        #expect(shipped.issues.isEmpty, "\(shipped.issues)")
        for binding in shipped.bindings {
            for context in binding.contexts {
                let waits = ShortcutRegistry.definition(binding.id)!.approval
                #expect(
                    shipped.leads(binding.chords, to: binding.action, context: context, awaitingApproval: waits),
                    "\(binding.id) on \(KeySpec.display(binding.chords)) in \(context)")
            }
        }
    }

    @Test("A key the person gave away is theirs, and the action that shipped with it says nothing")
    func shippedKeyStepsAside() {
        let set = ShortcutSet.build(overrides: ["chat.next": ["s"]])
        #expect(set.issues.isEmpty)
        #expect(set.leads(chords("s"), to: .selectNext, context: .normal))
        #expect(set.leads(chords("ctrl+shift+s"), to: .showHints, context: .normal))
        #expect(set.effective["hints.show"] == [KeySpec.display(chords("ctrl+shift+s"))])
        #expect(ShortcutBindings(overrides: ["chat.next": ["s"]]).keys(for: "hints.show") == ["ctrl+shift+s"])
    }

    @Test("A chat's own key does to every marked one what their bar offers, and never the opposite of its word")
    func chatKeysReachTheMarkedOnes() {
        for (archived, saved, unread) in [(false, false, true), (true, true, false), (true, false, true)] {
            let offered = BulkChatAction.offered(archived: archived, saved: saved, unread: unread)
            #expect(BulkChatAction.verb(for: .archiveSelected, among: offered) == (archived ? .unarchive : .archive))
            #expect(BulkChatAction.verb(for: .toggleSaved, among: offered) == (saved ? .unsave : .save))
            #expect(BulkChatAction.verb(for: .toggleUnreadSelected, among: offered) == (unread ? .markRead : .markUnread))
            #expect(BulkChatAction.verb(for: .deleteSelected, among: offered) == .delete)
            #expect(BulkChatAction.verb(for: .renameSelected, among: offered) == nil)
        }
        #expect(BulkChatAction.verb(for: .deleteSelected, among: []) == nil)
        #expect(BulkChatAction.allCases.compactMap(\.shortcut).allSatisfy { ShortcutRegistry.definition($0) != nil })
    }

    @Test("A chord held with Shift is never written as the one without it, whichever keyboard it is")
    func everyChordIsWrittenApart() {
        for (plain, shifted) in [("ctrl+d", "ctrl+shift+d"), ("j", "J"), ("alt+s", "alt+shift+s"), ("ctrl+w h", "ctrl+w H")] {
            #expect(KeySpec.display(chords(plain)) != KeySpec.display(chords(shifted)))
        }
        var seen: [String: String] = [:]
        for binding in ShortcutSet.build(overrides: [:]).bindings {
            let spec = KeySpec.spec(binding.chords)
            let written = KeySpec.display(binding.chords)
            #expect(seen[written, default: spec] == spec, "\(written) is both \(seen[written] ?? "") and \(spec)")
            seen[written] = spec
        }
    }

    @Test("A key given away takes every shipped sequence it would hide with it, and the other way round")
    func sequencesStepAside() {
        let onG = ShortcutSet.build(overrides: ["chat.filter": ["g"]])
        #expect(onG.issues.isEmpty)
        #expect(onG.leads(chords("g"), to: .search, context: .normal))
        #expect(onG.effective["scroll.top"] == [KeySpec.display(chords("home"))])
        #expect(onG.effective["app.usage"] == [])
        let behindS = ShortcutSet.build(overrides: ["app.usage": ["s q"]])
        #expect(behindS.issues.isEmpty)
        #expect(behindS.leads(chords("s q"), to: .openUsage, context: .normal))
        #expect(!behindS.leads(chords("s"), to: .showHints, context: .normal))
    }

    @Test("A key kept to typing leaves the same key alone where nothing is typed")
    func contextsAreWeighed() {
        let set = ShortcutSet.build(overrides: ["composer.send": ["insert:ctrl+shift+s"]])
        #expect(set.leads(chords("s"), to: .showHints, context: .normal))
        #expect(set.leads(chords("ctrl+shift+s"), to: .send, context: .insert))
    }

    @Test("Two keys the person wrote themselves that cannot both be reached are still said")
    func ownClashIsSaid() {
        let set = ShortcutSet.build(overrides: ["chat.filter": ["g"], "scroll.top": ["g g"]])
        #expect(set.issues.count == 1)
    }

    @Test("A decision's letters and the app's letters never push each other out")
    func approvalsStandApart() {
        let set = ShortcutSet.build(overrides: ["chat.next": ["y"]])
        #expect(set.effective["approve.once"] == ["y"])
        #expect(set.effective["chat.copyID"] == [])
        let decided = ShortcutSet.build(overrides: ["approve.once": ["b"]])
        #expect(decided.effective["chat.save"] == ["b"])
    }

    @Test("Two decisions written on one letter by hand are said, and the letter keeps the milder one")
    func decisionsNeverShareALetter() throws {
        let set = ShortcutSet.build(overrides: ["approve.once": ["b"], "approve.always": ["b"]])
        let letter = try #require(chords("b").first)
        #expect(set.resolve(letter, context: .normal, pending: [], awaitingApproval: true) == .run(.allowOnce))
        #expect(set.effective["approve.once"] == ["b"])
        #expect(set.effective["approve.always"] == [])
        #expect(set.issues.count == 1)
    }

    @Test("A decision bound to a chord answers to it")
    func decisionsTakeChords() throws {
        let set = ShortcutSet.build(overrides: ["approve.once": ["ctrl+y"]])
        let chord = try #require(chords("ctrl+y").first)
        #expect(set.resolve(chord, context: .normal, pending: [], awaitingApproval: true) == .run(.allowOnce))
        #expect(set.resolve(chord, context: .insert, pending: [], awaitingApproval: true) != .run(.allowOnce))
    }

    @Test("A key that lost its fight is not written anywhere as one that works")
    func onlyWorkingKeysAreWritten() {
        let set = ShortcutSet.build(overrides: ["chat.next": ["x"], "chat.previous": ["x", "ctrl+x"]])
        #expect(set.effective["chat.next"] == ["x"])
        #expect(set.effective["chat.previous"] == [KeySpec.display(chords("ctrl+x"))])
    }

    @Test("The keypad's keys are the keys they are labelled as", arguments: [
        (0xFFB1, "1"), (0xFFB9, "9"), (0xFFAF, "/"), (0xFFAB, "+"), (0xFFAD, "-"), (0xFF8D, "enter"), (0xFF97, "up"),
        (0xFF99, "down"), (0xFF96, "left"), (0xFF98, "right"), (0xFF95, "home"), (0xFF9C, "end"), (0xFF9A, "pageup"),
        (0xFF9B, "pagedown"), (0xFF9F, "delete"),
    ] as [(UInt32, String)])
    func keypad(_ keyval: UInt32, _ spec: String) throws {
        let pressed = try #require(KeyChord.canonical(keyval: keyval, state: 0))
        #expect([pressed] == chords(spec))
    }

    @Test("What follows a first key lists each action once with every key it is on")
    func continuations() throws {
        let after = shipped.continuations(after: chords("ctrl+w"), context: .normal)
        #expect(Set(after.map(\.id)).count == after.count)
        #expect(after.count > 20)
        let left = try #require(after.first { $0.id == "split.focusLeft" })
        #expect(left.chords == chords("h left"))
        #expect(left.action == .focusSplit(.left))
        #expect(shipped.continuations(after: chords("ctrl+w"), context: .insert).isEmpty)
        #expect(shipped.continuations(after: [], context: .normal).isEmpty)
        #expect(shipped.continuations(after: chords("g"), context: .normal).map(\.id).contains("scroll.top"))
    }

    @Test("The card under a first key keeps every line whole and in order, however little room it has")
    func cardColumns() {
        let lines = (0..<24).map { KeyCardGrid.Line(keys: 40 + Double($0 % 3) * 30, title: 120 + Double($0 % 7) * 25) }
        var before = 5
        for room in [2000.0, 1300, 900, 500, 200, 0] {
            let columns = KeyCardGrid.columns(lines, in: room, apart: 28, inside: 10)
            #expect(columns.flatMap(Array.init) == Array(lines.indices))
            #expect(columns.count <= before)
            before = columns.count
            let width = columns.reduce(0) { $0 + lines[$1].map(\.keys).max()! + 10 + lines[$1].map(\.title).max()! + 28 } - 28
            #expect(width <= room || columns.count == 1, "\(room): \(width)")
        }
        #expect(before == 1)
        #expect(KeyCardGrid.columns(Array(lines.prefix(5)), in: 2000, apart: 28, inside: 10) == [0..<5])
        #expect(KeyCardGrid.columns(Array(lines.prefix(13)), in: 2000, apart: 28, inside: 10) == [0..<7, 7..<13])
        #expect(KeyCardGrid.columns([], in: 2000, apart: 28, inside: 10).isEmpty)
    }

    @Test("The quickest key is the one with the least to press among those that work from here")
    func quickest() {
        let letters = shipped.quickest("view.agents") { shipped.leads($0, to: .toggleAgents, context: .normal) }
        #expect(letters.map(KeySpec.display) == "g a")
        let typing = shipped.quickest("view.agents") { shipped.leads($0, to: .toggleAgents, context: .insert) }
        #expect(typing == chords("ctrl+shift+a"))
        #expect(shipped.quickest("chat.next") { shipped.leads($0, to: .selectNext, context: .insert) } == nil)
        let deciding = shipped.quickest("chat.new") {
            shipped.leads($0, to: .newChat, context: .normal, awaitingApproval: true)
        }
        #expect(deciding == nil)
    }

    @Test("A letter pressed alone is written small, and one held with Shift says so")
    func capsAreUnambiguous() {
        #expect(chords("j")[0].caps(on: .linux) == ["j"])
        #expect(chords("J")[0].caps(on: .linux) == ["Shift", "J"])
        #expect(chords("J")[0].caps(on: .apple) == ["⇧", "J"])
        #expect(chords("ctrl+b")[0].caps(on: .linux) == ["Ctrl", "B"])
        #expect(chords("ctrl+shift+a")[0].shortCap(on: .linux) == "^⇧A")
        #expect(chords("ctrl+alt+a")[0].shortCap(on: .linux) == "^Alt+A")
        #expect(chords("ctrl+shift+a")[0].shortCap(on: .apple) == "⌃⇧A")
        #expect(chords("g")[0].shortCap(on: .linux) == "g")
    }
}

@Suite("The key sheet")
struct KeySheetTests {
    private let sheet = KeySheet(keys: .build(overrides: [:]), vim: true, platform: .linux)

    private func rows(_ sections: [KeySheet.Section]) -> [KeySheet.Row] { sections.flatMap(\.rows) }

    @Test("At rest it shows every action that has a key, and none that has not")
    func restingShowsWhatIsBound() {
        let shown = rows(sheet.sections)
        #expect(shown.allSatisfy { !$0.legends.isEmpty })
        for binding in ShortcutSet.build(overrides: [:]).bindings {
            let action = binding.action
            if case .preset = action { continue }
            if case .openChat = action { continue }
            #expect(shown.contains { $0.action == action }, "\(binding.id)")
        }
        #expect(!shown.contains { $0.action == .pinSplit })
    }

    @Test("Nine numbered actions on nine keys are one row, and lose it as soon as one key moves")
    func numbersFold() throws {
        let presets = rows(sheet.sections).filter { $0.id.hasPrefix("composer.preset") && $0.action == nil }
        #expect(presets.count == 1)
        #expect(presets.first?.legends == [KeyLegend(strokes: [["Ctrl", "Alt", "1"]], through: "9")])
        let chats = try #require(rows(sheet.sections).first { $0.id == "chat.open1" })
        #expect(chats.legends == [KeyLegend(strokes: [["1"]], through: "9")])
        let moved = KeySheet(keys: .build(overrides: ["composer.preset5": ["f5"]]), vim: false, platform: .linux)
        let split = rows(moved.sections).filter { $0.id.hasPrefix("composer.preset") && $0.action == nil }
        #expect(split.map { $0.legends.first?.through } == ["4", "9"])
        #expect(rows(moved.sections).contains { $0.action == .preset(5) })
    }

    @Test("Everything is found by name, whether or not a key is on it")
    func foundByName() {
        #expect(sheet.found("pause").first?.action == .parkSplit)
        #expect(sheet.found("split right").first?.action == .splitPane(.horizontal))
        #expect(sheet.found("  ARCHIVE  ").first?.action == .archiveSelected)
        #expect(sheet.found("chapter").isEmpty == sheet.found("chaptér").isEmpty)
        #expect(sheet.found("no such thing here").isEmpty)
        #expect(sheet.found("").isEmpty)
        #expect(sheet.found("preset").isEmpty || sheet.found("preset").allSatisfy { $0.action != nil })
        #expect(sheet.found("pinned model and level 5").first?.action == .preset(5))
    }

    @Test("A key typed as it is written finds what is on it")
    func foundByKey() {
        #expect(sheet.found("ctrl+w v").first?.action == .splitPane(.horizontal))
        #expect(sheet.found("g c").first?.action == .showChapters)
        #expect(sheet.found("J").first?.action == .selectNext)
        #expect(sheet.found("j").first?.action == .scrollDown)
        #expect(sheet.found("Ctrl+B").first?.action == .toggleSidebar)
        #expect(sheet.found("?").first?.action == .toggleHelp)
    }

    @Test("Vim's keys are there only while the prompt box speaks vim")
    func vimIsOptional() {
        let plain = KeySheet(keys: .build(overrides: [:]), vim: false, platform: .linux)
        #expect(sheet.sections.count == plain.sections.count + 4)
        #expect(plain.found("undo").allSatisfy { $0.action != nil })
        #expect(sheet.found("undo").contains { $0.id.hasPrefix("vim.") })
    }

    @Test("Columns keep the order and are as even as whole sections allow")
    func columnsAreEven() {
        for count in 1...5 {
            let grid = KeySheetGrid(sheet.sections, columns: count)
            #expect(grid.columns.count <= count)
            #expect(grid.columns.flatMap { $0 } == sheet.sections)
            let heights = grid.columns.map { $0.reduce(0) { $0 + $1.rows.count + 2 } }
            let tallest = sheet.sections.map { $0.rows.count + 2 }.max()!
            let even = Double(heights.reduce(0, +)) / Double(count)
            #expect(Double(heights.max()!) <= max(Double(tallest), even * 1.6), "\(count): \(heights)")
        }
        #expect(KeySheetGrid([], columns: 3).step(.down, from: nil) == nil)
    }

    @Test("The arrow keys reach every row that does something, no other, and never leave the sheet")
    func arrowsReachEverything() {
        let grid = KeySheetGrid(sheet.sections, columns: 4)
        var reached: Set<KeySheetGrid.Place> = []
        var edge = [grid.step(.down, from: nil)!]
        while let place = edge.popLast() {
            guard reached.insert(place).inserted else { continue }
            #expect(grid.row(at: place)?.action != nil)
            for step in [KeySheetGrid.Step.up, .down, .left, .right] {
                if let next = grid.step(step, from: place) { edge.append(next) }
            }
        }
        #expect(reached.count == rows(sheet.sections).filter { $0.action != nil }.count)
        let start = grid.step(.down, from: nil)!
        #expect(grid.step(.up, from: start) == start)
        #expect(grid.step(.left, from: start) == start)
    }

    @Test("A row found away from its heading says which one it stands under")
    func foundRowsNameTheirHeading() {
        for section in sheet.sections {
            for row in section.rows { #expect(row.group == section.title, "\(row.id)") }
        }
        #expect(sheet.found("undo").contains { $0.action == nil && !$0.group.isEmpty })
    }
}

@Suite("Hint letters and where caps go")
struct KeyHintsTests {
    private func chord(_ letter: Character, shift: Bool = false, control: Bool = false) -> KeyChord {
        KeyChord(keyval: letter.unicodeScalars.first!.value, control: control, shift: shift, alt: false)
    }

    @Test("No label begins another, all differ, and one letter is enough for as long as it can be")
    func labelsArePrefixFree() {
        for count in [0, 1, 25, 26, 27, 51, 52, 60, 200, 676, 677, 900] {
            let labels = KeyHints(count: count).labels
            #expect(labels.count == count)
            #expect(Set(labels).count == count)
            let all = Set(labels)
            for label in labels {
                for length in 1..<max(label.count, 1) {
                    #expect(!all.contains(String(label.prefix(length))), "\(count): \(label)")
                }
            }
            #expect(labels.map(\.count).max() ?? 1 <= (count <= 26 ? 1 : count <= 676 ? 2 : 3))
        }
        #expect(KeyHints(count: 60).labels.filter { $0.count == 1 }.count == 24)
        #expect(KeyHints(count: 4).labels == ["a", "s", "d", "f"])
    }

    @Test("Every label presses its own control, and Shift on the last letter asks for the menu")
    func everyLabelLands() {
        let count = 120
        for (index, label) in KeyHints(count: count).labels.enumerated() {
            var hints = KeyHints(count: count)
            for letter in label.dropLast() { #expect(hints.press(chord(letter)) == .narrowed) }
            var menu = hints
            #expect(hints.press(chord(label.last!)) == .chosen(index, menu: false))
            #expect(menu.press(chord(label.last!, shift: true)) == .chosen(index, menu: true))
        }
    }

    @Test("A slip changes nothing, a letter can be taken back, and any other key puts them away")
    func slipsAndLeaving() {
        var hints = KeyHints(count: 40)
        let opened = hints.labels.first { $0.count == 2 }!
        #expect(hints.press(chord(opened.first!)) == .narrowed)
        #expect(hints.labels.indices.filter(hints.remains).allSatisfy { hints.labels[$0].hasPrefix(hints.typed) })
        let missing = "abcdefghijklmnopqrstuvwxyz".first { letter in
            !hints.labels.contains(hints.typed + String(letter))
        }
        if let missing { #expect(hints.press(chord(missing)) == .ignored) }
        #expect(hints.press(KeyChord(keyval: Keymap.backspace, control: false, shift: false, alt: false)) == .narrowed)
        #expect(hints.typed == "")
        for keyval in [Keymap.backspace, Keymap.escape, Keymap.enter, Keymap.tab, Keymap.down, 0x20, 0x31] {
            var left = hints
            #expect(left.press(KeyChord(keyval: keyval, control: false, shift: false, alt: false)) == .left)
        }
        #expect(hints.press(chord("a", control: true)) == .left)
    }

    @Test("A key that stands on a control chooses it, and begins no other label")
    func writtenLetters() {
        for others in [0, 3, 22, 23, 24, 60, 300, 600] {
            var written: [Character?] = Array(repeating: nil, count: others)
            written.insert("y", at: others / 2)
            written.append("a")
            written.insert("n", at: 0)
            let labels = KeyHints(written: written).labels
            #expect(labels.count == written.count && Set(labels).count == labels.count)
            for (index, letter) in written.enumerated() {
                guard let letter else {
                    #expect(!labels[index].isEmpty && !labels[index].contains { "yan".contains($0) })
                    continue
                }
                var hints = KeyHints(written: written)
                #expect(labels[index] == String(letter))
                #expect(hints.press(chord(letter)) == .chosen(index, menu: false))
            }
        }
    }

    @Test("A letter that stands on two controls chooses neither, nor anything else")
    func writtenTwice() {
        var hints = KeyHints(written: ["y", nil, "y", nil, "n"])
        #expect(hints.labels == ["a", "s", "d", "f", "n"])
        #expect(hints.press(chord("y")) == .ignored)
        #expect(hints.press(chord("n")) == .chosen(4, menu: false))
        #expect(KeyHints(written: ["Y", nil]).labels == ["y", "a"])
    }

    @Test("Letters written on everything still leave some for the rest")
    func everyLetterWritten() {
        let written: [Character?] = "abcdefghijklmnopqrstuvwxyz".map { $0 } + [nil, nil, nil]
        let labels = KeyHints(written: written).labels
        #expect(labels.allSatisfy { !$0.isEmpty } && Set(labels).count == written.count)
    }

    @Test("Letters find what they were on when it has been drawn again, and never another of its kind")
    func lettersFindTheirBearers() {
        func row(_ chat: String, _ words: String) -> KeyHints.Bearer { .init(kind: "Row", name: words, home: chat) }
        func button(_ chat: String?, _ words: String) -> KeyHints.Bearer { .init(kind: "Button", name: words, home: chat) }
        let gone = [row("a", "Fix the build · working"), button("a", "Archive"), row("b", "Release notes"), button(nil, "Copy")]
        let found = [
            row("b", "Release notes"), button("b", "Archive"), button("a", "Archive"), row("a", "Fix the build · needs you"),
            button(nil, "Copy"),
        ]
        #expect(KeyHints.find(gone, among: found) == [3, 2, 0, 4])
        #expect(KeyHints.find(gone, among: []) == [nil, nil, nil, nil])
        #expect(KeyHints.find([button(nil, "Copy")], among: [button(nil, "Copy"), button(nil, "Copy")]) == [nil])
        #expect(KeyHints.find([button(nil, "Send")], among: [button(nil, "Stop")]) == [nil])
        #expect(KeyHints.find([row("a", "One")], among: [row("b", "One")]) == [nil])
        #expect(KeyHints.find([button("a", "Pin"), button("a", "Save")], among: [button("a", "Pin"), button("a", "Unsave")]) == [0, 1])
        #expect(KeyHints.find([button("a", "Pin"), button("a", "Save")], among: [button("a", "Unpin"), button("a", "Unsave")]) == [nil, nil])
    }

    @Test("Controls are read line by line, the ones that need letters the most first")
    func readingOrder() {
        let frames = [
            SplitRect(x: 200, y: 4, width: 30, height: 30), SplitRect(x: 10, y: 8, width: 30, height: 30),
            SplitRect(x: 10, y: 100, width: 300, height: 40), SplitRect(x: 100, y: 2, width: 30, height: 36),
        ]
        #expect(KeyHints.order(frames, turns: [.first, .first, .first, .first]) == [1, 3, 0, 2])
        #expect(KeyHints.order(frames, turns: [.first, .keyed, .first, .first]) == [3, 0, 2, 1])
        #expect(KeyHints.order(frames, turns: [.frame, .keyed, .detail, .first]) == [3, 2, 1, 0])
        #expect(KeyHints.order([], turns: []).isEmpty)
    }

    /// A header of icon buttons, a column of rows, a composer of pills and a wide field, at the
    /// sizes the app draws them.
    private var window: (bounds: SplitRect, controls: [SplitRect]) {
        var controls = (0..<9).map { SplitRect(x: 8 + Double($0) * 38, y: 6, width: 34, height: 34) }
        controls += (0..<14).map { SplitRect(x: 0, y: 60 + Double($0) * 48, width: 300, height: 46) }
        controls += (0..<8).map { SplitRect(x: 330 + Double($0) * 36, y: 770, width: 30, height: 26) }
        controls.append(SplitRect(x: 320, y: 720, width: 900, height: 44))
        return (SplitRect(x: 0, y: 0, width: 1280, height: 800), controls)
    }

    private func touches(_ one: SplitRect, _ other: SplitRect) -> Bool {
        one.x <= other.maxX && one.maxX >= other.x && one.y <= other.maxY && one.maxY >= other.y
    }

    private func covers(_ one: SplitRect, _ other: SplitRect) -> Bool {
        one.x < other.maxX && one.maxX > other.x && one.y < other.maxY && one.maxY > other.y
    }

    @Test("Caps lie inside the window, touch their control, and never cover one another")
    func capsAreClear() {
        for style in [KeyCapLayout.Style.hint, .key, .number] {
            for width in [14.0, 22, 34] {
                let (bounds, controls) = window
                let caps = controls.map {
                    KeyCapLayout.Cap(KeyCapLayout.Size(width: width, height: 16), on: $0, style: style)
                }
                let spots = KeyCapLayout.place(caps, in: bounds)
                #expect(spots.count == controls.count)
                for (index, spot) in spots.enumerated() {
                    #expect(spot.x >= 1 && spot.y >= 1 && spot.maxX <= bounds.maxX - 1 && spot.maxY <= bounds.maxY - 1)
                    #expect(touches(spot, controls[index]), "\(style) \(index)")
                    for other in spots[..<index] {
                        #expect(!covers(spot, other), "\(style) at \(width): \(index) covers another")
                    }
                }
            }
        }
    }

    @Test("A key finds the clear spot around its control, and gives up words before another key")
    func capsLeaveWordsAlone() {
        let bounds = SplitRect(x: 0, y: 0, width: 400, height: 300)
        let size = KeyCapLayout.Size(width: 16, height: 14)
        let row = SplitRect(x: 0, y: 100, width: 300, height: 40)
        let age = SplitRect(x: 270, y: 112, width: 26, height: 14)
        let clear = KeyCapLayout.place([.init(size, on: row, style: .key)], in: bounds, around: .init(words: [age]))[0]
        #expect(!covers(clear, age) && touches(clear, row))
        let pill = SplitRect(x: 100, y: 200, width: 50, height: 26)
        let words = SplitRect(x: 110, y: 206, width: 30, height: 14)
        let below = KeyCapLayout.place([.init(size, on: pill, style: .key)], in: bounds, around: .init(words: [words]))[0]
        #expect(!covers(below, words) && touches(below, pill))
        let icon = SplitRect(x: 10, y: 10, width: 30, height: 30)
        let everywhere = [SplitRect(x: 0, y: 0, width: 400, height: 300)]
        let two = KeyCapLayout.place(
            [.init(size, on: icon, style: .key), .init(size, on: icon, style: .key)], in: bounds,
            around: .init(words: everywhere))
        #expect(!covers(two[0], two[1]))
    }

    @Test("A key with nowhere to stand but on words is left out, and a number of a list never is")
    func noRoomNoCap() {
        let window = SplitRect(x: 0, y: 0, width: 120, height: 20)
        let control = SplitRect(x: 40, y: 0, width: 40, height: 20)
        let size = KeyCapLayout.Size(width: 30, height: 14)
        let caps = [KeyCapLayout.Style.key, .number].map { KeyCapLayout.Cap(size, on: control, style: $0) }
        #expect(KeyCapLayout.placeClear([caps[0]], in: window, around: .init(words: [window])) == [nil])
        #expect(KeyCapLayout.placeClear([caps[1]], in: window, around: .init(words: [window]))[0] != nil)
        let beside = KeyCapLayout.placeClear([caps[0]], in: window, around: .init(words: [control]))[0]
        #expect(beside.map { KeyCapLayout.covered($0, by: [control]) } == 0)
    }

    @Test("A key keeps off the control beside its own while there is anywhere else, and may lie on the row its own is in")
    func capsKeepToTheirOwn() {
        let bounds = SplitRect(x: 0, y: 0, width: 400, height: 300)
        let clear = SplitRect(x: 300, y: 40, width: 70, height: 24)
        let word = SplitRect(x: 312, y: 45, width: 46, height: 14)
        let below = SplitRect(x: 200, y: 66, width: 180, height: 28)
        let row = SplitRect(x: 0, y: 30, width: 390, height: 36)
        let cap = KeyCapLayout.Cap(KeyCapLayout.Size(width: 26, height: 14), on: clear, style: .key)
        let near = KeyCapLayout.place([cap], in: bounds, around: .init(words: [word]))[0]
        #expect(covers(near, below) && !covers(near, word))
        let spot = KeyCapLayout.place([cap], in: bounds, around: .init(words: [word], controls: [clear, below, row]))[0]
        #expect(!covers(spot, below) && !covers(spot, word) && touches(spot, clear))
        let around = [
            SplitRect(x: 0, y: 0, width: 400, height: 40), SplitRect(x: 0, y: 64, width: 400, height: 40),
            SplitRect(x: 0, y: 40, width: 300, height: 24), SplitRect(x: 370, y: 40, width: 30, height: 24),
        ]
        let hemmedIn = KeyCapLayout.placeClear([cap], in: bounds, around: .init(words: [word], controls: around))[0]
        #expect(hemmedIn.map { !covers($0, word) } == true, "a neighbour is no reason to go without")
    }

    @Test("A key on a wide control with words at both ends stands in the gap between them")
    func gapInTheMiddle() {
        let window = SplitRect(x: 0, y: 0, width: 420, height: 60)
        let control = SplitRect(x: 0, y: 20, width: 420, height: 40)
        let words = [
            SplitRect(x: 0, y: 20, width: 160, height: 40), SplitRect(x: 290, y: 20, width: 130, height: 40),
        ]
        let cap = KeyCapLayout.Cap(KeyCapLayout.Size(width: 24, height: 14), on: control, style: .key)
        let spot = KeyCapLayout.place([cap], in: window, around: .init(words: words))[0]
        #expect(spot.x >= 160 && spot.maxX <= 290)
    }

    @Test("What a sheet hides is nothing a key keeps off, and what sticks out from under it still is")
    func sheetsHideTheirGround() {
        let sheet = SplitRect(x: 100, y: 100, width: 200, height: 150)
        let xs = [20.0, 100, 140, 260, 300, 340], ys = [40.0, 100, 160, 220, 250, 280]
        for x in xs {
            for y in ys {
                for width in [30.0, 80, 320] {
                    for height in [20.0, 90, 260] {
                        let word = SplitRect(x: x, y: y, width: width, height: height)
                        var ground = KeyCapLayout.Ground(words: [word], controls: [word])
                        ground.hide(under: sheet)
                        #expect(ground.words == ground.controls)
                        #expect(ground.words.allSatisfy { KeyCapLayout.covered($0, by: [sheet]) == 0 })
                        let left = ground.words.reduce(0) { $0 + $1.width * $1.height }
                        #expect(abs(left + KeyCapLayout.covered(word, by: [sheet]) - width * height) < 0.001)
                        #expect(ground.words.allSatisfy { covers($0, word) && $0.x >= x && $0.maxX <= x + width })
                    }
                }
            }
        }
    }

    @Test("The numbers of a list stand in one line down its side")
    func numbersLineUp() {
        let rows = (0..<9).map { SplitRect(x: 6, y: 200 + Double($0) * 44, width: 300, height: 42) }
        let ages = rows.map { SplitRect(x: 280, y: $0.y + 20, width: 24, height: 14) }
        let caps = rows.map { KeyCapLayout.Cap(.init(width: 14, height: 14), on: $0, style: .number) }
        let spots = KeyCapLayout.place(caps, in: SplitRect(x: 0, y: 0, width: 1000, height: 800), around: .init(words: ages))
        #expect(Set(spots.map(\.x)).count == 1)
        #expect(zip(spots, rows).allSatisfy { abs(($0.y - $1.y) - (spots[0].y - rows[0].y)) < 0.001 })
    }

    @Test("and go on doing so when one row is taller than the rest, with a picture where another has room")
    func numbersLineUpByPictures() {
        let rows = [SplitRect(x: 0, y: 100, width: 280, height: 57)]
            + (0..<8).map { SplitRect(x: 0, y: 157 + Double($0) * 41, width: 280, height: 41) }
        let faces = rows.enumerated().map { index, row in
            SplitRect(x: 15, y: row.y + (index == 0 ? 0 : 6), width: 30, height: index == 0 ? 32 : 30)
        }
        let caps = rows.map { KeyCapLayout.Cap(.init(width: 14, height: 14), on: $0, style: .number) }
        let window = SplitRect(x: 0, y: 0, width: 1000, height: 800)
        let spots = KeyCapLayout.placeClear(caps, in: window, around: .init(words: faces)).compactMap { $0 }
        #expect(spots.count == rows.count && Set(spots.map(\.x)).count == 1)
        #expect(zip(spots, rows).allSatisfy { abs($0.midY - $1.midY) < 0.001 })
        #expect(spots.allSatisfy { KeyCapLayout.covered($0, by: faces) == 0 })
    }
}

@Suite("Vim's lines on the sheet")
struct VimReferenceTests {
    private let words = "one (two) three\nsay \"four\" five\n\nsix seven"

    /// What has to be there before some of the keys have anything to do.
    private let ground = [
        ";": "0ff", ",": "0ff;", "'": "maw", "%": "gg0f(", "a(": "gg0fw", "n": "gg/e<CR>", "N": "/e<CR>",
        ".": "x", "u": "x", "ctrl+r": "xu", "p": "x", "P": "x", "<": ">>", "gv": "vl<Esc>",
    ]

    /// Presses the keys a line names from the middle of a draft, and says whether the box did
    /// anything with them.
    private func answers(_ keys: String) -> Bool {
        let box = VimBox(words, cursor: 22)
        if let ground = ground[keys] { box.type(ground) }
        let before = box.reading
        let press = ["ctrl+r": "<C-r>", "enter": "<CR>", "escape": "<Esc>", ">": ">>", "<": "<<"][keys] ?? keys
        let isObject = keys.count == 2 && "ia".contains(keys.first!)
        let outcome = box.type((isObject ? "d" : "") + press)
        return box.reading != before || outcome != .handled
    }

    @Test("Every key the sheet names is one the prompt box answers")
    func everyKeyAnswers() {
        let lines = VimReference.moving + VimReference.changing + VimReference.writing
        #expect(lines.count > 25)
        for line in lines {
            for keys in line.keys.split(separator: " ").map(String.init) {
                #expect(answers(keys), "\(keys): \(line.title)")
            }
        }
    }
}

extension VimBox {
    /// Everything about the box a key could have changed.
    fileprivate var reading: String {
        "\(text)|\(cursor)|\(engine.mode)|\(engine.pending)|\(String(describing: engine.selection))|\(clipboard ?? "")"
    }
}

@Suite struct KeyCommandLineTests {
    private static let commands = [
        KeyCommandLine.Command(name: "Ask later…", details: "Have this machine ask it at a time"),
        KeyCommandLine.Command(name: "/compact", details: "Trade the transcript for a summary"),
        KeyCommandLine.Command(name: "/review", details: "Review the working diff"),
    ]
    private let line = KeyCommandLine(
        commands: commands, sheet: KeySheet(keys: .build(overrides: [:]), vim: true, platform: .linux))
    private let plain = KeyCommandLine(
        commands: commands, sheet: KeySheet(keys: .build(overrides: [:]), vim: false, platform: .linux))

    private func action(_ line: KeyCommandLine, _ query: String) -> KeyAction? {
        guard case .action(let row) = line.answers(to: query).first else { return nil }
        return row.action
    }

    @Test func nothingTypedListsTheChatsOwn() {
        #expect(line.answers(to: "") == [.command(0), .command(1), .command(2)])
        #expect(line.answers(to: "  ") == line.answers(to: ""))
    }

    @Test func lettersFindTheChatsOwnAndThenTheApp() {
        #expect(line.answers(to: "comp").first == .command(1))
        #expect(line.answers(to: "/rev") == [.command(2)])
        #expect(line.answers(to: "summary").first == .command(1))
        #expect(action(line, "masters") == .openMasters)
        #expect(line.answers(to: "nothing goes by this").isEmpty)
        #expect(line.answers(to: "undo").allSatisfy { if case .action(let row) = $0 { row.action != nil } else { true } })
    }

    @Test func anApprovalIsAnsweredByNameOnlyWhileOneWaits() {
        let waiting = KeyCommandLine(
            commands: Self.commands, sheet: KeySheet(keys: .build(overrides: [:]), vim: true, platform: .linux),
            awaitingApproval: true)
        #expect(action(waiting, "allow") == .allowOnce)
        for typed in ["allow", "always", "deny"] {
            #expect(
                !line.answers(to: typed).contains { answer in
                    guard case .action(let row) = answer else { return false }
                    return [.allowOnce, .allowAlways, .deny].contains(row.action)
                }, "\(typed)")
        }
    }

    /// A pane that holds a page or a film has no box, so what would be about one is not offered there and
    /// the list starts with what the app does.
    @Test func whereThereIsNoChatOnlyTheAppsAreOffered() {
        let sheet = KeySheet(keys: .build(overrides: [:]), vim: true, platform: .linux)
        let bare = KeyCommandLine(commands: [], sheet: sheet, inAConversation: false)
        let offered = bare.answers(to: "").compactMap { answer -> KeyAction? in
            guard case .action(let row) = answer else { return nil }
            return row.action
        }
        #expect(offered.count > 60)
        #expect(offered.contains(.newChat) && offered.contains(.zoomIn))
        #expect(offered.allSatisfy { !$0.isAboutAConversation })
        #expect(!offered.contains(.allowOnce))
        #expect(action(bare, "zoom") != nil)
        #expect(action(bare, "dictate") != .dictate)
        #expect(action(line, "dictate") == .dictate)
    }

    @Test func whatIsAboutAChatIsWhatItsBoxAndItsWordsAnswer() {
        let about = Set(ShortcutRegistry.all.filter { $0.action.isAboutAConversation }.map(\.id))
        let box = Set(ShortcutRegistry.all.map(\.id).filter { $0.hasPrefix("composer.") })
        #expect(box.subtracting(about) == ["composer.write", "composer.vimMode", "composer.compactTools"])
        #expect(about.subtracting(box) == ["prompt.previous", "prompt.next", "answer.copy", "chat.chapters", "find.open"])
    }

    @Test func vimsNamesWorkCutShortAndWithABang() {
        for typed in ["q", "quit", "qui", ":q", "q!", "clo", "close"] { #expect(action(line, typed) == .closeSplit, "\(typed)") }
        for typed in ["vs", "vsp", "vsplit", ":vs"] { #expect(action(line, typed) == .splitPane(.horizontal), "\(typed)") }
        #expect(action(line, "sp") == .splitPane(.vertical))
        #expect(action(line, "bn") == .selectNext)
        #expect(action(line, "h") == .toggleHelp)
        #expect(action(plain, "vsp") == nil)
        #expect(action(line, "w") != .send)
    }

    @Test func everyVimNameHasAShortcutBehindIt() {
        for command in VimReference.commands {
            #expect(ShortcutRegistry.definition(command.does) != nil, "\(command.does)")
        }
        let sheet = KeySheet(keys: .build(overrides: [:]), vim: true, platform: .linux)
        #expect(sheet.sections.last?.rows.count == VimReference.commands.count)
        #expect(sheet.found("vsp").first?.action == .splitPane(.horizontal))
        #expect(sheet.found("vsp").filter { $0.action == .splitPane(.horizontal) }.count == 1)
    }
}

@Suite("A new shortcut is pressed")
struct KeyCaptureTests {
    private func meaning(_ spec: String, holds: Bool = false) throws -> KeyCapture {
        KeyCapture(try #require(KeySpec.parse(spec)?.chords.first), holds: holds)
    }

    @Test func whatFinishesIsNeverWrittenDown() throws {
        for holds in [false, true] {
            #expect(try meaning("escape", holds: holds) == .close)
            #expect(try meaning("backspace", holds: holds) == .clear)
            #expect(try meaning("tab", holds: holds) == .leave)
            #expect(try meaning("shift+tab", holds: holds) == .leave)
        }
        #expect(try meaning("enter", holds: true) == .take)
    }

    /// Enter opens the chat the list stands on, so it has to be possible to press it first.
    @Test func everyOtherKeyIs() throws {
        #expect(try meaning("enter") == .record)
        for spec in ["x", "shift+x", "delete", "space", "f5", "up", "ctrl+enter", "shift+enter", "alt+escape", "ctrl+tab", "ctrl+backspace"] {
            #expect(try meaning(spec) == .record, "\(spec)")
            #expect(try meaning(spec, holds: true) == .record, "\(spec) after another")
        }
    }

    @Test func theKeypadFinishesToo() throws {
        let enter = try #require(KeyChord.canonical(keyval: Keymap.keypadEnter, state: 0))
        #expect(KeyCapture(enter, holds: true) == .take)
        let back = try #require(KeyChord.canonical(keyval: Keymap.shiftTab, state: KeyChord.shiftMask))
        #expect(KeyCapture(back, holds: false) == .leave)
    }
}

@Suite struct SurfaceKeyTests {
    @Test func aTagReadsBackAsItsKey() throws {
        for moment in SurfaceKey.Moment.allCases {
            for spec in ["ctrl+s", "left", "y", "f11", "ctrl+]", "escape"] {
                let key = try #require(SurfaceKey(spec, moment))
                #expect(SurfaceKey(name: key.name) == key)
            }
        }
        #expect(SurfaceKey(name: "chat.new") == nil)
        #expect(SurfaceKey(name: "key.never ctrl+s") == nil)
        #expect(SurfaceKey("g m") == nil)
    }

    @Test func aKeyWorksOnlyInItsMoment() throws {
        let commanding = try #require(SurfaceKey("y")), typing = try #require(SurfaceKey("enter", .typing))
        let always = try #require(SurfaceKey("ctrl+1", .always))
        #expect(commanding.works(typesHere: false, typesElsewhere: false))
        #expect(!commanding.works(typesHere: true, typesElsewhere: false))
        #expect(typing.works(typesHere: true, typesElsewhere: false))
        #expect(!typing.works(typesHere: false, typesElsewhere: false))
        #expect(always.works(typesHere: true, typesElsewhere: false))
        #expect(always.works(typesHere: false, typesElsewhere: false))
        #expect(!always.works(typesHere: false, typesElsewhere: true))
    }

    /// Escape takes the keyboard off typed words before it closes what they are in, so the button that
    /// closes it wears the key only while there are none to leave.
    @Test func theKeyThatLeavesWaitsForTheWords() throws {
        let leaving = try #require(SurfaceKey("escape", .leaving))
        #expect(leaving.works(typesHere: false, typesElsewhere: false))
        #expect(leaving.works(typesHere: true, typesElsewhere: false, hasWords: false))
        #expect(leaving.works(typesHere: false, typesElsewhere: true, hasWords: false))
        #expect(!leaving.works(typesHere: true, typesElsewhere: false, hasWords: true))
        #expect(!leaving.works(typesHere: false, typesElsewhere: true, hasWords: true))
    }
}
