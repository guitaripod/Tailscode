import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The chips a prompt box holds (docs/model-swarm.md §3.2). Each chip is one `GtkTextChildAnchor`
/// whose replacement is a private-use character of its own, so the buffer's text, the caret and
/// vim's shadow all count a chip as the one character it is, and the caret can never land inside
/// one. The words a send or a draft carries have each of those characters written back as the
/// chip's `@handle`.
final class PeerBox: @unchecked Sendable {
    private let editor: PromptEditor
    private(set) var chips: [Character: PeerChip] = [:]
    /// Chips taken out of this draft, by their character, for the one `u` or a put-back brings home.
    private var lost: [Character: PeerChip] = [:]
    private var widgets: [Character: UnsafeMutablePointer<GtkWidget>] = [:]
    private var nextScalar: UInt32 = PeerBox.firstScalar
    private var mending = false
    /// The chats at work now, by session id, whose chips wear a ring.
    private var working: Set<String> = []
    /// The chip the first Backspace picked out, which the second one removes.
    private(set) var selected: Character?
    /// A chip was pressed, by its character.
    var onOpen: ((Character) -> Void)?
    /// The chips in the box changed: one came, went, or changed what it says.
    var onChange: (() -> Void)?

    static let firstScalar: UInt32 = 0xE000
    static let lastScalar: UInt32 = 0xF8FF

    init(editor: PromptEditor) {
        self.editor = editor
    }

    static func isMark(_ scalar: UInt32) -> Bool { (firstScalar...lastScalar).contains(scalar) }

    static func isMark(_ character: Character) -> Bool {
        character.unicodeScalars.count == 1 && isMark(character.unicodeScalars.first!.value)
    }

    var isEmpty: Bool { chips.isEmpty }

    /// The chips in the order they stand in the box.
    func ordered(in text: String) -> [(mark: Character, chip: PeerChip)] {
        var seen: Set<Character> = []
        return text.compactMap { character in
            guard let chip = chips[character], seen.insert(character).inserted else { return nil }
            return (character, chip)
        }
    }

    /// The box as words: every chip written as the `@handle` the lead reads, and the chips in that
    /// order beside them.
    func outgoing(_ text: String) -> (text: String, chips: [PeerChip]) {
        let placed = ordered(in: text)
        guard !placed.isEmpty else { return (text, []) }
        let handles = PeerChip.handles(placed.map(\.chip))
        var named: [Character: String] = [:]
        for (index, entry) in placed.enumerated() { named[entry.mark] = "@" + handles[index] }
        var out = ""
        for character in text {
            if let handle = named[character] {
                out += handle
            } else if !Self.isMark(character) {
                out.append(character)
            }
        }
        return (out, placed.map(\.chip))
    }

    /// Kept words with their chips put back: each `@handle` the draft found becomes its chip's own
    /// character, and a chip whose handle the words lost goes at the end.
    func restore(_ words: String, chips placed: [PlacedChip]) -> String {
        var characters = Array(words)
        var trailing: [Character] = []
        let found = placed.filter { $0.start != nil }.sorted { ($0.start ?? 0) > ($1.start ?? 0) }
        for chip in found {
            guard let start = chip.start, start + chip.length <= characters.count else { continue }
            characters.replaceSubrange(start..<(start + chip.length), with: [adopt(chip.chip)])
        }
        for chip in placed where chip.start == nil { trailing.append(adopt(chip.chip)) }
        var text = String(characters)
        if !trailing.isEmpty {
            text += (text.isEmpty || text.hasSuffix(" ") ? "" : " ") + trailing.map { String($0) + " " }.joined()
        }
        return text
    }

    /// A chip picked from the list, written at `range` (the `@letters` it answers), or at the caret
    /// and over what is selected there, and followed by a space unless words that bring their own
    /// come next. The same model already in the box gains a copy instead, and that chip flashes.
    func insert(_ chip: PeerChip, replacing range: Range<Int>?, spaced: Bool = true) {
        let text = editor.text
        let placed = ordered(in: text)
        let added = PeerChip.adding(chip, to: placed.map(\.chip))
        let buffer = gtk_text_view_get_buffer(ptr(editor.textView))
        if let range {
            delete(scalars(range, in: text), in: buffer)
        } else {
            gtk_text_buffer_delete_selection(buffer, 1, 1)
        }
        if let merged = added.merged {
            let mark = placed[merged].mark
            chips[mark] = added.chips[merged]
            refresh(mark)
            flash(mark)
        } else {
            let mark = adopt(chip)
            var caret = GtkTextIter()
            gtk_text_buffer_get_iter_at_mark(buffer, &caret, gtk_text_buffer_get_insert(buffer))
            anchor(mark, at: &caret, in: buffer)
            if spaced { gtk_text_buffer_insert_at_cursor(buffer, " ", -1) }
        }
        settleVim()
        onChange?()
    }

