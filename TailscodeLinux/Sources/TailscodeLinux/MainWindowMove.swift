import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// What the window last said about the move to one server, so the same news is not said twice
/// and a toast the window took down itself is not read as the person's answer.
struct MoveNewsLine {
    var said: MachineNews?
    var toast: OpaquePointer?
    var generation = 0
    /// The saved servers the move last looked at and when, so the list's own poll can ask for
    /// a look without one being made every ten seconds.
    var looked: [ConnectionProfile] = []
    var lookedAt = Date.distantPast

    static let lookEvery: TimeInterval = 600
}

/// The move to one server on a machine (`BridgeMove`), over the servers this desktop saved. It
/// says one thing at a time in a toast that stays until it is answered; an offer's toast opens a
/// dialog with the whole sentence, the line to run where the person has to run one, and the two
/// answers. An offer that cannot be put off, because the server it is about is all the app has,
/// is drawn by the empty pane's welcome instead and comes back when its toast is closed.
extension MainWindow {
    /// Started with the window. A harness stands on a fixture or on the one server its
    /// environment names, where nothing is saved and so nothing is moved.
    func startBridgeMove() {
        guard !DesktopGuard.isHarnessed else { return }
        if let window {
            Gtk.connect(UnsafeMutableRawPointer(window), "map") { [weak self] in
                Gtk.onMain { [weak self] in self?.presentMovingDay() }
            }
        }
        Task { [weak self] in
            await ServerDirectory.shared.reload()
            let saved = await ServerDirectory.shared.savedProfiles()
            guard let self else { return }
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.moveNews.looked = saved
                self.moveNews.lookedAt = Date()
                BridgeMoveDesk.shared.start(self.moveEnvironment(), profiles: saved)
                self.presentMovingDay()
            }
        }
    }

    /// Asked after every listing: the move looks again when the saved servers changed or it
    /// has not looked for a while.
    func lookAtBridgeMove(_ saved: [ConnectionProfile]) {
        guard !DesktopGuard.isHarnessed else { return }
        let now = Date()
        guard saved != moveNews.looked || now.timeIntervalSince(moveNews.lookedAt) > MoveNewsLine.lookEvery
        else { return }
        moveNews.looked = saved
        moveNews.lookedAt = now
        BridgeMoveDesk.shared.look(at: saved)
    }

    private func moveEnvironment() -> BridgeMoveEnvironment {
        BridgeMoveEnvironment(
            servers: {
                await ServerDirectory.shared.savedProfiles().map { BridgeMoveEnvironment.Server(profile: $0) }
            },
            password: { id in
                let directory = ServerDirectory.shared
                guard let profile = await directory.savedProfiles().first(where: { $0.id == id }) else {
                    return nil
                }
                return await directory.password(for: profile)
            },
            replace: { profile, password in
                try await ServerDirectory.shared.replace(profile, password: password)
            },
            remove: { id, _ in try await ServerDirectory.shared.retire(id) },
            update: BridgeMoveEnvironment.updating(through: UpdateWatch.driver),
            changed: { [weak self] board in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    SettingsFile.capture()
                    self.refreshWelcome()
                    self.lastSidebar = nil
                    self.renderSidebar()
                    MovingDayDialog.refresh(servers: self.moveServers)
                    self.sayMoveNews(MachineNews.first(board: board))
                }
            },
            moved: { [weak self] _ in
                Task { [weak self] in await self?.refresh() }
            },
            log: { AppLog.write(.connection, $0) })
    }

    /// The saved servers as the move last looked at them.
    private var moveServers: [BridgeMoveEnvironment.Server] {
        moveNews.looked.map { BridgeMoveEnvironment.Server(profile: $0) }
    }

    /// The moving day, once, over the window, when a former server is saved and the window is
    /// on screen: a copy started in the background gets to it when its window is first shown.
    private func presentMovingDay() {
        guard let window, gtk_widget_get_mapped(window) != 0 else { return }
        MovingDayDialog.presentIfDue(servers: moveServers, parent: window) { [weak self] in
            Gtk.onMain { [weak self] in self?.presentAddMachine(way: .link) }
        }
    }

    /// `movingday=<fixture>` opens the moving day on one state of `MovingDayFixtures`, so each
    /// face of it can be looked at with no machine to move. The desk stands on the fixture, so a
    /// press changes nothing.
    func driveMovingDay(_ argument: String) {
        guard let day = MovingDayFixtures.day(named: argument) else {
            FileHandle.standardError.write(Data("moving day: no state \(argument)\n".utf8))
            return
        }
        MovingDayDesk.shared.stand(on: day)
        MovingDayDialog.current?.destroy()
        presentMovingDay()
    }

    /// One toast for the one thing to say. A toast this window replaces is not an answer; one
    /// the person closes says "Not now" to an offer and "OK" to a move already made.
    func sayMoveNews(_ news: MachineNews?) {
        let news = news.flatMap { $0.staysUntilAnswered && activePane.shownWelcome?.moving != nil ? nil : $0 }
        guard news != moveNews.said else { return }
        moveNews.said = news
        moveNews.generation += 1
        if let old = moveNews.toast {
            moveNews.toast = nil
            adw_toast_dismiss(old)
        }
        guard let news, let toastOverlay, let toast = adw_toast_new(news.title) else { return }
        let generation = moveNews.generation
        adw_toast_set_timeout(toast, 0)
        adw_toast_set_priority(toast, ADW_TOAST_PRIORITY_HIGH)
        if let label = Self.toastButton(for: news) { adw_toast_set_button_label(toast, label) }
        Gtk.connect(UnsafeMutableRawPointer(toast), "button-clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressMoveNews(news, generation: generation) }
        }
        Gtk.connect(UnsafeMutableRawPointer(toast), "dismissed") { [weak self] in
            Gtk.onMain { [weak self] in self?.closedMoveNews(news, generation: generation) }
        }
        moveNews.toast = toast
        raise(toast, on: toastOverlay)
    }

    /// A move already made is answered on the toast; anything with a sentence to read first
    /// opens it; work under way has nothing to press.
    private static func toastButton(for news: MachineNews) -> String? {
        if news.isBusy { return nil }
        if case .moved = news.subject { return news.primary }
        return Localized.text("Show")
    }

    private func pressMoveNews(_ news: MachineNews, generation: Int) {
        guard generation == moveNews.generation else { return }
        moveNews.generation += 1
        moveNews.toast = nil
        if case .moved = news.subject {
            BridgeMoveDesk.shared.primary(news)
            return
        }
        moveNews.said = nil
        MoveDialog.present(news, parent: window) { [weak self] in
            Gtk.onMain { [weak self] in self?.sayMoveNews(MachineNews.first(board: BridgeMoveDesk.shared.board)) }
        }
    }

    /// `movenews=<fixture>` says one state of `BridgeMoveFixtures` in the toast,
    /// `movedialog=<fixture>` opens it in the dialog and `movewelcome=<fixture>` draws it as the
    /// empty pane's welcome, the way a person whose only saved server is a former one meets it, so
    /// each face of the move can be looked at with no machine to move. The desk stands on the
    /// fixture, so a press changes nothing.
    func driveMove(_ verb: String, _ argument: String) {
        guard let board = BridgeMoveFixtures.board(named: argument) else {
            FileHandle.standardError.write(Data("move: no state \(argument)\n".utf8))
            return
        }
        BridgeMoveDesk.shared.stand(on: board)
        if verb == "movewelcome" {
            guard var offer = EmptyWelcome.standingOffer(board) else { return }
            offer.canWait = false
            let pane = activePane
            pane.showWelcome(EmptyWelcome.make(moving: offer)) { [weak self, weak pane] intent in
                self?.answerWelcome(intent, in: pane)
            }
            return
        }
        guard let news = MachineNews.first(board: board) else { return }
        if verb == "movedialog" {
            MoveDialog.present(news, parent: window) {}
        } else {
            sayMoveNews(news)
        }
    }

    private func closedMoveNews(_ news: MachineNews, generation: Int) {
        guard generation == moveNews.generation else { return }
        moveNews.generation += 1
        moveNews.toast = nil
        guard !news.staysUntilAnswered else {
            moveNews.said = nil
            sayMoveNews(MachineNews.first(board: BridgeMoveDesk.shared.board))
            return
        }
        BridgeMoveDesk.shared.secondary(news)
    }
}

