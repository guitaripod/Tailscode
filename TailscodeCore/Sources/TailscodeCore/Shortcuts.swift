import Foundation

/// Where a keystroke lands, which decides what it is allowed to mean. Normal owns the letters;
/// insert is any focused text and keeps only deliberate chords; the terminal is stricter still —
/// a shell's own Ctrl+B, Ctrl+E or Ctrl+F must reach the shell, so only Ctrl+Shift moves and zoom
/// live there.
public enum KeyContext: String, CaseIterable, Sendable {
    case normal
    case insert
    case terminal
}

/// One keystroke, canonicalised: letters fold to lowercase with shift carried as a flag, keypad
/// Enter and plus/minus fold into their main-row selves, Shift+Tab's ISO_Left_Tab folds back into
/// Tab, and lock or pointer modifier bits are dropped — so a binding matches the key a person
/// meant rather than the exact bits GDK sent.
public struct KeyChord: Hashable, Sendable {
    public let keyval: UInt32
    public let control: Bool
    public let shift: Bool
    public let alt: Bool

    public static let controlMask: UInt32 = 1 << 2
    public static let shiftMask: UInt32 = 1 << 0
    public static let altMask: UInt32 = 1 << 3

    public static func canonical(keyval: UInt32, state: UInt32) -> KeyChord? {
        guard !(0xFFE1...0xFFEE).contains(keyval) else { return nil }
        var value = Keymap.offKeypad(keyval)
        var shift = state & shiftMask != 0
        if value == Keymap.shiftTab {
            value = Keymap.tab
            shift = true
        }
        if value >= 0x20, value < 0xFF00, let character = Keymap.scalar(value) {
            if character.isLetter {
                if character.isUppercase {
                    let lowered = String(character).lowercased().unicodeScalars.first
                    value = lowered.map { UInt32($0.value) } ?? value
                    shift = true
                }
            } else {
                shift = false
            }
        }
        return KeyChord(
            keyval: value, control: state & controlMask != 0, shift: shift,
            alt: state & altMask != 0)
    }

    public var token: String {
        "\(control ? "c" : "")\(shift ? "s" : "")\(alt ? "a" : ""):\(keyval)"
    }
}

/// The spec grammar for one binding: modifiers joined with `+`, sequences separated by spaces,
/// an optional `context:` prefix limiting where it applies — `ctrl+shift+h`, `g g`, `J`,
/// `normal,insert:ctrl+b`. This is both the defaults table's language and the rebinding file's.
public enum KeySpec {
    public static let names: [String: UInt32] = {
        var table: [String: UInt32] = [
            "enter": Keymap.enter, "return": Keymap.enter, "esc": Keymap.escape,
            "escape": Keymap.escape, "tab": Keymap.tab, "space": 0x20,
            "up": Keymap.up, "down": Keymap.down, "left": 0xFF51, "right": 0xFF53,
            "minus": UInt32(UnicodeScalar("-").value), "plus": UInt32(UnicodeScalar("+").value),
            "equal": UInt32(UnicodeScalar("=").value), "slash": UInt32(UnicodeScalar("/").value),
            "question": UInt32(UnicodeScalar("?").value),
            "colon": UInt32(UnicodeScalar(":").value),
            "comma": UInt32(UnicodeScalar(",").value), "period": UInt32(UnicodeScalar(".").value),
            "backspace": Keymap.backspace, "delete": Keymap.delete, "home": Keymap.home,
            "end": Keymap.end, "pageup": Keymap.pageUp, "pagedown": Keymap.pageDown,
            "insert": Keymap.insert,
        ]
        for number in 1...12 { table["f\(number)"] = Keymap.functionKey(number) }
        return table
    }()

    /// The one name a key is written under: `enter` and `escape` rather than their aliases, so the
    /// same chord never persists as two different strings.
    private static let spellings: [UInt32: String] = {
        var table: [UInt32: String] = [:]
        let aliases: Set<String> = ["return", "esc"]
        for (name, keyval) in names where !aliases.contains(name) { table[keyval] = name }
        return table
    }()

    /// A key as the spec grammar writes it: its name when it has one, else the character itself.
    static func token(for keyval: UInt32) -> String {
        if let name = spellings[keyval] { return name }
        if let character = Keymap.scalar(keyval) { return String(character) }
        return "0x\(String(keyval, radix: 16))"
    }

    public static func parse(_ spec: String) -> (contexts: Set<KeyContext>?, chords: [KeyChord])? {
        var body = spec
        var contexts: Set<KeyContext>?
        if let mark = spec.firstIndex(of: ":"), spec.index(after: mark) != spec.endIndex,
            spec[spec.index(after: mark)] != " "
        {
            let head = String(spec[..<mark])
            let parsed = head.split(separator: ",").compactMap {
                KeyContext(rawValue: $0.trimmingCharacters(in: .whitespaces))
            }
            if !parsed.isEmpty, parsed.count == head.split(separator: ",").count {
                contexts = Set(parsed)
                body = String(spec[spec.index(after: mark)...])
            }
        }
        let tokens = body.split(separator: " ").map(String.init)
        guard !tokens.isEmpty, tokens.count <= 2 else { return nil }
        var chords: [KeyChord] = []
        for token in tokens {
            guard let chord = parseChord(token) else { return nil }
            chords.append(chord)
        }
        return (contexts, chords)
    }

