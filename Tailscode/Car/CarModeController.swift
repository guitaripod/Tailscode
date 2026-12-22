import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// Everything car mode does, apart from drawing it: it opens the Colosseum's tower for as long as car mode is up,
/// says each new ask and ending once, listens when the driver taps, reads what was said against the closed set, and
/// answers through the same roads the Colosseum and the notices use. The screen draws `Face` and forwards presses.
@MainActor
final class CarModeController {
    enum Talk: Equatable {
        case idle
        case listening(String)
        case sending(words: String, title: String, seconds: Int)
    }

    struct Face: Equatable {
        var board: CarFace
        var ask: AgentAskCard?
        var allowance: CommandRisk.Allowance?
        var armed: Bool
        var moving: Bool
        var talk: Talk
        var parkedReading: String?
        var subjectTitle: String?
    }

    private let hub = AgentsHub.shared
    private let voice = CarVoice(muted: CarModeController.isMuted)
    private let ear = CarEar()
    private let motion = CarMotionSource()
    private var desk = CarDesk()
    private var board = AgentBoard.empty
    private var boards: Task<Void, Never>?
    private var talk = Talk.idle
    private var armedUntil: Date?
    private var pendingSend: Task<Void, Never>?
    private var saidFreeLine = false
    private var opened = false
    weak var presenter: UIViewController?
    var onFace: ((Face) -> Void)?

    var face: Face {
        let ask = desk.current(in: board)
        let moving = motion.state == .moving
        return Face(
            board: CarFace.read(board, doneSince: desk.doneSince), ask: ask,
            allowance: ask.flatMap { $0.ask.isApproval ? CommandRisk.read($0.ask).allowance(moving: moving) : nil },
            armed: armedUntil.map { $0 > Date() } ?? false, moving: moving, talk: talk,
            parkedReading: moving ? nil : parkedReading, subjectTitle: desk.subject?.title)
    }

    private var parkedReading: String? {
        let finish = desk.subject?.finish ?? desk.lastFinishes.last ?? board.finished.max { $0.endedAt < $1.endedAt }
        guard let finish else { return nil }
        let said = finish.brief.said ?? finish.reason ?? finish.line
        return said.isEmpty ? nil : said
    }

    func open() {
        guard !opened else { return }
        opened = true
        UIApplication.shared.isIdleTimerDisabled = true
        AppActivityController.shared.isDriving = true
        hub.acquire()
        motion.onChange = { [weak self] state in self?.motionChanged(state) }
        motion.start()
        voice.say(CarLines.opening)
        boards = Task { [weak self] in
            guard let stream = await self?.hub.boards() else { return }
            for await next in stream {
                self?.absorb(next)
            }
        }
        MidgarLog.info("car mode opened", category: .lifecycle)
        #if DEBUG
            driveForDebug()
        #endif
        redraw()
    }

    func close() {
        guard opened else { return }
        opened = false
        boards?.cancel()
        pendingSend?.cancel()
        motion.stop()
        voice.hush()
        Task { await ear.cancel() }
        hub.release()
        UIApplication.shared.isIdleTimerDisabled = false
        AppActivityController.shared.isDriving = false
        MidgarLog.info("car mode closed", category: .lifecycle)
    }

    private func absorb(_ next: AgentBoard) {
        board = next
        let moving = motion.state == .moving
        for event in desk.hear(next) {
            switch event {
            case .ask(let card):
                desk.spoke(of: event)
                Theme.Haptics.needsYou()
                voice.say(
                    CarLines.ask(card, moving: moving, showsMachines: next.showsMachines), earcon: .needsYou, urgent: true)
            case .finished(let finishes):
                desk.spoke(of: event)
                let failed = finishes.allSatisfy { $0.outcome == .failed }
                Theme.Haptics.received()
                voice.say(
                    CarLines.finished(finishes, showsMachines: next.showsMachines), earcon: failed ? .failed : .done)
            }
        }
        redraw()
    }

