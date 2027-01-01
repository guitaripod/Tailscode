import CodingAgentKit
import Foundation
import TailscodeCore

/// What a pane's row build needs besides the state, captured on the main loop whenever it changes
/// so the build never reads the pane from another thread.
struct PaneBuildContext: Sendable {
    var generation: UInt64 = 0
    var tail = 300
    var profileID = ""
    var sessionModel: String?
    var sessionProviderID: String?
    var models: [ModelInfo] = []
    /// The baseline of the newest prompt this device sent that the transcript does not hold yet
    /// (`PendingSendLedger.echoBaseline`), so a build can tell the server's running turn from the
    /// finished one before it without asking the pane.
    var echoBaseline: Int?
}

/// One state with its rows and its context fill, built off the main loop for one conversation of
/// one pane, numbered by the conversation it was built for.
struct PaneBuilt: Sendable {
    let generation: UInt64
    let state: ConversationState
    let rows: [TranscriptRow]
    let fill: ContextFill?
}

/// The road a conversation state takes from the hub to a pane's widgets without a main-loop post
/// per state.
///
/// The hub's lease fires `pull` once per clean-to-dirty transition on its stream task; `pull`
/// takes the newest frame and offers it to a single-flight pump, which builds rows off the main
/// loop — latest input only, one build in flight — and posts the result into a latest-wins slot.
/// The window's drain reads that slot between frames. At every stage the depth is one: a state
/// overtaken before it was built is never built, one built and overtaken before it was applied is
/// never applied, and the newest — a turn's ending included — is always the last one delivered.
final class PaneFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var lease: LiveLease?
    private var pump: SingleFlightPump<PaneBuildInput, PaneBuilt>?
    private var context = PaneBuildContext()
    private var built = LatestWins<PaneBuilt>()

    struct PaneBuildInput: Sendable {
        let state: ConversationState
        let context: PaneBuildContext
    }

    private static let tracing =
        ProcessInfo.processInfo.environment["TAILSCODE_DRIVE"] != nil && !Soak.isOn

    /// Connects a lease to a fresh pump that builds with `builder` and wakes `drain` when a build
    /// lands. Each connection delivers into a slot of its own, so a build an earlier one still had
    /// running lands where nobody looks instead of over the new one's.
    func attach(lease: LiveLease, builder: TranscriptRowBuilder, drain: TileDrain) {
        let built = LatestWins<PaneBuilt>()
        let pump = SingleFlightPump<PaneBuildInput, PaneBuilt>(
            work: { input in Self.build(input, with: builder) },
            deliver: { [weak drain] result in
                if built.post(result) { drain?.wake() }
            })
        lock.lock()
        self.lease = lease
        self.pump?.cancel()
        self.pump = pump
        self.built = built
        lock.unlock()
    }

    /// Lets go of the lease and the pump; a build still running is never delivered.
    func detach() {
        lock.lock()
        let pump = self.pump
        self.pump = nil
        lease = nil
        built = LatestWins<PaneBuilt>()
        lock.unlock()
        pump?.cancel()
    }

    /// The lease's dirty signal: the newest frame, offered to the pump. O(1) on any thread. Taken
    /// and offered in one step, so two threads pulling at once cannot offer in the other order.
    func pull() {
        lock.lock()
        defer { lock.unlock() }
        guard let pump, let frame = lease?.take() else { return }
        pump.offer(PaneBuildInput(state: frame.state, context: context))
    }

    /// Builds what the pane shows again, for a theme or a wider window of history, through the
    /// same pump, so a rebuild can never race the stream's own builds.
    ///
    /// The state is the newest the feed has had, which may be one the pane has not been shown
    /// yet; `state`, the one the pane holds, stands in only where the feed has had none. Offering
    /// the pane's own threw the newer one away: a new chat was told its transcript had loaded, asked
    /// for a rebuild in the same moment, and went on holding its first message for a load that had
    /// already come, until something else happened in the chat.
    func rebuild(_ state: ConversationState) {
        lock.lock()
        defer { lock.unlock() }
        let context = self.context
        pump?.again { PaneBuildInput(state: $0?.state ?? state, context: context) }
    }

    func update(_ change: (inout PaneBuildContext) -> Void) {
        lock.lock()
        change(&context)
        lock.unlock()
    }

    var hasBuilt: Bool { slot.isDirty }

    func takeBuilt() -> PaneBuilt? { slot.take() }

    private var slot: LatestWins<PaneBuilt> {
        lock.lock()
        defer { lock.unlock() }
        return built
    }

    private static func build(_ input: PaneBuildInput, with builder: TranscriptRowBuilder)
        -> PaneBuilt
    {
        let state = input.state
        let context = input.context
        let messages = MessageWindow.tail(of: state.messages, limit: context.tail)
        let started = Date()
        let profileID = context.profileID
        let rows = builder.rows(
            state: state, messages: messages,
            turnOpen: PendingSendLedger.turnIsOpen(
                running: state.status == .running, messages: state.messages,
                echoBaseline: context.echoBaseline),
            modelName: { selection in
                ModelCatalogStore.cached(profileID).first { $0.selection == selection }?.name
            })
        if tracing {
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            FileHandle.standardOutput.write(
                Data("BUILD \(messages.count) messages -> \(rows.count) rows in \(ms)ms\n".utf8))
        }
        let fill = ContextFill.read(
            messages: state.messages, sessionModel: context.sessionModel,
            sessionProvider: context.sessionProviderID, catalog: context.models)
        return PaneBuilt(
            generation: context.generation, state: state, rows: rows, fill: fill)
    }
}
