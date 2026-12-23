import Foundation

extension ShortcutRegistry {
    /// The ids a client that answers none of them drops from its bindings and its sheet.
    public static var appActionIDs: Set<String> { Set(appActions.map(\.id)) }

    /// The verbs that live in menus and header bars rather than in a pane: the windows the app
    /// opens, the switches a person flips between conversations, the list's own numbering, and the
    /// trail a mouse's side buttons walk, which a phone's own navigation stack already is.
    /// Everything a pointer reaches from the main window has a key here, most of them behind `g`,
    /// and a shipped key steps aside for one the person has already given away (`standing`).
    static let appActions: [ShortcutDefinition] =
        [
            .init(
                id: "hints.show", title: Localized.text("Press anything by its letters"),
                category: .keys, action: .showHints, contexts: [.normal, .insert, .terminal],
                defaults: ["normal:s", "ctrl+shift+s"]),
            .init(
                id: "hints.caps", title: Localized.text("Show keys on controls"),
                category: .keys, action: .toggleKeyCaps, contexts: [.normal], defaults: ["g k"]),
            .init(
                id: "chat.menu", title: Localized.text("The selected chat's menu"),
                category: .chats, action: .chatMenu, contexts: [.normal], defaults: ["m"]),
            .init(
                id: "chat.actions", title: Localized.text("Everything this conversation can do"),
                category: .chats, action: .chatActions, contexts: [.normal], defaults: ["."]),
            .init(
                id: "chat.filterMenu", title: Localized.text("Choose which chats the list shows"),
                category: .chats, action: .filterMenu, contexts: [.normal], defaults: ["g f"]),
            .init(
                id: "chat.back", title: Localized.text("Back to the chat before"),
                category: .chats, action: .chatBack, contexts: [.normal],
                defaults: ["alt+left"]),
            .init(
                id: "chat.forward", title: Localized.text("Forward to the chat after"),
                category: .chats, action: .chatForward, contexts: [.normal],
                defaults: ["alt+right"]),
            .init(
                id: "app.settings", title: Localized.text("Open Settings"), category: .app,
                action: .openSettings, contexts: [.normal, .insert, .terminal],
                defaults: ["ctrl+comma"]),
            .init(
                id: "app.servers", title: Localized.text("Open your machines"), category: .app,
                action: .openServers, contexts: [.normal], defaults: ["g m"]),
            .init(
                id: "app.updates", title: Localized.text("Open the Update Center"),
                category: .app, action: .openUpdates, contexts: [.normal], defaults: ["g U"]),
            .init(
                id: "app.usage", title: Localized.text("Open usage and quota"), category: .app,
                action: .openUsage, contexts: [.normal], defaults: ["g q"]),
            .init(
                id: "app.masters", title: Localized.text("Open Masters"), category: .app,
                action: .openMasters, contexts: [.normal], defaults: ["g M"]),
            .init(
                id: "app.schedules", title: Localized.text("Open scheduled chats"), category: .app,
                action: .openSchedules, contexts: [.normal], defaults: ["g s"]),
            .init(
                id: "app.appearance", title: Localized.text("Switch between light and dark"),
                category: .app, action: .toggleAppearance,
                contexts: [.normal, .insert, .terminal], defaults: ["normal:g d"]),
            .init(
                id: "app.fullscreen", title: Localized.text("Full screen"), category: .app,
                action: .toggleFullscreen, contexts: [.normal, .insert, .terminal],
                defaults: ["f11"]),
            .init(
                id: "composer.compactTools",
                title: Localized.text("Fold or open the agent's steps"),
                category: .conversation, action: .toggleCompactTools, contexts: [.normal],
                defaults: ["z"]),
            .init(
                id: "composer.attach", title: Localized.text("Attach files or pictures"),
                category: .composer, action: .attach, contexts: [.normal, .insert],
                defaults: ["ctrl+alt+a"]),
            .init(
                id: "composer.call", title: Localized.text("Talk with the agent"),
                category: .composer, action: .call, contexts: [.normal, .insert],
                defaults: ["ctrl+alt+c"]),
            .init(
                id: "composer.vimMode", title: Localized.text("Vim mode in the prompt box"),
                category: .keys, action: .toggleVimComposer, contexts: [.normal],
                defaults: ["g v"]),
        ]
        + (1...9).map { number in
            ShortcutDefinition(
                id: "chat.open\(number)",
                title: Localized.text("Open chat %d in the list", number), category: .chats,
                action: .openChat(number), contexts: [.normal, .insert], defaults: ["normal:\(number)"])
        }
}