    private func motionChanged(_ state: CarMotionReading.State) {
        if state == .parked {
            _ = desk.parked()
            if let card = desk.current(in: board) {
                voice.say(CarLines.ask(card, moving: false, showsMachines: board.showsMachines), earcon: .needsYou)
            }
        }
        redraw()
    }

    private func redraw() {
        onFace?(face)
    }

    func talkPressed() {
        if case .sending = talk {
            cancelSend()
            return
        }
        if ear.isListening {
            Task { await ear.finish() }
            return
        }
        voice.yieldForListening()
        talk = .listening("")
        redraw()
        ear.onWords = { [weak self] words in
            guard let self, case .listening = self.talk else { return }
            self.talk = .listening(words)
            self.redraw()
        }
        Task {
            let outcome = await ear.listen()
            if case .listening = talk { talk = .idle }
            redraw()
            switch outcome {
            case .heard(let words): perform(CarCommand.read(words), heard: words)
            case .nothing: break
            case .unavailable(let why): voice.say(why)
            }
        }
    }

    private func perform(_ command: CarCommand?, heard: String) {
        let kind = command.map { String(String(describing: $0).prefix { $0 != "(" }) } ?? "unheard"
        MidgarLog.info("car heard command \(kind)", category: .ui)
        guard let command else {
            voice.say(CarLines.notHeard)
            return
        }
        switch command {
        case .status: voice.say(CarLines.status(board, doneSince: desk.doneSince))
        case .readIt: readIt()
        case .again: voice.again()
        case .allow: allowSaid()
        case .deny: denyPressed()
        case .wait, .next: waitPressed()
        case .option(let number): choose(number)
        case .stop: stopSubject()
        case .quiet: voice.hush()
        case .cancel: cancelSend()
        case .reply(let words): reply(words)
        }
    }

    private func readIt() {
        if let finish = desk.subject?.finish {
            voice.say(CarLines.readOut(finish, showsMachines: board.showsMachines))
        } else if !desk.lastFinishes.isEmpty {
            for finish in desk.lastFinishes { voice.say(CarLines.readOut(finish, showsMachines: board.showsMachines)) }
        } else if let card = desk.current(in: board) {
            voice.say(CarLines.ask(card, moving: motion.state == .moving, showsMachines: board.showsMachines))
        } else {
            voice.say(CarLines.nothingToRead)
        }
    }

    private var moving: Bool { motion.state == .moving }