    /// Words picked from the list, a file's `@path`, written over `range` (the `@letters` they
    /// answer) with the caret left after them.
    func write(_ words: String, replacing range: Range<Int>) {
        let buffer = gtk_text_view_get_buffer(ptr(editor.textView))
        delete(scalars(range, in: editor.text), in: buffer)
        gtk_text_buffer_insert_at_cursor(buffer, words, -1)
        settleVim()
        onChange?()
    }

    func update(_ mark: Character, _ change: (inout PeerChip) -> Void) {
        guard var chip = chips[mark] else { return }
        change(&chip)
        chips[mark] = chip
        refresh(mark)
        onChange?()
    }

    /// Puts the ring round the chips of the chats at work now and takes it off the rest.
    func showWorking(_ sessions: Set<String>) {
        let named = sessions.intersection(chips.values.compactMap { $0.chat?.sessionID })
        guard named != working else { return }
        let changed = named.symmetricDifference(working)
        working = named
        for (mark, chip) in chips where chip.chat.map({ changed.contains($0.sessionID) }) == true { refresh(mark) }
    }

    func remove(_ mark: Character) {
        let buffer = gtk_text_view_get_buffer(ptr(editor.textView))
        let text = editor.text
        if let offset = Array(text).firstIndex(of: mark) {
            delete(scalars(offset..<(offset + 1), in: text), in: buffer)
        }
        forget(mark)
        settleVim()
        onChange?()
    }

    /// The first Backspace after a chip picks it out with an accent ring; the second removes it.
    /// False when the caret does not stand just after a chip.
    func backspace() -> Bool {
        let caret = editor.caret
        let characters = Array(editor.text)
        guard caret > 0, caret <= characters.count, chips[characters[caret - 1]] != nil else {
            select(nil)
            return false
        }
        let mark = characters[caret - 1]
        if selected == mark {
            remove(mark)
        } else {
            select(mark)
        }
        return true
    }

    func select(_ mark: Character?) {
        if let selected, let widget = widgets[selected] { Gtk.removeClass(widget, "peer-chip-selected") }
        selected = mark
        if let mark, let widget = widgets[mark] { Gtk.addClass(widget, "peer-chip-selected") }
    }

    func widget(for mark: Character) -> UnsafeMutablePointer<GtkWidget>? { widgets[mark] }

    func clear() {
        select(nil)
        chips = [:]
        lost = [:]
        widgets = [:]
    }

    /// Brings the buffer and the chips back into step after anything wrote the box: a character a
    /// rewrite left bare becomes its anchor again, a chip whose character is gone is forgotten,
    /// and a second copy of one character (a yank put back) is dropped rather than read as two.
    func mend() {
        guard !mending else { return }
        mending = true
        defer { mending = false }
        let buffer = gtk_text_view_get_buffer(ptr(editor.textView))
        var iter = GtkTextIter()
        gtk_text_buffer_get_start_iter(buffer, &iter)
        var seen: Set<Character> = []
        var bare: [(offset: Int, mark: Character)] = []
        var strays: [Int] = []
        while gtk_text_iter_is_end(&iter) == 0 {
            let scalar = UInt32(gtk_text_iter_get_char(&iter))
            if Self.isMark(scalar), let unicode = Unicode.Scalar(scalar) {
                let mark = Character(unicode)
                let offset = Int(gtk_text_iter_get_offset(&iter))
                if chips[mark] == nil, let back = lost.removeValue(forKey: mark) { chips[mark] = back }
                if chips[mark] != nil, seen.insert(mark).inserted {
                    if gtk_text_iter_get_child_anchor(&iter) == nil { bare.append((offset, mark)) }
                } else {
                    strays.append(offset)
                }
            }
            gtk_text_iter_forward_char(&iter)
        }
        let gone = Set(chips.keys).subtracting(seen)
        guard !bare.isEmpty || !strays.isEmpty || !gone.isEmpty else { return }
        let caret = editor.cursor
        let fixes = (bare.map { ($0.offset, Optional($0.mark)) } + strays.map { ($0, nil) }).sorted { $0.0 > $1.0 }
        for (offset, mark) in fixes {
            delete(offset..<(offset + 1), in: buffer)
            guard let mark else { continue }
            var at = GtkTextIter()
            gtk_text_buffer_get_iter_at_offset(buffer, &at, gint(offset))
            anchor(mark, at: &at, in: buffer)
        }
        let removedBefore = strays.filter { $0 < caret }.count
        editor.placeCaret(at: max(0, caret - removedBefore))
        for mark in gone { forget(mark) }
        settleVim()
        onChange?()
    }