    private static func parseChord(_ token: String) -> KeyChord? {
        var parts = token.split(separator: "+", omittingEmptySubsequences: false).map {
            $0.lowercased()
        }
        if parts.count > 1, parts.last == "" {
            parts.removeLast(Array(parts.suffix(2)) == ["", ""] ? 2 : 1)
            parts.append("+")
        }
        guard let key = parts.popLast(), !key.isEmpty else { return nil }
        var control = false
        var shift = false
        var alt = false
        for part in parts {
            switch part {
            case "ctrl", "control": control = true
            case "shift": shift = true
            case "alt", "meta": alt = true
            default: return nil
            }
        }
        var keyval: UInt32
        if let named = names[key] {
            keyval = named
        } else if key.count == 1, let scalar = key.unicodeScalars.first {
            keyval = UInt32(scalar.value)
        } else if token.count == 1, let scalar = token.unicodeScalars.first {
            keyval = UInt32(scalar.value)
        } else {
            return nil
        }
        if token.count == 1, let character = token.first, character.isUppercase {
            shift = true
            keyval = UInt32(String(character).lowercased().unicodeScalars.first?.value ?? 0)
        }
        let state =
            (control ? KeyChord.controlMask : 0) | (shift ? KeyChord.shiftMask : 0)
            | (alt ? KeyChord.altMask : 0)
        return KeyChord.canonical(keyval: keyval, state: state)
    }

    public static func display(_ chords: [KeyChord]) -> String {
        chords.map(\.display).joined(separator: " ")
    }
}

public enum ShortcutCategory: CaseIterable, Sendable {
    /// How the keyboard itself is worked, which a person who opens the sheet reads first.
    case keys
    case chats
    case conversation
    case composer
    case navigate
    case view
    case app
    case approvals

    public var title: String {
        switch self {
        case .keys: return Localized.text("Keyboard")
        case .chats: return Localized.text("Chats")
        case .conversation: return Localized.text("Conversation")
        case .composer: return Localized.text("Composer")
        case .navigate: return Localized.text("Focus")
        case .view: return Localized.text("Panes and zoom")
        case .app: return Localized.text("App and windows")
        case .approvals: return Localized.text("When an approval is waiting")
        }
    }
}

/// One action the keyboard can reach: a stable id the rebinding file addresses, the contexts it
/// exists in, and the keys it ships with. The registry is the single source of truth — dispatch,
/// the cheatsheet and the rebinding file all read this table, so they cannot drift apart.
public struct ShortcutDefinition: Sendable {
    public let id: String
    public let title: String
    public let category: ShortcutCategory
    public let action: KeyAction
    public let contexts: Set<KeyContext>
    public let defaults: [String]
    public var approval: Bool

    public init(
        id: String, title: String, category: ShortcutCategory, action: KeyAction,
        contexts: Set<KeyContext>, defaults: [String], approval: Bool = false
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.action = action
        self.contexts = contexts
        self.defaults = defaults
        self.approval = approval
    }
}

public enum ShortcutRegistry {
    public static let all: [ShortcutDefinition] = core + appActions

    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func definition(_ id: String) -> ShortcutDefinition? { byID[id] }