    /// A spoken allow: given at once where the ask allows a voice, arming the press where it needs one.
    private func allowSaid() {
        guard let card = desk.current(in: board) else {
            voice.say(CarLines.nothingWaiting)
            return
        }
        guard card.ask.isApproval else {
            voice.say(CarLines.ask(card, moving: moving, showsMachines: board.showsMachines))
            return
        }
        switch CommandRisk.read(card.ask).allowance(moving: moving) {
        case .voice:
            approve(card)
        case .press:
            armedUntil = Date().addingTimeInterval(4)
            voice.say(CarLines.pressToAllow)
            redraw()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(4.1))
                self?.redraw()
            }
        case .parked:
            voice.say(CarLines.parkToAllow)
        }
    }

    func allowPressed() {
        guard let card = desk.current(in: board), card.ask.isApproval else { return }
        guard CommandRisk.read(card.ask).allowance(moving: moving) != .parked else {
            voice.say(CarLines.parkToAllow)
            return
        }
        armedUntil = nil
        approve(card)
    }

    private func approve(_ card: AgentAskCard) {
        let driving = moving
        guard mayGo(driving: driving, retry: { [weak self] in self?.approve(card) }) else { return }
        Task {
            let outcome = await AgentsApprovalGate.confirm(
                reason: String(localized: "Approve a command for “\(card.title)”"), biometricOnly: driving)
            switch outcome {
            case .allowed:
                let reply = await hub.approve(card.id, ask: card.ask.id, allow: true, driving: driving)
                settle(reply, done: CarLines.allowed, card: card)
            case .cancelled:
                voice.say(CarLines.waiting(moving: moving))
                desk.wait(card)
                redraw()
            case .refused(let why):
                voice.say(CarLines.failed(why))
            }
        }
    }

    func denyPressed() {
        guard let card = desk.current(in: board) else {
            voice.say(CarLines.nothingWaiting)
            return
        }
        guard card.ask.isApproval else {
            waitPressed()
            return
        }
        Task {
            let reply = await hub.approve(card.id, ask: card.ask.id, allow: false)
            settle(reply, done: CarLines.denied, card: card)
        }
    }

    func waitPressed() {
        guard let card = desk.current(in: board) else {
            voice.say(CarLines.nothingWaiting)
            return
        }
        desk.wait(card)
        armedUntil = nil
        voice.say(CarLines.waiting(moving: moving))
        if let next = desk.current(in: board) {
            desk.spoke(of: .ask(next))
            voice.say(CarLines.ask(next, moving: moving, showsMachines: board.showsMachines), earcon: .needsYou)
        }
        redraw()
    }

    func choose(_ number: Int) {
        guard let card = desk.current(in: board), !card.ask.isApproval else {
            voice.say(CarLines.nothingWaiting)
            return
        }
        guard number >= 1, number <= card.ask.options.count else {
            voice.say(CarLines.notAnOption)
            return
        }
        let option = card.ask.options[number - 1]
        let driving = moving
        guard mayGo(driving: driving, retry: { [weak self] in self?.choose(number) }) else { return }
        Task {
            var reply = await hub.answer(card.id, ask: card.ask.id, option: option, driving: driving)
            if reply == .needsChat, case .question(let request) = card.ask.kind {
                let sent = await NoticeReplies.deliverAnswer(
                    [[option]], question: request, asked: card.ask.lead, sessionID: card.sessionID,
                    profileID: card.profileID, identifier: card.ask.id)
                reply = sent ? .sent : .failed(Localized.text("The machine didn't take it."))
            }
            settle(reply, done: CarLines.answered, card: card)
        }
    }

    private func settle(_ reply: AgentTower.Reply, done: String, card: AgentAskCard) {
        switch reply {
        case .sent:
            Theme.Haptics.success()
            voice.say(done)
        case .needsChat:
            desk.wait(card)
            voice.say(CarLines.waiting(moving: moving))
        case .failed(let why):
            Theme.Haptics.error()
            voice.say(CarLines.failed(why))
        }
        redraw()
    }

    private func stopSubject() {
        guard let subject = desk.subject else {
            voice.say(CarLines.nothingToReply)
            return
        }
        Task {
            let reply = await hub.stop(subject.key)
            switch reply {
            case .sent: voice.say(CarLines.stopped)
            case .needsChat: voice.say(CarLines.busy)
            case .failed(let why): voice.say(CarLines.failed(why))
            }
        }
    }

    private func reply(_ words: String) {
        guard let subject = desk.subject else {
            voice.say(CarLines.nothingToReply)
            return
        }
        pendingSend?.cancel()
        voice.say(CarLines.sending(words, to: subject.title))
        talk = .sending(words: words, title: subject.title, seconds: 3)
        redraw()
        pendingSend = Task { [weak self] in
            for left in stride(from: 2, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                if left > 0 {
                    self.talk = .sending(words: words, title: subject.title, seconds: left)
                    self.redraw()
                }
            }
            guard !Task.isCancelled, let self else { return }
            self.talk = .idle
            self.redraw()
            self.send(words, to: subject)
        }
    }

    private func cancelSend() {
        guard case .sending = talk else {
            voice.hush()
            return
        }
        pendingSend?.cancel()
        pendingSend = nil
        talk = .idle
        voice.hush()
        voice.say(CarLines.cancelled)
        redraw()
    }

    private func send(_ words: String, to subject: CarDesk.Subject) {
        let driving = moving
        guard mayGo(driving: driving, retry: { [weak self] in self?.send(words, to: subject) }) else { return }
        Task {
            if hub.isDemo {
                try? await Task.sleep(for: .milliseconds(400))
                voice.say(CarLines.sent)
                return
            }
            let card = board.needsYou.first { $0.id == subject.key }
            if let card, case .question(let request) = card.ask.kind {
                let sent = await NoticeReplies.deliverAnswer(
                    [[words]], question: request, asked: card.ask.lead, sessionID: subject.sessionID,
                    profileID: subject.profileID, identifier: card.ask.id)
                voice.say(sent ? CarLines.answered : CarLines.failed(Localized.text("The machine didn't take it.")))
                return
            }
            if board.working.contains(where: { $0.id == subject.key }) {
                let reply = await hub.nudge(subject.key, text: words)
                switch reply {
                case .sent: voice.say(CarLines.sent)
                case .needsChat: voice.say(CarLines.busy)
                case .failed(let why): voice.say(CarLines.failed(why))
                }
                return
            }
            let sent = await NoticeReplies.deliver(words, sessionID: subject.sessionID, profileID: subject.profileID)
            if sent { Theme.Haptics.send() }
            voice.say(sent ? CarLines.sent : CarLines.failed(Localized.text("The machine didn't take it.")))
        }
    }

    /// Whether a steer goes ahead: free while the car moves, said so once a drive on a copy without Pro; parked, the
    /// ordinary gate, which opens Pro over car mode and runs `retry` once Pro is open.
    private func mayGo(driving: Bool, retry: @escaping () -> Void) -> Bool {
        if driving {
            let wasOpen = SteerGate.isOpen
            guard SteerGate.mayProceed(driving: true) else { return false }
            if !wasOpen, !saidFreeLine {
                saidFreeLine = true
                voice.say(ProSteering.drivingFree)
            }
            return true
        }
        return SteerGate.steer(from: presenter, lead: .steer, retry)
    }

    /// `TAILSCODE_CAR_MUTED=1` (DEBUG) keeps the voice silent for a selftest or a screenshot while every line is still
    /// logged and announced.
    private static var isMuted: Bool {
        #if DEBUG
            ProcessInfo.processInfo.environment["TAILSCODE_CAR_MUTED"] == "1"
        #else
            false
        #endif
    }
}

