import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Synchronization
import TailscodeCore

/// Answering the chats this computer reads from Claude Code's own folder, which takes a server here
/// (`LocalAnswer`): what that needs from a Linux desktop, who asked, and what goes on once it is there.
///
/// An answer waits in each chat that was given one, and one thing more on the sheet (`LocalAnswerWaits`).
/// Whatever shows the card holds a seat while it does, and the server is looked for while anything does.
/// Everything here is read and changed on the GTK thread; what `LocalAnswer` says is brought to it.
final class LocalAnswerDesk: @unchecked Sendable {
    static let shared = LocalAnswerDesk()

    weak var window: MainWindow?
    private var phase = LocalAnswer.Phase.idle
    private var waits = LocalAnswerWaits<ChatPane, @Sendable () -> Void>()
    private var seats: [ObjectIdentifier: UUID] = [:]
    /// Set for a picture of the card, which looks for nothing and hands nothing out.
    private(set) var isStaged = false
    private lazy var answer = LocalAnswer(environment: Self.environment())

    private static func environment() -> LocalAnswerEnvironment {
        LocalAnswerEnvironment(
            platform: .linux, watched: { LinuxLocalChats.current },
            password: { id in (try? LinuxProfileStore().password(for: id)) ?? nil },
            keepPassword: { password, id in
                do {
                    try LinuxProfileStore().keepPassword(password, for: id)
                } catch {
                    AppLog.write(.connection, "local answer: the line's password was not kept: \(error)")
                }
            },
            tailnetAddress: { MachineAddresses.onTailnet() },
            save: { profile, password in
                do {
                    try await ServerDirectory.shared.save(profile, password: password)
                    return .saved
                } catch {
                    return .failed(AgentErrorText.readable(error))
                }
            },
            changed: { phase in Gtk.onMain { LocalAnswerDesk.shared.moved(to: phase) } },
            log: { AppLog.write(.connection, $0) })
    }

    /// An answer to a chat that can only be watched: it stays where it was written, and `goOn` sends
    /// it once this computer's server is there.
    /// - Parameters:
    ///   - words: what the box held, nil where the press sent something else.
    ///   - said: that something else.
    ///   - message: the whole of what goes out, where it is words alone.
    func ask(
        in pane: ChatPane, words: String?, saying said: String?, message: String?,
        then goOn: @escaping @Sendable () -> Void
    ) {
        guard let entry = pane.entry else { return }
        begin(LocalAnswerWait(answering: entry, words: words, said: said, message: message), in: pane, then: goOn)
    }

    /// The card on a sheet, for what is asked where no chat's box is: a nudge from the chat list, a
    /// question put off, a new chat here, or setting this computer up for its own sake.
    /// - Parameter host: the window the sheet stands over, the main one when nil.
    func ask(
        _ wait: LocalAnswerWait, over host: Gtk.WeakWidget? = nil,
        then goOn: @escaping @Sendable () -> Void = {}
    ) {
        begin(wait, in: nil, then: goOn)
        LocalAnswerSheet.present(over: host?.widget ?? window?.window)
    }

    private func begin(
        _ wait: LocalAnswerWait, in pane: ChatPane?, then goOn: @escaping @Sendable () -> Void
    ) {
        waits.hold(wait, in: pane, then: goOn)
        changed()
    }

    /// The card of a pane was put away. What was typed is still in its box.
    func dismiss(in pane: ChatPane) {
        guard let chat = Self.chat(of: pane) else { return }
        waits.letGo(of: chat)
        changed()
    }

    /// The sheet was put away, and an answer that waits in a chat goes on waiting there.
    func dismissSheet() {
        waits.letGo(of: nil)
        changed()
    }

    /// The chats are on show no longer, so nothing waits to answer them.
    func dismissAll() {
        waits.letGoOfAll()
        changed()
    }

    private static func chat(of pane: ChatPane) -> LiveKey? { pane.entry.map(LiveKey.init) }

    /// The card of a pane, nil for one that asked for nothing or shows another chat. A pane that comes
    /// back to the chat it asked for has it again.
    ///
    /// There is none either until the first look has something to say, which takes a few milliseconds.
    /// This desk holds the seat for that long.
    func card(in pane: ChatPane) -> LocalAnswerCard? {
        guard let wait = waits.wait(in: pane, showing: Self.chat) else { return nil }
        guard hasWord else {
            sit(self)
            return nil
        }
        return card(for: wait, box: pane.draftText())
    }

    /// Whether there is anything to say yet, which there is not for the milliseconds a first look takes.
    var hasWord: Bool { phase != .idle }

    /// The card on the sheet, which says what was asked for.
    func card() -> LocalAnswerCard { card(for: waits.sheet, box: nil) }

    /// The card of an empty pane, which nothing waits behind whatever a chat elsewhere asked for.
    func standingCard() -> LocalAnswerCard { card(for: .nothing, box: nil) }

    private func card(for wait: LocalAnswerWait, box: String?) -> LocalAnswerCard {
        LocalAnswerCard.make(phase, on: .linux, asked: wait.asked(now: box), said: wait.said, startsWeek: false)
    }

