import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension QuickAskWindow {
    /// The app's Show / hide the terminal chord, asked of the shortcut set so a rebound chord is
    /// the one that works here too. The shell answers its own keys first; this is only the way in
    /// and the way out.
    func terminalChord(keyval: UInt32, state: UInt32, context: KeyContext) -> Bool {
        guard state & KeyChord.controlMask != 0 || state & KeyChord.altMask != 0,
            let chord = KeyChord.canonical(keyval: keyval, state: state)
        else { return false }
        guard
            case .run(.toggleTerminal) = shortcuts.resolve(
                chord, context: context, pending: [], awaitingApproval: false)
        else { return false }
        return true
    }

    /// What a key of the app's means in this window, whose own keyboard is in the question or in the
    /// shell under it.
    func keyContext() -> KeyContext { terminal.ownsFocus(in: window) ? .terminal : .insert }

    /// Whether a key one of its controls wears reaches that control. The shell takes every key while
    /// the keyboard is in it, and Tab picks the command the list over the question offers.
    func hears(_ key: SurfaceKey) -> Bool {
        keyContext() != .terminal && !(key.chord.keyval == Keymap.tab && completion?.offers == true)
    }

    func toggleTerminal() {
        if terminal.isUp {
            lowerTerminal()
        } else {
            raiseTerminal()
        }
    }

    /// The drawer comes up over the list from the foot of the card, at a share of the list the
    /// question leaves. Its pane is made on this first press: a summon that never opens the shell
    /// pays nothing for the terminal view or its engine.
    func raiseTerminal() {
        guard !asking, !terminal.isUp else { return }
        let room = Double(gtk_widget_get_height(terminalWell))
        let height = QuickAskTerminal.height(
            room: room > 0 ? room : Double(stage.frame.height) * QuickAskTerminal.share)
        guard height > 0 else { return }
        terminal.fit(height: Int32(height))
        terminal.applyLook(palette: MatrixTheme.palette, scale: Preferences.terminalScale)
        terminal.raise()
        terminal.takeFocus()
        setTerminalLit(true)
        renderFooter()
        completion?.dismiss()
        retargetTerminal()
        AppLog.write(.ui, "ASK terminal up height=\(Int(height))")
    }

    /// The question gets the keyboard back at once, while the drawer slides away; the shell is
    /// let go once the slide is over, so a raise in between keeps what it opened.
    func lowerTerminal() {
        guard terminal.isUp else { return }
        terminal.lower()
        setTerminalLit(false)
        renderFooter()
        editor.focus()
        AppLog.write(.ui, "ASK terminal down")
    }

    /// The aim moved while the shell was up: the drawer walks to the machine now aimed at.
    func refreshTerminalAim() {
        guard terminal.isUp else { return }
        retargetTerminal()
    }

    /// A card resized by hand takes its drawer with it, without a slide: the shell is already up.
    func fitTerminal() {
        guard terminal.isUp else { return }
        let room = Double(gtk_widget_get_height(terminalWell))
        guard room > 0 else { return }
        terminal.fit(height: Int32(QuickAskTerminal.height(room: room)))
    }

    func retargetTerminal() {
        guard terminal.isUp else { return }
        let server = targetServer
        Task { [weak self] in
            let backend = await ServerDirectory.shared.backend(for: server)
            Gtk.onMain { [weak self] in
                guard let self, self.terminal.isUp, self.targetServer.id == server.id else {
                    return
                }
                guard let backend else {
                    self.setHint(Localized.text("%@ is not connected.", server.name))
                    return
                }
                self.terminal.show(
                    profileID: server.id, server: server.name, backend: backend)
                self.terminal.applyLook(
                    palette: MatrixTheme.palette, scale: Preferences.terminalScale)
            }
        }
    }

    private func setTerminalLit(_ lit: Bool) {
        if lit {
            Gtk.addClass(terminalChip, "qa-terminal-on")
        } else {
            gtk_widget_remove_css_class(terminalChip, "qa-terminal-on")
        }
        Tip.set(terminalChip, lit ? QuickAskTerminal.close : QuickAskTerminal.usage)
    }
}