    private static let core: [ShortcutDefinition] = [
        .init(
            id: "chat.next", title: Localized.text("Next chat"), category: .chats,
            action: .selectNext, contexts: [.normal], defaults: ["J", "ctrl+n"]),
        .init(
            id: "chat.previous", title: Localized.text("Previous chat"), category: .chats,
            action: .selectPrevious, contexts: [.normal], defaults: ["K", "ctrl+p"]),
        .init(
            id: "chat.open", title: Localized.text("Open the selected chat"), category: .chats,
            action: .openSelected, contexts: [.normal], defaults: ["enter"]),
        .init(
            id: "chat.first", title: Localized.text("First chat"), category: .chats,
            action: .selectFirst, contexts: [.normal], defaults: []),
        .init(
            id: "chat.last", title: Localized.text("Last chat"), category: .chats,
            action: .selectLast, contexts: [.normal], defaults: []),
        .init(
            id: "chat.new", title: Localized.text("New conversation"), category: .chats,
            action: .newChat, contexts: [.normal], defaults: ["n"]),
        .init(
            id: "chat.filter", title: Localized.text("Filter the chat list"), category: .chats,
            action: .search, contexts: [.normal], defaults: ["/"]),
        .init(
            id: "chat.save", title: Localized.text("Save / unsave this chat, or every marked one"),
            category: .chats, action: .toggleSaved, contexts: [.normal], defaults: ["b"]),
        .init(
            id: "chat.archive", title: Localized.text("Archive / unarchive this chat, or every marked one"),
            category: .chats, action: .archiveSelected, contexts: [.normal], defaults: ["e"]),
        .init(
            id: "chat.archiveView", title: Localized.text("Show / leave the archive"),
            category: .chats, action: .toggleArchiveView, contexts: [.normal], defaults: ["E"]),
        .init(
            id: "chat.unread", title: Localized.text("Mark read / unread"), category: .chats,
            action: .toggleUnreadSelected, contexts: [.normal], defaults: ["u"]),
        .init(
            id: "chat.unreadFilter", title: Localized.text("Show only unread chats / show every chat"),
            category: .chats, action: .toggleUnreadFilter, contexts: [.normal], defaults: ["g u"]),
        .init(
            id: "chat.rename", title: Localized.text("Rename this chat"), category: .chats,
            action: .renameSelected, contexts: [.normal], defaults: ["R"]),
        .init(
            id: "chat.fork", title: Localized.text("Fork this chat"), category: .chats,
            action: .forkSelected, contexts: [.normal], defaults: ["F"]),
        .init(
            id: "chat.mark", title: Localized.text("Mark / unmark this chat"), category: .chats,
            action: .toggleMarked, contexts: [.normal], defaults: ["space"]),
        .init(
            id: "chat.markAll", title: Localized.text("Mark every chat shown / none"),
            category: .chats, action: .toggleMarkAll, contexts: [.normal], defaults: ["ctrl+a"]),
        .init(
            id: "chat.delete", title: Localized.text("Delete this chat, or every marked one…"),
            category: .chats, action: .deleteSelected, contexts: [.normal], defaults: ["x"]),
        .init(
            id: "chat.copyID", title: Localized.text("Copy the session ID"), category: .chats,
            action: .copySessionID, contexts: [.normal], defaults: ["y y"]),
        .init(
            id: "chat.copyPath", title: Localized.text("Copy the project path"), category: .chats,
            action: .copyProjectPath, contexts: [.normal], defaults: ["y p"]),
        .init(
            id: "chat.project", title: Localized.text("Only this chat's project / everything"),
            category: .chats, action: .toggleProjectScope, contexts: [.normal], defaults: ["p"]),
        .init(
            id: "chat.quickAsk", title: Localized.text("Quick ask"), category: .chats,
            action: .quickAsk, contexts: [.normal], defaults: ["N"]),
        .init(
            id: "chat.calendar", title: Localized.text("Show the chats by day / as a list"),
            category: .chats, action: .toggleCalendar, contexts: [.normal], defaults: ["C"]),
        .init(
            id: "calendar.previousDay", title: Localized.text("Calendar: the day before"),
            category: .chats, action: .calendarStep(.previousDay), contexts: [.normal], defaults: ["h"]),
        .init(
            id: "calendar.nextDay", title: Localized.text("Calendar: the day after"),
            category: .chats, action: .calendarStep(.nextDay), contexts: [.normal], defaults: ["l"]),
        .init(
            id: "calendar.previousPage", title: Localized.text("Calendar: the month or year before"),
            category: .chats, action: .calendarStep(.previousPage), contexts: [.normal], defaults: ["H"]),
        .init(
            id: "calendar.nextPage", title: Localized.text("Calendar: the month or year after"),
            category: .chats, action: .calendarStep(.nextPage), contexts: [.normal], defaults: ["L"]),
        .init(
            id: "calendar.today", title: Localized.text("Calendar: today"), category: .chats,
            action: .calendarStep(.today), contexts: [.normal], defaults: ["t"]),
        .init(
            id: "calendar.mode", title: Localized.text("Calendar: month / year"), category: .chats,
            action: .calendarStep(.toggleMode), contexts: [.normal], defaults: ["M"]),
        .init(
            id: "scroll.down", title: Localized.text("Scroll down"), category: .conversation,
            action: .scrollDown, contexts: [.normal], defaults: ["j"]),
        .init(
            id: "scroll.up", title: Localized.text("Scroll up"), category: .conversation,
            action: .scrollUp, contexts: [.normal], defaults: ["k"]),
        .init(
            id: "scroll.halfDown", title: Localized.text("Half page down"), category: .conversation,
            action: .halfPageDown, contexts: [.normal], defaults: ["ctrl+d", "pagedown"]),
        .init(
            id: "scroll.halfUp", title: Localized.text("Half page up"), category: .conversation,
            action: .halfPageUp, contexts: [.normal], defaults: ["ctrl+u", "pageup"]),
        .init(
            id: "scroll.top", title: Localized.text("Top of the conversation"),
            category: .conversation, action: .scrollTop, contexts: [.normal],
            defaults: ["g g", "home"]),
        .init(
            id: "scroll.bottom", title: Localized.text("Bottom of the conversation"),
            category: .conversation, action: .scrollBottom, contexts: [.normal],
            defaults: ["G", "end"]),
        .init(
            id: "prompt.previous", title: Localized.text("Previous prompt"),
            category: .conversation, action: .previousPrompt, contexts: [.normal],
            defaults: ["["]),
        .init(
            id: "prompt.next", title: Localized.text("Next prompt"), category: .conversation,
            action: .nextPrompt, contexts: [.normal], defaults: ["]"]),
        .init(
            id: "answer.copy", title: Localized.text("Copy the last answer"),
            category: .conversation, action: .copyLastAnswer, contexts: [.normal],
            defaults: ["Y"]),
        .init(
            id: "chat.chapters", title: Localized.text("How this chat got here"),
            category: .conversation, action: .showChapters, contexts: [.normal],
            defaults: ["g c"]),
        .init(
            id: "find.open", title: Localized.text("Find in the conversation"),
            category: .conversation, action: .findInConversation, contexts: [.normal, .insert],
            defaults: ["normal:f", "ctrl+f"]),
        .init(
            id: "turn.stop", title: Localized.text("Stop the running turn"),
            category: .conversation, action: .stop, contexts: [.normal], defaults: ["q", "ctrl+c"]),
        .init(
            id: "refresh", title: Localized.text("Refresh now"), category: .conversation,
            action: .reload, contexts: [.normal], defaults: ["ctrl+r"]),
        .init(
            id: "composer.write", title: Localized.text("Write a message"), category: .composer,
            action: .insert, contexts: [.normal], defaults: ["i", "a", "o", "I", "A", "O"]),
        .init(
            id: "composer.send", title: Localized.text("Send"), category: .composer,
            action: .send, contexts: [.insert], defaults: ["ctrl+enter"]),
        .init(
            id: "composer.dictate", title: Localized.text("Dictate: tap to start and stop, hold to talk while held"),
            category: .composer, action: .dictate, contexts: [.normal, .insert],
            defaults: ["ctrl+shift+d"]),
        .init(
            id: "composer.effortHotter", title: Localized.text("More effort on the next send"),
            category: .composer, action: .effortHotter, contexts: [.normal, .insert],
            defaults: ["ctrl+alt+up"]),
        .init(
            id: "composer.effortColder", title: Localized.text("Less effort on the next send"),
            category: .composer, action: .effortColder, contexts: [.normal, .insert],
            defaults: ["ctrl+alt+down"]),
        .init(
            id: "composer.modelDial", title: Localized.text("Model and effort"),
            category: .composer, action: .modelDial, contexts: [.normal, .insert],
            defaults: ["ctrl+alt+m"]),
        .init(
            id: "composer.presetNext", title: Localized.text("Next pinned model and level"),
            category: .composer, action: .presetNext, contexts: [.normal, .insert],
            defaults: ["ctrl+alt+right"]),
        .init(
            id: "composer.presetPrevious", title: Localized.text("Previous pinned model and level"),
            category: .composer, action: .presetPrevious, contexts: [.normal, .insert],
            defaults: ["ctrl+alt+left"]),
        .init(
            id: "composer.preset1", title: Localized.text("Pinned model and level %d", 1),
            category: .composer, action: .preset(1), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+1"]),
        .init(
            id: "composer.preset2", title: Localized.text("Pinned model and level %d", 2),
            category: .composer, action: .preset(2), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+2"]),
        .init(
            id: "composer.preset3", title: Localized.text("Pinned model and level %d", 3),
            category: .composer, action: .preset(3), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+3"]),
        .init(
            id: "composer.preset4", title: Localized.text("Pinned model and level %d", 4),
            category: .composer, action: .preset(4), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+4"]),
        .init(
            id: "composer.preset5", title: Localized.text("Pinned model and level %d", 5),
            category: .composer, action: .preset(5), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+5"]),
        .init(
            id: "composer.preset6", title: Localized.text("Pinned model and level %d", 6),
            category: .composer, action: .preset(6), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+6"]),
        .init(
            id: "composer.preset7", title: Localized.text("Pinned model and level %d", 7),
            category: .composer, action: .preset(7), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+7"]),
        .init(
            id: "composer.preset8", title: Localized.text("Pinned model and level %d", 8),
            category: .composer, action: .preset(8), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+8"]),
        .init(
            id: "composer.preset9", title: Localized.text("Pinned model and level %d", 9),
            category: .composer, action: .preset(9), contexts: [.normal, .insert],
            defaults: ["ctrl+alt+9"]),
        .init(
            id: "mode.leave", title: Localized.text("Back to normal mode"), category: .composer,
            action: .leaveInsert, contexts: [.normal, .insert], defaults: ["escape"]),
        .init(
            id: "palette.commands", title: Localized.text("Type a command"), category: .keys,
            action: .commandPalette, contexts: [.normal], defaults: [":"]),
        .init(
            id: "focus.chats", title: Localized.text("Focus the chat list"), category: .navigate,
            action: .focus(.chats), contexts: [.normal, .insert, .terminal],
            defaults: ["normal:ctrl+h", "ctrl+shift+h"]),
        .init(
            id: "focus.transcript", title: Localized.text("Focus the transcript"),
            category: .navigate, action: .focus(.transcript),
            contexts: [.normal, .insert, .terminal], defaults: ["normal:ctrl+k", "ctrl+shift+k"]),
        .init(
            id: "focus.files", title: Localized.text("Focus the file tree"), category: .navigate,
            action: .focus(.files), contexts: [.normal, .insert, .terminal],
            defaults: ["normal:ctrl+l", "ctrl+shift+l"]),
        .init(
            id: "focus.terminal", title: Localized.text("Focus the terminal"), category: .navigate,
            action: .focus(.terminal), contexts: [.normal, .insert, .terminal],
            defaults: ["normal:ctrl+j", "ctrl+shift+j"]),
        .init(
            id: "focus.cycle", title: Localized.text("Cycle panes"), category: .navigate,
            action: .cycleForward, contexts: [.normal], defaults: ["tab"]),
        .init(
            id: "focus.cycleBack", title: Localized.text("Cycle panes backwards"),
            category: .navigate, action: .cycleBackward, contexts: [.normal, .insert],
            defaults: ["shift+tab"]),
        .init(
            id: "split.focusLeft", title: Localized.text("Focus the split to the left"),
            category: .navigate, action: .focusSplit(.left), contexts: [.normal],
            defaults: ["ctrl+w h", "ctrl+w left"]),
        .init(
            id: "split.focusDown", title: Localized.text("Focus the split below"),
            category: .navigate, action: .focusSplit(.down), contexts: [.normal],
            defaults: ["ctrl+w j", "ctrl+w down"]),
        .init(
            id: "split.focusUp", title: Localized.text("Focus the split above"),
            category: .navigate, action: .focusSplit(.up), contexts: [.normal],
            defaults: ["ctrl+w k", "ctrl+w up"]),
        .init(
            id: "split.focusRight", title: Localized.text("Focus the split to the right"),
            category: .navigate, action: .focusSplit(.right), contexts: [.normal],
            defaults: ["ctrl+w l", "ctrl+w right"]),
        .init(
            id: "split.cycle", title: Localized.text("Focus the next split"),
            category: .navigate, action: .cycleSplit(true), contexts: [.normal],
            defaults: ["ctrl+w w"]),
        .init(
            id: "split.cycleBack", title: Localized.text("Focus the previous split"),
            category: .navigate, action: .cycleSplit(false), contexts: [.normal],
            defaults: ["ctrl+w shift+w"]),
        .init(
            id: "pane.sidebar", title: Localized.text("Show / hide the chat list"),
            category: .view, action: .toggleSidebar, contexts: [.normal, .insert, .terminal],
            defaults: ["normal,insert:ctrl+b", "ctrl+shift+b"]),
        .init(
            id: "pane.files", title: Localized.text("Show / hide the file tree"),
            category: .view, action: .toggleFiles, contexts: [.normal, .insert, .terminal],
            defaults: ["normal,insert:ctrl+e", "ctrl+shift+e"]),
        .init(
            id: "view.agents", title: Localized.text("Open the Colosseum"),
            category: .view, action: .toggleAgents, contexts: [.normal, .insert, .terminal],
            defaults: ["ctrl+shift+a", "normal:g a"]),
        .init(
            id: "pane.terminal", title: Localized.text("Show / hide the terminal"),
            category: .view, action: .toggleTerminal, contexts: [.normal, .insert, .terminal],
            defaults: ["normal,insert:ctrl+t", "ctrl+shift+t"]),
        .init(
            id: "split.right", title: Localized.text("Split the conversation right"),
            category: .view, action: .splitPane(.horizontal), contexts: [.normal],
            defaults: ["ctrl+w v"]),
        .init(
            id: "split.down", title: Localized.text("Split the conversation down"),
            category: .view, action: .splitPane(.vertical), contexts: [.normal],
            defaults: ["ctrl+w s"]),
        .init(
            id: "split.hereRight", title: Localized.text("Split right into the terminal's folder"),
            category: .view, action: .splitAtTerminal(.horizontal),
            contexts: [.normal, .insert, .terminal], defaults: ["ctrl+shift+o"]),
        .init(
            id: "split.hereDown", title: Localized.text("Split down into the terminal's folder"),
            category: .view, action: .splitAtTerminal(.vertical),
            contexts: [.normal, .insert, .terminal], defaults: ["ctrl+alt+shift+o"]),
        .init(
            id: "split.close", title: Localized.text("Close this split"),
            category: .view, action: .closeSplit, contexts: [.normal],
            defaults: ["ctrl+w q", "ctrl+w c"]),
        .init(
            id: "split.zoom", title: Localized.text("Zoom this split"),
            category: .view, action: .zoomSplit, contexts: [.normal],
            defaults: ["ctrl+w z", "ctrl+w o"]),
        .init(
            id: "split.exchange", title: Localized.text("Swap this split with its sibling"),
            category: .view, action: .exchangeSplit, contexts: [.normal],
            defaults: ["ctrl+w x"]),
        .init(
            id: "split.equalize", title: Localized.text("Even out the splits"),
            category: .view, action: .equalizeSplits, contexts: [.normal],
            defaults: ["ctrl+w equal"]),
        .init(
            id: "split.promote", title: Localized.text("Promote this split to main"),
            category: .view, action: .promoteSplit, contexts: [.normal],
            defaults: ["ctrl+w return"]),
        .init(
            id: "split.rotate", title: Localized.text("Rotate the splits"),
            category: .view, action: .rotateSplits(true), contexts: [.normal],
            defaults: ["ctrl+w r"]),
        .init(
            id: "split.rotateBack", title: Localized.text("Rotate the splits backwards"),
            category: .view, action: .rotateSplits(false), contexts: [.normal],
            defaults: ["ctrl+w shift+r"]),
        .init(
            id: "split.moveFarLeft", title: Localized.text("Move this split to the far left"),
            category: .view, action: .moveSplitToEdge(.left), contexts: [.normal],
            defaults: ["ctrl+w shift+h"]),
        .init(
            id: "split.moveFarDown", title: Localized.text("Move this split to the bottom"),
            category: .view, action: .moveSplitToEdge(.down), contexts: [.normal],
            defaults: ["ctrl+w shift+j"]),
        .init(
            id: "split.moveFarUp", title: Localized.text("Move this split to the top"),
            category: .view, action: .moveSplitToEdge(.up), contexts: [.normal],
            defaults: ["ctrl+w shift+k"]),
        .init(
            id: "split.moveFarRight", title: Localized.text("Move this split to the far right"),
            category: .view, action: .moveSplitToEdge(.right), contexts: [.normal],
            defaults: ["ctrl+w shift+l"]),
        .init(
            id: "split.growWider", title: Localized.text("Make this split wider"),
            category: .view, action: .resizeSplit(.right), contexts: [.normal],
            defaults: ["ctrl+w >"]),
        .init(
            id: "split.growNarrower", title: Localized.text("Make this split narrower"),
            category: .view, action: .resizeSplit(.left), contexts: [.normal],
            defaults: ["ctrl+w <"]),
        .init(
            id: "split.growTaller", title: Localized.text("Make this split taller"),
            category: .view, action: .resizeSplit(.down), contexts: [.normal],
            defaults: ["ctrl+w +"]),
        .init(
            id: "split.growShorter", title: Localized.text("Make this split shorter"),
            category: .view, action: .resizeSplit(.up), contexts: [.normal],
            defaults: ["ctrl+w -"]),
        .init(
            id: "split.arrange", title: Localized.text("Arrange the splits"),
            category: .view, action: .arrangeSplits, contexts: [.normal],
            defaults: ["ctrl+w a"]),
        .init(
            id: "split.pin", title: Localized.text("Keep this split live"),
            category: .view, action: .pinSplit, contexts: [.normal], defaults: []),
        .init(
            id: "split.park", title: Localized.text("Pause this split"),
            category: .view, action: .parkSplit, contexts: [.normal], defaults: []),
        .init(
            id: "zoom.in", title: Localized.text("Zoom in"), category: .view, action: .zoomIn,
            contexts: [.normal, .insert, .terminal], defaults: ["ctrl+equal", "ctrl+plus"]),
        .init(
            id: "zoom.out", title: Localized.text("Zoom out"), category: .view, action: .zoomOut,
            contexts: [.normal, .insert, .terminal], defaults: ["ctrl+minus"]),
        .init(
            id: "zoom.reset", title: Localized.text("Reset the zoom"), category: .view,
            action: .zoomReset, contexts: [.normal, .insert, .terminal], defaults: ["ctrl+0"]),
        .init(
            id: "help.toggle", title: Localized.text("Every key, and anything by name"), category: .keys,
            action: .toggleHelp, contexts: [.normal, .insert, .terminal],
            defaults: ["normal:?", "ctrl+question"]),
        .init(
            id: "approve.once", title: Localized.text("Allow once"), category: .approvals,
            action: .allowOnce, contexts: [.normal], defaults: ["y"], approval: true),
        .init(
            id: "approve.always", title: Localized.text("Always allow"), category: .approvals,
            action: .allowAlways, contexts: [.normal], defaults: ["a"], approval: true),
        .init(
            id: "approve.deny", title: Localized.text("Deny"), category: .approvals,
            action: .deny, contexts: [.normal], defaults: ["n"], approval: true),
    ]
}

/// The registry resolved into something a key press can be answered from: per-context chord maps,
/// the prefixes that start a two-key sequence, the approval overlay, and, for everything that shows
/// keys, what every action ended up bound to after the rebinding file had its say.
public struct ShortcutSet: Sendable {
    public enum Resolution: Sendable, Equatable {
        case run(KeyAction)
        case pending([KeyChord])
        case unbound
    }

    public let actions: [KeyContext: [String: KeyAction]]
    public let prefixes: [KeyContext: Set<String>]
    public let approval: [String: KeyAction]
    public let effective: [String: [String]]
    public let bindings: [KeyBinding]
    public private(set) var issues: [String]

    /// Where the rebinding file lives when `~/.config` is not a place the user can reach — the
    /// phone points this at its Documents folder, so the same file the desktops keep under XDG
    /// is editable in the Files app. Set once at launch, before anything loads.
    nonisolated(unsafe) public static var configDirectoryOverride: URL?

    /// Shortcut ids this build did not compile the feature for. A key is a promise that something
    /// happens when it is pressed, and a sheet that lists one for a pane the binary does not
    /// contain is documenting a feature nobody can reach — so the ids are dropped from the
    /// bindings and from the sheet alike. Set once at launch, before anything loads.
    nonisolated(unsafe) public static var unavailable: Set<String> = []

    public static var configURL: URL {
        if let configDirectoryOverride {
            return configDirectoryOverride.appendingPathComponent("keybindings.json")
        }
        let base = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        } ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appendingPathComponent(".config", isDirectory: true)
        return base.appendingPathComponent("tailscode", isDirectory: true)
            .appendingPathComponent("keybindings.json")
    }

    public static func load() -> ShortcutSet {
        var overrides: [String: [String]] = [:]
        var issues: [String] = []
        if let data = try? Data(contentsOf: configURL) {
            (overrides, issues) = ShortcutFile.parse(data)
        }
        var set = build(overrides: overrides)
        set.issues = issues + set.issues
        return set
    }

    public static func build(overrides: [String: [String]]) -> ShortcutSet {
        var actions: [KeyContext: [String: KeyAction]] = [:]
        var prefixes: [KeyContext: Set<String>] = [:]
        var owners: [KeyContext: [String: String]] = [:]
        var approval: [String: KeyAction] = [:]
        var approvers: [String: String] = [:]
        var effective: [String: [String]] = [:]
        var bindings: [KeyBinding] = []
        var issues: [String] = []
        let standing = ShortcutRegistry.standing(overrides)

        for definition in ShortcutRegistry.all where !Self.unavailable.contains(definition.id) {
            let specs = standing[definition.id] ?? []
            var bound: [String] = []
            for spec in specs {
                guard let (specContexts, chords) = KeySpec.parse(spec) else {
                    issues.append(
                        Localized.text("cannot read \"%@\" for %@", spec, definition.id))
                    continue
                }
                if definition.approval {
                    guard chords.count == 1 else {
                        issues.append(
                            Localized.text("%@ takes a single key, not a sequence", definition.id))
                        continue
                    }
                    let key = chords[0].token
                    if let owner = approvers[key], owner != definition.id {
                        issues.append(
                            Localized.text(
                                "%@ and %@ both want %@", owner, definition.id,
                                KeySpec.display(chords)))
                        continue
                    }
                    approvers[key] = definition.id
                    approval[key] = definition.action
                    bound.append(KeySpec.display(chords))
                    bindings.append(
                        KeyBinding(
                            id: definition.id, chords: chords, contexts: definition.contexts, action: definition.action))
                    continue
                }
                let targets = (specContexts ?? definition.contexts)
                    .intersection(definition.contexts)
                var granted: Set<KeyContext> = []
                let key = chords.map(\.token).joined(separator: ",")
                for context in targets {
                    if let owner = owners[context, default: [:]][key], owner != definition.id {
                        issues.append(
                            Localized.text(
                                "%@ and %@ both want %@", owner, definition.id,
                                KeySpec.display(chords)))
                        continue
                    }
                    owners[context, default: [:]][key] = definition.id
                    actions[context, default: [:]][key] = definition.action
                    granted.insert(context)
                    if chords.count == 2 {
                        prefixes[context, default: []].insert(chords[0].token)
                    }
                }
                guard !granted.isEmpty else { continue }
                bound.append(KeySpec.display(chords))
                bindings.append(
                    KeyBinding(id: definition.id, chords: chords, contexts: granted, action: definition.action))
            }
            effective[definition.id] = bound
        }
        for (context, starts) in prefixes {
            for start in starts where actions[context]?[start] != nil {
                let name = owners[context]?[start] ?? "?"
                issues.append(
                    Localized.text(
                        "%@ owns a key that also starts a two-key sequence — the sequence never fires",
                        name))
            }
        }
        return ShortcutSet(
            actions: actions, prefixes: prefixes, approval: approval, effective: effective,
            bindings: bindings, issues: issues)
    }

    /// What a key means where the keyboard is. A second key that finishes no sequence means nothing,
    /// rather than what it would have meant alone, so a slip after `g` never deletes a chat; and a
    /// control key still held from the first one counts as let go, the way vim reads `ctrl+w ctrl+v`.
    public func resolve(
        _ chord: KeyChord, context: KeyContext, pending: [KeyChord], awaitingApproval: Bool
    ) -> Resolution {
        if awaitingApproval, context == .normal, pending.isEmpty, let action = approval[chord.token] {
            return .run(action)
        }
        let map = actions[context] ?? [:]
        if let first = pending.last {
            let action = map[first.token + "," + chord.token]
                ?? (first.control && chord.control ? map[first.token + "," + chord.withoutControl.token] : nil)
            return action.map { .run($0) } ?? .unbound
        }
        if let action = map[chord.token] { return .run(action) }
        if prefixes[context, default: []].contains(chord.token) { return .pending([chord]) }
        return .unbound
    }

    /// Writes a self-describing starter file if none exists, so "edit the shortcuts" always has
    /// a file to open.
    public static func ensureConfigFile() {
        ShortcutFile.ensureStarter()
    }
}


/// The four places focus can live. Every pane has a key that reaches it and a thing to click.
public enum Pane: CaseIterable, Sendable {
    case chats
    case transcript
    case files
    case terminal
}

/// Everything the keyboard can mean, toolkit-free: both desktops dispatch these, each through its
/// own widgets.
public enum KeyAction: Equatable, Sendable {
    case focus(Pane)
    case cycleForward
    case cycleBackward
    case selectNext
    case selectPrevious
    case selectFirst
    case selectLast
    case openSelected
    case chatBack
    case chatForward
    case scrollDown
    case scrollUp
    case halfPageDown
    case halfPageUp
    case scrollTop
    case scrollBottom
    case previousPrompt
    case nextPrompt
    case showChapters
    case copyLastAnswer
    case insert
    case leaveInsert
    case search
    case send
    case stop
    case dictate
    case toggleHelp
    case reload
    case allowOnce
    case allowAlways
    case deny
    case newChat
    case toggleSaved
    case commandPalette
    case findInConversation
    case zoomIn
    case zoomOut
    case zoomReset
    case toggleSidebar
    case toggleFiles
    case toggleTerminal
    case toggleAgents
    case archiveSelected
    case toggleArchiveView
    case toggleUnreadSelected
    case toggleUnreadFilter
    case renameSelected
    case forkSelected
    case deleteSelected
    case toggleMarked
    case toggleMarkAll
    case copySessionID
    case copyProjectPath
    case toggleProjectScope
    case toggleCalendar
    case calendarStep(ChatCalendarStep)
    case quickAsk
    case splitPane(SplitAxis)
    case splitAtTerminal(SplitAxis)
    case closeSplit
    case focusSplit(SplitDirection)
    case zoomSplit
    case equalizeSplits
    case exchangeSplit
    /// Focus the next split in reading order (`true`) or the previous one.
    case cycleSplit(Bool)
    case promoteSplit
    /// Rotate every split one slot along the reading order, forward or back.
    case rotateSplits(Bool)
    case moveSplitToEdge(SplitDirection)
    /// Resize the focused split: `.right` wider, `.left` narrower, `.down` taller, `.up` shorter
    /// (`SplitLayout.resize` reads it that way).
    case resizeSplit(SplitDirection)
    case arrangeSplits
    case pinSplit
    case parkSplit
    case effortHotter
    case effortColder
    case modelDial
    case presetNext
    case presetPrevious
    case preset(Int)
    case openSettings
    case openServers
    case openUpdates
    case openUsage
    case toggleAppearance
    case toggleCompactTools
    case toggleVimComposer
    case toggleFullscreen
    /// The nth chat in the list as it is shown right now, counting from one.
    case openChat(Int)
    /// Letters over everything a pointer could press.
    case showHints
    /// Every control wearing the key it answers to.
    case toggleKeyCaps
    /// The menu a secondary click on the selected chat opens.
    case chatMenu
    /// The menu at the head of the open chat: all it can do, and how the panes lie.
    case chatActions
    /// The menu that narrows the chat list.
    case filterMenu
    case attach
    case call
    case openMasters
    case openSchedules
}

extension KeyAction {
    /// Whether this is about the box a chat is written in or the words said in it, which a pane that holds a
    /// page, a film, a Studio, a preview or a question has none of.
    public var isAboutAConversation: Bool {
        switch self {
        case .send, .dictate, .attach, .call, .effortHotter, .effortColder, .modelDial, .presetNext, .presetPrevious,
            .preset, .previousPrompt, .nextPrompt, .showChapters, .copyLastAnswer, .findInConversation:
            return true
        default: return false
        }
    }
}

/// The canonical key-code space is GDK's, spelled out rather than imported: on Linux the numbers
/// arrive this way, and on the Mac the NSEvent adapter translates into them — one space, one
/// rebinding file, both desktops.
public enum Keymap {
    public static let escape: UInt32 = 0xFF1B
    public static let enter: UInt32 = 0xFF0D
    public static let keypadEnter: UInt32 = 0xFF8D
    public static let slash: UInt32 = 0x002F
    public static let question: UInt32 = 0x003F
    public static let colon: UInt32 = 0x003A
    public static let tab: UInt32 = 0xFF09
    public static let shiftTab: UInt32 = 0xFE20
    public static let up: UInt32 = 0xFF52
    public static let down: UInt32 = 0xFF54
    public static let left: UInt32 = 0xFF51
    public static let right: UInt32 = 0xFF53
    public static let backspace: UInt32 = 0xFF08
    public static let home: UInt32 = 0xFF50
    public static let pageUp: UInt32 = 0xFF55
    public static let pageDown: UInt32 = 0xFF56
    public static let end: UInt32 = 0xFF57
    public static let insert: UInt32 = 0xFF63
    public static let delete: UInt32 = 0xFFFF

    /// The key a key of the keypad stands for: its digits and signs, and with the number lock off its
    /// arrows, are what a person reads on them, whatever GDK calls them.
    public static func offKeypad(_ keyval: UInt32) -> UInt32 {
        switch keyval {
        case keypadEnter: return enter
        case 0xFF80: return 0x20
        case 0xFF89: return tab
        case 0xFF95...0xFF9C: return keyval - 0x45
        case 0xFF9E: return insert
        case 0xFF9F: return delete
        case 0xFFAA...0xFFB9, 0xFFBD: return keyval - 0xFF80
        default: return keyval
        }
    }

    /// F1 to F12, which GDK numbers consecutively from `0xFFBE`.
    public static func functionKey(_ number: Int) -> UInt32 { 0xFFBD + UInt32(number) }

    public static func functionNumber(_ keyval: UInt32) -> Int? {
        (0xFFBE...0xFFC9).contains(keyval) ? Int(keyval - 0xFFBD) : nil
    }

    public static let control: UInt32 = 1 << 2
    public static let shift: UInt32 = 1 << 0

    /// The number a key is, when it is one. The digit row and the keypad are two keyvals for the
    /// same intent, and a list that answers `1` has to answer both.
    public static func digit(_ keyval: UInt32) -> Int? {
        if (0x0030...0x0039).contains(keyval) { return Int(keyval - 0x0030) }
        if (0xFFB0...0xFFB9).contains(keyval) { return Int(keyval - 0xFFB0) }
        return nil
    }

    public static func scalar(_ keyval: UInt32) -> Character? {
        guard let scalar = Unicode.Scalar(keyval), keyval < 0x110000 else { return nil }
        return Character(scalar)
    }
}