    /// Whatever draws the card holds a seat for as long as it does.
    func sit(_ owner: AnyObject) {
        let id = ObjectIdentifier(owner)
        guard seats[id] == nil, !isStaged else { return }
        let seat = UUID()
        seats[id] = seat
        let answer = answer
        Task { await answer.open(seat) }
    }

    func leave(_ owner: AnyObject) {
        guard let seat = seats.removeValue(forKey: ObjectIdentifier(owner)) else { return }
        let answer = answer
        Task { await answer.close(seat) }
    }

    func press(_ press: LocalAnswerCard.Press) {
        if case .copy(let line) = press { Gtk.copyToClipboard(line) }
        guard !isStaged else { return }
        let answer = answer
        switch press {
        case .copy: Task { await answer.copied() }
        case .pasteLink:
            Gtk.readClipboardText { text in Task { await answer.paste(text ?? "") } }
        case .retry, .pro:
            Task { await answer.retry() }
        }
    }

    /// The app was opened or came back, and a line it handed out may have been pasted since.
    func wake() {
        guard !isStaged, LinuxLocalChats.current != nil else { return }
        let answer = answer
        Task { await answer.wake() }
    }

    private func moved(to phase: LocalAnswer.Phase) {
        guard !isStaged else { return }
        self.phase = phase
        changed()
        leave(self)
    }

    private func changed() {
        window?.localAnswerChanged()
        LocalAnswerSheet.redraw()
    }

    /// A server of this computer took the folder's place, however it was added: the chats are the same
    /// chats under the same names, every pane keeps the one it shows, and what waited goes out.
    func serverTookOver(_ profile: ConnectionProfile, backend: any CodingAgentBackend) {
        guard let window else { return }
        let isAwaited = !waits.isEmpty || LocalAnswerSheet.isOpen
        let released = waits.release(showing: Self.chat, box: { $0.draftText() })
        window.takeServer(profile, backend: backend)
        changed()
        LocalAnswerSheet.close()
        if isAwaited { window.raise() }
        if released.isEmpty { window.toast(LocalAnswerCard.connectedToast(on: .linux)) }
        for due in released.here {
            guard let pane = due.pane else {
                due.action()
                continue
            }
            let (wait, goOn) = (due.wait, due.action)
            pane.onceServed { [weak pane] in
                guard let pane, wait.goesOn(in: Self.chat(of: pane), words: pane.draftText()) else { return }
                goOn()
            } or: { LocalAnswerDesk.shared.sendAlone(wait, through: backend) }
        }
        send(released.elsewhere, leaving: released.left, through: backend)
    }

    /// The pane an answer was about to go out in went on to something else.
    private func sendAlone(_ wait: LocalAnswerWait, through backend: any CodingAgentBackend) {
        guard wait.isKept() else { return }
        if let errand = wait.errand {
            send([errand], leaving: [], through: backend)
        } else {
            send([], leaving: [wait], through: backend)
        }
    }

    /// Answers to chats no pane shows any more go straight to the server, and are let go of where they were
    /// typed once they are out. What has to be sent by hand is named with them.
    private func send(
        _ errands: [LocalAnswerErrand], leaving left: [LocalAnswerWait], through backend: any CodingAgentBackend
    ) {
        guard !errands.isEmpty || !left.isEmpty else { return }
        Task { [weak window] in
            let reasons = await LocalAnswerErrand.send(errands, through: backend)
            Gtk.onMain { [weak window] in
                for (errand, reason) in zip(errands, reasons) where reason == nil { self.letGo(of: errand) }
                window?.toast(LocalAnswerErrand.sentence(errands, reasons: reasons, left: left))
            }
            await window?.refresh()
        }
    }

    private func letGo(of errand: LocalAnswerErrand) {
        errand.forgetDraft()
        guard let words = errand.words else { return }
        window?.splitHost?.eachPane { pane in
            if Self.chat(of: pane) == LiveKey(errand.entry), pane.draftText() == words { pane.clearComposer() }
        }
    }

    /// One phase of the card held still, for a picture; nil has it look for a server again.
    func stage(_ phase: LocalAnswer.Phase?) {
        isStaged = phase != nil
        self.phase = phase ?? .idle
        changed()
    }

    /// Has the whole way walked with nothing of this computer's in it: whether a server is here is the self
    /// test's to say, the line's password stays in memory, and what is saved is an address nobody answers at.
    /// Nil gives this computer back.
    func rehearse(isServerHere: (@Sendable () -> Bool)?) {
        var environment = Self.environment()
        if let isServerHere {
            let passwords = Mutex<[String: String]>([:])
            environment.password = { id in passwords.withLock { $0[id] } }
            environment.keepPassword = { password, id in passwords.withLock { $0[id] = password } }
            environment.tailnetAddress = { nil }
            environment.probe = { _, _ in
                isServerHere() ? .ok(agentType: .claudeCode, version: "1.87.0") : .unreachable("")
            }
            let save = environment.save
            environment.save = { profile, _ in
                var nowhere = profile
                nowhere.baseURL = URL(string: "http://127.0.0.1:9")!
                return await save(nowhere, nil)
            }
        }
        phase = .idle
        answer = LocalAnswer(environment: environment)
    }
}