#if DEBUG
    extension CarModeController {
        /// `TAILSCODE_CAR_DRIVE="3:wait;6:park;9:say=tell it to run the tests"` (DEBUG) plays presses, words heard and
        /// motion at the given seconds after car mode opens, for a selftest or a screenshot without a driver.
        func driveForDebug() {
            guard let script = ProcessInfo.processInfo.environment["TAILSCODE_CAR_DRIVE"] else { return }
            for step in script.split(separator: ";") {
                let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
                guard parts.count == 2, let seconds = Double(parts[0]) else { continue }
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(seconds))
                    self?.playForDebug(parts[1])
                }
            }
        }

        private func playForDebug(_ verb: String) {
            MidgarLog.info("car drive: \(verb)", category: .ui)
            if verb.hasPrefix("say=") {
                let words = String(verb.dropFirst(4))
                perform(CarCommand.read(words), heard: words)
                return
            }
            if verb.hasPrefix("hear=") {
                talk = .listening(String(verb.dropFirst(5)))
                redraw()
                return
            }
            switch verb {
            case "deny": denyPressed()
            case "wait": waitPressed()
            case "allow": allowPressed()
            case "talk": talkPressed()
            case "idle":
                talk = .idle
                redraw()
            case "park": motion.holdForDebug(.parked)
            case "move": motion.holdForDebug(.moving)
            default: break
            }
        }
    }
#endif
