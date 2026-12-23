import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarCore
import TailscodeCore

/// Answering the chats this Mac reads from Claude Code's own folder, which takes a server here
/// (`LocalAnswer`): what that needs from a Mac, who asked, and what goes on once it is there.
///
/// An answer waits in each chat that was given one, and one thing more on the sheet (`LocalAnswerWaits`).
/// Whatever shows the card holds a seat while it does, and the server is looked for while anything does.
@MainActor
final class LocalAnswerDesk {
    static let shared = LocalAnswerDesk()
    /// What the card says has moved, or it stands somewhere else.
    static let didChange = Notification.Name("LocalAnswerDesk.didChange")

    weak var hub: MainWindowController?
    private var phase = LocalAnswer.Phase.idle
    private var waits = LocalAnswerWaits<TranscriptViewController, @MainActor () -> Void>()
    private var seats: [ObjectIdentifier: UUID] = [:]
    /// Set in a launch that only looks at the app, and for a picture of the card: nothing is looked for then,
    /// above all not the server this Mac may really run, and no press goes further than the clipboard.
    private var isStaged = StagedRun.isOn
    private lazy var answer = LocalAnswer(environment: Self.environment())

    private static func environment() -> LocalAnswerEnvironment {
        LocalAnswerEnvironment(
            platform: .mac, watched: { await MacLocalChats.current },
            password: { id in (try? KeychainSecretStore().value(for: id)) ?? nil },
            keepPassword: { password, id in
                do {
                    try KeychainSecretStore().setValue(password, for: id)
                } catch {
                    MidgarLog.info("local answer: the line's password was not kept: \(error)", category: .connection)
                }
            },
            tailnetAddress: { TailnetStatusMac.localAddress() },
            save: { profile, password in await LocalAnswerDesk.shared.save(profile, password: password) },
            changed: { _ in Task { @MainActor in await LocalAnswerDesk.shared.read() } },
            log: { MidgarLog.info($0, category: .connection) })
    }

    /// An answer to a chat that can only be watched: it stays where it was written, and `goOn` sends
    /// it once this Mac's server is there.
    /// - Parameters:
    ///   - words: what the box held, nil where the press sent something else.
    ///   - said: that something else.
    ///   - message: the whole of what goes out, where it is words alone.
    func ask(
        in pane: TranscriptViewController, words: String?, saying said: String?, message: String?,
        then goOn: @escaping @MainActor () -> Void
    ) {
        guard let entry = pane.currentEntry else { return }
        begin(LocalAnswerWait(answering: entry, words: words, said: said, message: message), in: pane, then: goOn)
    }

    /// The card on a sheet, for what is asked where no chat's box is: a nudge from the chat list, a
    /// question put off, a new chat here, or setting this Mac up for its own sake.
    func ask(_ wait: LocalAnswerWait, over window: NSWindow?, then goOn: @escaping @MainActor () -> Void = {}) {
        begin(wait, in: nil, then: goOn)
        LocalAnswerSheet.present(over: window)
    }

    private func begin(
        _ wait: LocalAnswerWait, in pane: TranscriptViewController?, then goOn: @escaping @MainActor () -> Void
    ) {
        waits.hold(wait, in: pane, then: goOn)
        TailscodeFunnel.answerSetupOpened()
        changed()
    }

