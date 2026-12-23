import AppKit
import TailscodeCore

/// The sheet of every key and the line that does anything by its name.
extension MainWindowController {
    func toggleCheatsheet() {
        guard cheatsheet?.isVisible != true else { return closeCheatsheet() }
        presentCheatsheet()
    }

    func closeCheatsheet() {
        guard let cheatsheet, cheatsheet.isVisible else { return }
        cheatsheet.close()
    }

    func presentCheatsheet() {
        guard let window else { return }
        open(KeySheetPanel(.keys(keySheet)), over: window)
    }

    /// The line under `:`: what this chat can be told to do, and anything the app does. In a pane without a chat
    /// there is only the second, and nothing to hang from.
    func presentCommandLine(_ rows: [PillsRow.MenuRow], from anchor: NSView?) {
        guard let window else { return }
        let line = KeyCommandLine(
            commands: rows.map { KeyCommandLine.Command(name: $0.title, details: $0.subtitle ?? "") }, sheet: keySheet,
            awaitingApproval: transcript.currentState?.pendingPermissions.isEmpty == false,
            inAConversation: !transcript.isAnswering)
        open(KeySheetPanel(.commands(line, rows)), over: window, from: anchor)
    }

    private var keySheet: KeySheet {
        KeySheet(keys: shortcuts, vim: PromptEditor.vimPreferred, platform: .here, held: MainMenu.heldCaps)
    }

    private func open(_ panel: KeySheetPanel, over window: NSWindow, from anchor: NSView? = nil) {
        closeCheatsheet()
        panel.perform = { [weak self] action in _ = self?.command(action) }
        panel.changeKeys = { [weak self] in
            self?.presentPreferences(page: PreferencesWindow.Pane.allCases.firstIndex(of: .keyboard))
        }
        cheatsheet = panel
        panel.show(over: window, from: anchor)
    }
}
