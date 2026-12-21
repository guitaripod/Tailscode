import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

extension ChatViewController {
    /// Whether this chat's server could hold a shell: the menu offers a terminal only then. A
    /// bridge too old for one still gets the item, because the screen says what would change it.
    var offersTerminal: Bool {
        viewModel.backend is any TerminalHostingBackend
    }

    func configureTerminalReveal() {
        TerminalDesk.warm()
        if TerminalRevealSetting.isEnabled {
            terminalReveal.install(in: view)
        } else {
            terminalReveal.uninstall()
        }
    }

    @objc func terminalRevealSettingChanged() {
        configureTerminalReveal()
    }

    /// The shell on this chat's machine, in this chat's folder.
    func terminalScreen() -> TerminalViewController {
        let session = TerminalDesk.session(
            profileID: viewModel.contextID,
            server: viewModel.serverName.isEmpty ? String(localized: "this server") : viewModel.serverName,
            backend: viewModel.backend, directory: viewModel.session.directory, sessionID: viewModel.session.id)
        let screen = TerminalViewController(session: session)
        screen.reveal = terminalReveal
        return screen
    }

    /// The shell on this chat's machine, in this chat's folder, revealed over this chat and pushed
    /// like any other screen.
    func presentTerminal() {
        guard SteerGate.steer(from: self, { [weak self] in self?.presentTerminal() }) else { return }
        if TerminalRevealSetting.isEnabled {
            terminalReveal.open()
        } else {
            Theme.Haptics.tap()
            navigationController?.pushViewController(terminalScreen(), animated: true)
        }
    }

    #if DEBUG
        /// `TAILSCODE_OPEN_TERMINAL=<seconds>` opens the terminal once the chat stands,
        /// `TAILSCODE_TERMINAL_TYPE` types into it a line at a time (`\n` between lines), and
        /// `TAILSCODE_TERMINAL_KEY_GAP=<ms>` types those lines a letter at a time, and
        /// `TAILSCODE_TERMINAL_KEYS=0` puts the keyboard away afterwards, so a picture can be
        /// taken of a shell that has been used. `TAILSCODE_TERMINAL_REVEAL` drives the reveal
        /// without a finger: `0.5` holds it paused at that share, and `open@0.5` / `cancel@0.5`
        /// carries it to an end. `TAILSCODE_TERMINAL_CONCEAL` does the same for the way back once
        /// the terminal stands.
        func stageTerminalIfAsked() {
            let environment = ProcessInfo.processInfo.environment
            guard let wait = environment["TAILSCODE_OPEN_TERMINAL"] else { return }
            let lines = (environment["TAILSCODE_TERMINAL_TYPE"] ?? "").components(separatedBy: "\\n")
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(Double(wait) ?? 3))
                guard let self else { return }
                if let spec = environment["TAILSCODE_TERMINAL_REVEAL"] {
                    let pieces = spec.split(separator: "@", maxSplits: 1).map(String.init)
                    let action = pieces.count == 2 ? pieces[0] : ""
                    let share = CGFloat(Double(pieces.count == 2 ? pieces[1] : pieces[0]) ?? 0.5)
                    self.terminalReveal.stageReveal(at: share, ending: action.isEmpty ? nil : action)
                    MidgarLog.info(
                        "terminal reveal staged at \(share) action=\(action.isEmpty ? "hold" : action)",
                        category: .ui)
                    guard action == "open" else { return }
                } else {
                    self.presentTerminal()
                }
                try? await Task.sleep(for: .seconds(2))
                if let spec = environment["TAILSCODE_TERMINAL_CONCEAL"] {
                    let pieces = spec.split(separator: "@", maxSplits: 1).map(String.init)
                    let action = pieces.count == 2 ? pieces[0] : ""
                    let share = CGFloat(Double(pieces.count == 2 ? pieces[1] : pieces[0]) ?? 0.5)
                    self.terminalReveal.stageConceal(at: share, ending: action.isEmpty ? nil : action)
                    return
                }
                guard let screen = self.navigationController?.topViewController as? TerminalViewController else { return }
                let gap = Int(environment["TAILSCODE_TERMINAL_KEY_GAP"] ?? "") ?? 0
                for line in lines where !line.isEmpty {
                    if gap > 0 {
                        for letter in line {
                            screen.stage(String(letter))
                            try? await Task.sleep(for: .milliseconds(gap))
                        }
                        screen.stage("\r")
                    } else {
                        screen.stage(line + "\r")
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                if environment["TAILSCODE_TERMINAL_KEYS"] == "0" { screen.view.endEditing(true) }
                try? await Task.sleep(for: .seconds(2))
                screen.logTimings()
            }
        }
    #endif
}