    /// The card of a pane was put away. What was typed is still in its box.
    func dismiss(in pane: TranscriptViewController) {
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

    private static func chat(of pane: TranscriptViewController) -> LiveKey? {
        pane.currentEntry.map(TileRuntime.key)
    }

    /// The card of a pane, nil for one that asked for nothing or shows another chat. A pane that comes
    /// back to the chat it asked for has it again.
    ///
    /// There is none either until the first look has something to say, which takes a few milliseconds.
    /// This desk holds the seat for that long.
    func card(in pane: TranscriptViewController) -> LocalAnswerCard? {
        guard let wait = waits.wait(in: pane, showing: Self.chat) else { return nil }
        guard phase != .idle else {
            sit(self)
            return nil
        }
        return card(for: wait, box: pane.composer.draftText)
    }

    /// The card on the sheet, which says what was asked for.
    func card() -> LocalAnswerCard { card(for: waits.sheet, box: nil) }

    /// The card of an empty window, which nothing waits behind whatever a chat elsewhere asked for.
    func standingCard() -> LocalAnswerCard { card(for: .nothing, box: nil) }

    private func card(for wait: LocalAnswerWait, box: String?) -> LocalAnswerCard {
        LocalAnswerCard.make(
            phase, on: .mac, asked: wait.asked(now: box), said: wait.said,
            startsWeek: ProAccess.shared.canStartProWeek && !SteerGate.isOpen)
    }

    /// Whatever draws the card holds a seat for as long as it does.
    func sit(_ owner: AnyObject) {
        let id = ObjectIdentifier(owner)
        guard seats[id] == nil, !isStaged else { return }
        let seat = UUID()
        seats[id] = seat
        Task { await answer.open(seat) }
    }

    func leave(_ owner: AnyObject) {
        guard let seat = seats.removeValue(forKey: ObjectIdentifier(owner)) else { return }
        Task { await answer.close(seat) }
    }

    func press(_ press: LocalAnswerCard.Press) {
        if case .copy(let line) = press { RowKit.copyToClipboard(line) }
        guard !isStaged else { return }
        switch press {
        case .copy:
            TailscodeFunnel.commandCopied()
            Task { await answer.copied() }
        case .pasteLink:
            let text = NSPasteboard.general.string(forType: .string) ?? ""
            Task { await answer.paste(text) }
        case .retry:
            Task { await answer.retry() }
        case .pro:
            hub?.presentPro(placement: .feature) { [weak self] in
                guard let self else { return }
                Task { await self.answer.retry() }
            }
        }
    }

    /// The app was opened or came back, and a line it handed out may have been pasted since.
    func wake() {
        guard !isStaged, MacLocalChats.current != nil else { return }
        Task { await answer.wake() }
    }

    private func read() async {
        guard !isStaged else { return }
        phase = await answer.phase
        changed()
        leave(self)
    }

    private func changed() {
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// A free copy that already has a server of its own takes this one with its Pro week, which the
    /// waiting answer is about to start anyway.
    private func save(_ profile: ConnectionProfile, password: String?) -> FirstRunSave {
        let isFirst = TailscodeFunnel.isFirstMachine
        do {
            do {
                try ServerDirectory.shared.save(profile, password: password)
            } catch is ServerDirectory.ProRequired {
                guard waits.steers, SteerGate.mayProceed() else { return .needsPro }
                try ServerDirectory.shared.save(profile, password: password)
            }
            if isFirst { TailscodeFunnel.answerSetupFinished() }
            return .saved
        } catch {
            return .failed(AgentErrorText.readable(error))
        }
    }

    /// A server of this Mac took the folder's place, however it was added: the chats are the same
    /// chats under the same names, every window keeps the one it shows, and what waited goes out.
    func serverTookOver(_ profile: ConnectionProfile) {
        guard let hub, let backend = ServerDirectory.shared.backend(for: profile) else { return }
        ModelNews.expectFirstCatalog(of: profile.id)
        hub.reseat(profile, through: backend)
        hub.terminalPane.forget(profileID: profile.id)
        if let entry = hub.currentEntry, entry.profileID == profile.id {
            hub.retargetTerminal(to: entry, backend: backend)
        }
        let isAwaited = !waits.isEmpty || LocalAnswerSheet.isOpen
        let released = waits.release(showing: Self.chat, box: { $0.composer.draftText })
        changed()
        LocalAnswerSheet.close { [weak self] in
            Task {
                await hub.sidebar.refresh()
                await hub.refreshUsage()
            }
            hub.refreshWelcome()
            if isAwaited { hub.comeForward() }
            if released.isEmpty { hub.toast(LocalAnswerCard.connectedToast(on: .mac)) }
            self?.goOn(released, through: backend)
        }
    }

    /// Sends everything that waited. Where the week ended meanwhile all of it waits for Pro at once: turned
    /// down one by one, only the last would go out with it.
    private func goOn(
        _ released: LocalAnswerWaits<TranscriptViewController, @MainActor () -> Void>.Release,
        through backend: any CodingAgentBackend
    ) {
        let steers = !released.elsewhere.isEmpty || released.here.contains { $0.wait.steers }
        guard !steers || !SteerGate.showsLock
            || SteerGate.steer({ [weak self] in self?.goOn(released, through: backend) })
        else { return }
        for due in released.here { due.action() }
        send(released.elsewhere, leaving: released.left, through: backend)
    }

    /// Answers to chats no pane shows any more go straight to the server, and are let go of where they were
    /// typed once they are out. What has to be sent by hand is named with them.
    private func send(
        _ errands: [LocalAnswerErrand], leaving left: [LocalAnswerWait], through backend: any CodingAgentBackend
    ) {
        guard !errands.isEmpty || !left.isEmpty,
            errands.isEmpty || SteerGate.steer({ [weak self] in self?.send(errands, leaving: left, through: backend) })
        else { return }
        Task {
            let reasons = await LocalAnswerErrand.send(errands, through: backend)
            for (errand, reason) in zip(errands, reasons) where reason == nil { letGo(of: errand) }
            hub?.toast(LocalAnswerErrand.sentence(errands, reasons: reasons, left: left))
            await hub?.sidebar.refresh()
        }
    }

    private func letGo(of errand: LocalAnswerErrand) {
        errand.forgetDraft()
        guard let words = errand.words else { return }
        hub?.splitPanes.eachPane { pane in
            if Self.chat(of: pane) == TileRuntime.key(errand.entry) { pane.composer.clearIfUnchanged(from: words) }
        }
    }

    #if DEBUG
        /// One phase of the card held still, for a picture.
        func stage(_ phase: LocalAnswer.Phase) {
            isStaged = true
            self.phase = phase
            changed()
        }

        private static var rehearsedPasswords: [String: String] = [:]

        /// Has the whole way walked with nothing of this Mac's in it: whether a server is here is the check's to
        /// say, the line's password stays in memory, and what is saved is an address nobody answers at.
        func rehearse(isServerHere: @escaping @MainActor () -> Bool) {
            var rehearsal = Self.environment()
            rehearsal.password = { id in await MainActor.run { Self.rehearsedPasswords[id] } }
            rehearsal.keepPassword = { password, id in await MainActor.run { Self.rehearsedPasswords[id] = password } }
            rehearsal.tailnetAddress = { nil }
            rehearsal.probe = { _, _ in
                await isServerHere() ? .ok(agentType: .claudeCode, version: "1.87.0") : .unreachable("")
            }
            rehearsal.save = { profile, _ in
                var nowhere = profile
                nowhere.baseURL = URL(string: "http://127.0.0.1:9")!
                return await LocalAnswerDesk.shared.save(nowhere, password: nil)
            }
            answer = LocalAnswer(environment: rehearsal)
            isStaged = false
        }
    #endif
}