    /// A new chip's own character, the next free one in the private-use plane.
    private func adopt(_ chip: PeerChip) -> Character {
        var scalar = nextScalar
        while chips[Character(Unicode.Scalar(scalar)!)] != nil || lost[Character(Unicode.Scalar(scalar)!)] != nil {
            scalar = scalar >= Self.lastScalar ? Self.firstScalar : scalar + 1
        }
        nextScalar = scalar >= Self.lastScalar ? Self.firstScalar : scalar + 1
        let mark = Character(Unicode.Scalar(scalar)!)
        chips[mark] = chip
        return mark
    }

    private func forget(_ mark: Character) {
        if let chip = chips.removeValue(forKey: mark) { lost[mark] = chip }
        widgets[mark] = nil
        if selected == mark { selected = nil }
    }

    private func anchor(_ mark: Character, at iter: inout GtkTextIter, in buffer: UnsafeMutablePointer<GtkTextBuffer>?) {
        guard let anchor = gtk_text_child_anchor_new_with_replacement(String(mark)) else { return }
        gtk_text_buffer_insert_child_anchor(buffer, &iter, anchor)
        let widget = makeWidget(mark)
        widgets[mark] = widget
        gtk_text_view_add_child_at_anchor(ptr(editor.textView), widget, anchor)
        g_object_unref(anchor)
    }

    /// A span counted in characters as the buffer counts it.
    private func scalars(_ range: Range<Int>, in text: String) -> Range<Int> {
        PromptEditor.scalars(before: range.lowerBound, in: text)
            ..< PromptEditor.scalars(before: range.upperBound, in: text)
    }

    private func delete(_ range: Range<Int>, in buffer: UnsafeMutablePointer<GtkTextBuffer>?) {
        var start = GtkTextIter()
        var end = GtkTextIter()
        gtk_text_buffer_get_iter_at_offset(buffer, &start, gint(range.lowerBound))
        gtk_text_buffer_get_iter_at_offset(buffer, &end, gint(range.upperBound))
        gtk_text_buffer_delete(buffer, &start, &end)
    }

    /// Vim's shadow told what the box now holds, so its next key edits this text and not the last.
    private func settleVim() {
        editor.tellVim()
    }

    private func makeWidget(_ mark: Character) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "peer-chip")
        gtk_widget_set_focus_on_click(button, 0)
        gtk_widget_set_can_focus(button, 0)
        gtk_widget_set_valign(button, GTK_ALIGN_BASELINE_CENTER)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.onOpen?(mark) }
        }
        if let chip = chips[mark] {
            if chip.chat != nil { Gtk.addClass(button, "chat-chip") }
            gtk_button_set_child(ptr(button), face(chip))
            Tip.set(button, Self.tip(chip))
        }
        return button
    }

    private func refresh(_ mark: Character) {
        guard let widget = widgets[mark], let chip = chips[mark] else { return }
        gtk_button_set_child(ptr(widget), face(chip))
        Tip.set(widget, Self.tip(chip))
    }

    private func flash(_ mark: Character) {
        guard let widget = widgets[mark] else { return }
        Gtk.addClass(widget, "peer-chip-flash")
        let bits = UInt(bitPattern: widget)
        Gtk.after(450) { [weak self] in
            guard let self, let current = self.widgets[mark], UInt(bitPattern: current) == bits else { return }
            Gtk.removeClass(current, "peer-chip-flash")
        }
    }

    /// What a chip says: the creature of the model's maker, the name, the machine in small type when it is not the
    /// lead's, ×n for copies, and the role's tag when it is not the default Work. A chat's is its
    /// model's face, its title and its machine: what may be done with it is the line over the box.
    private func face(_ chip: PeerChip) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        if let chat = chip.chat {
            gtk_box_append(
                ptr(row),
                PeerFace.chat(
                    model: chip.model, name: chip.faceName, side: 14, working: working.contains(chat.sessionID)))
            gtk_box_append(ptr(row), Gtk.word(chip.shownName, css: "peer-chip-name"))
            if let machine = chip.machineMark { gtk_box_append(ptr(row), Gtk.word(machine, css: "peer-chip-machine")) }
            return row
        }
        gtk_box_append(ptr(row), PeerFace.widget(chip, side: 14))
        gtk_box_append(ptr(row), Gtk.word(chip.shownName, css: "peer-chip-name"))
        if let machine = chip.machineMark { gtk_box_append(ptr(row), Gtk.word(machine, css: "peer-chip-machine")) }
        if let copies = chip.copiesMark { gtk_box_append(ptr(row), Gtk.word(copies, css: "peer-chip-copies")) }
        if chip.role != .work { gtk_box_append(ptr(row), Gtk.word(PeerReading.role(chip.role).uppercased(), css: "peer-role")) }
        return row
    }

    static func tip(_ chip: PeerChip) -> String {
        guard chip.chat == nil else { return [chip.name, chip.label, chip.server.name].joined(separator: " · ") }
        return [chip.label, chip.machineMark, PeerReading.role(chip.role)].compactMap { $0 }.joined(separator: " · ")
    }
}