/// An offer of the move, read whole: the sentence, the line to run on the machine where the
/// person has to run one, and the answers.
enum MoveDialog {
    /// - Parameter onLeft: the dialog closed without an answer, so the offer is still open.
    static func present(
        _ news: MachineNews, parent: UnsafeMutablePointer<GtkWidget>?,
        onLeft: @escaping @Sendable () -> Void
    ) {
        let (window, content) = Dialogs.window(title: news.title, parent: parent, width: 520)
        let windowBits = UInt(bitPattern: window)
        let answered = Flag()
        let close: @Sendable () -> Void = {
            guard let raw = UnsafeMutableRawPointer(bitPattern: windowBits) else { return }
            gtk_window_destroy(ptr(raw))
        }
        gtk_box_append(ptr(content), Gtk.label(news.detail, css: "agent-text", wrap: true, selectable: false))
        if let command = news.command {
            let line = Gtk.label(command, css: "reader-mono", wrap: true, selectable: true)
            gtk_label_set_xalign(op(line), 0)
            gtk_label_set_wrap_mode(op(line), PANGO_WRAP_CHAR)
            gtk_box_append(ptr(content), line)
        }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_halign(row, GTK_ALIGN_END)
        if let secondary = news.secondary {
            gtk_box_append(
                ptr(row),
                Gtk.button(secondary) {
                    answered.raise()
                    BridgeMoveDesk.shared.secondary(news)
                    close()
                })
        }
        var first: UnsafeMutablePointer<GtkWidget>?
        if let command = news.command {
            let copy = Gtk.button(Localized.text("Copy command")) { Gtk.copyToClipboard(command) }
            first = copy
            gtk_box_append(ptr(row), copy)
        }
        if let primary = news.primary {
            let button = Gtk.button(primary, css: ["suggested-action"]) {
                answered.raise()
                BridgeMoveDesk.shared.primary(news)
                close()
            }
            first = first ?? button
            gtk_box_append(ptr(row), button)
        }
        gtk_box_append(ptr(content), row)
        Gtk.observe(UnsafeMutableRawPointer(window), "close-request") {
            if !answered.isRaised { onLeft() }
        }
        gtk_window_present(ptr(window))
        focus(first)
    }

    /// The keyboard starts on the step the person takes first. Left alone it lands on the line
    /// to run, and a selectable line that takes the keyboard opens selected from end to end.
    private static func focus(_ button: UnsafeMutablePointer<GtkWidget>?) {
        guard let button else { return }
        gtk_widget_grab_focus(button)
    }

    /// Whether one of the dialog's answers was pressed, read when the window closes.
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var raised = false

        var isRaised: Bool { lock.withLock { raised } }

        func raise() { lock.withLock { raised = true } }
    }
}
