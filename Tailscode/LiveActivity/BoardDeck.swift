import ActivityKit
import Foundation
import MidgarCore
import TailscodeCore

/// The boards standing on this device, one for each server, and the rows on them
/// (`LiveActivityBoard`): what lets `AppActivityController` hold a row exactly as it holds a card
/// of its own (`CardHandle`).
///
/// Each row is kept whole, as this process last wrote it or a push last showed it, and the board is
/// written from those, ranked and cut to what it carries, one write at a time per board. A push
/// from tailscode-server is the truth for every row it carries and takes off the board every row
/// it leaves out; a row this process just put on a board is said again with its next write. Every
/// call is made off the main thread, because each one may wait on ActivityKit's daemon.
final class BoardDeck: @unchecked Sendable {
    static let shared = BoardDeck()

    typealias State = ChatActivityAttributes.ContentState
    typealias Board = BoardActivityAttributes.ContentState

    private struct Standing {
        let activity: Activity<BoardActivityAttributes>
        var rows: [String: State]
        var news: String?
        var platform: ActivityState
        var token: String?
        var queue: Task<Void, Never>?
        var writing = 0
        /// The boards this process wrote last, so the echo of its own write is never read as a
        /// push that left rows out.
        var written: [Board] = []
        var watchers: [Task<Void, Never>] = []
        var followsTokens = false
        /// When this process last wrote the board, which rows only moving on wait
        /// `LiveActivityCadence.progressGap` from.
        var writtenAt = Date.distantPast
        /// When a push last showed the board, which is news already drawn: rows only moving on
        /// wait from it as from a write, and a server that pushes says them first.
        var pushedAt = Date.distantPast
        /// The last write was dated for a board nobody sees, so it is written again as the app
        /// leaves the screen.
        var datedUnseen = false
        /// The clock that writes the board once rows only moving on have waited out the gap.
        var held: Task<Void, Never>?
    }

    private struct Listener {
        let board: String
        let row: String?
        let contents: AsyncStream<State>.Continuation?
        let platforms: AsyncStream<ActivityState>.Continuation?
        let tokens: AsyncStream<String>.Continuation?
    }

    private let lock = NSLock()
    /// Held across asking iOS for a board, so two rows for one server never ask for two.
    private let asking = NSLock()
    private var boards: [String: Standing] = [:]
    private var listeners: [UUID: Listener] = [:]
    /// Nobody can see a board: the app is in front (`AppActivityController.isUnseen`).
    private var unseen = false

    /// The board a card's server keeps: its profile, or its name for a card from before profiles.
    static func key(_ attributes: ChatActivityAttributes) -> String {
        attributes.profileID ?? "server:\(attributes.serverName)"
    }

    static func key(_ attributes: BoardActivityAttributes) -> String { attributes.profileID }

    /// Puts the row on its server's board, asking iOS for the board when there is none.
    func add(_ attributes: ChatActivityAttributes, state: State, push: Bool) -> AppActivityController.Asked {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return .disabled }
        asking.lock()
        defer { asking.unlock() }
        let key = Self.key(attributes)
        if let boardID = lock.withLock({ () -> String? in
            guard var standing = boards[key], AppActivityController.isStanding(standing.platform) else { return nil }
            standing.rows[attributes.sessionID] = state
            boards[key] = standing
            return standing.activity.id
        }) {
            let handle = CardHandle(row: attributes, board: key, boardID: boardID)
            Task.detached { await self.flush(key, boardID: boardID, alert: nil, timestamp: Date()) }
            return .started(handle)
        }
        let content = Board.fitted([Board.Row(id: attributes.sessionID, card: state)], news: nil)
        do {
            let activity = try Activity.request(
                attributes: BoardActivityAttributes(profileID: key, serverName: attributes.serverName),
                content: Self.content(content), pushType: push ? .token : nil)
            track(activity, rows: [attributes.sessionID: state])
            return .started(CardHandle(row: attributes, board: key, boardID: activity.id))
        } catch {
            return .refused(error)
        }
    }

    /// Keeps the row and writes the board. A row that only moves on (`progress`) waits until
    /// `LiveActivityCadence.progressGap` has passed since the board was last written, and every row
    /// that waited goes in that one write, so a server with six busy chats is written as seldom as
    /// one.
    func write(
        _ key: String, row id: String, boardID: String, state: State, alert: AlertConfiguration?,
        timestamp: Date, progress: Bool = false
    ) async {
        let writesNow = lock.withLock { () -> Bool? in
            guard var standing = boards[key], standing.activity.id == boardID,
                standing.rows[id] != nil
            else { return nil }
            standing.rows[id] = state
            if alert != nil { standing.news = id }
            let waits = progress && alert == nil && hold(&standing, key: key, boardID: boardID)
            boards[key] = standing
            return !waits
        }
        guard writesNow == true else { return }
        await flush(key, boardID: boardID, alert: alert, timestamp: timestamp)
    }

    /// Whether rows only moving on wait out the gap since the board's last write, starting the
    /// clock that writes them once it has passed.
    private func hold(_ standing: inout Standing, key: String, boardID: String) -> Bool {
        let now = Date()
        let due = due(standing, now: now)
        guard due > now else { return false }
        guard standing.held == nil else { return true }
        let wait = due.timeIntervalSince(now)
        standing.held = Task.detached { [weak self] in
            guard (try? await Task.sleep(for: .seconds(wait))) != nil else { return }
            await self?.writeHeld(key, boardID: boardID)
        }
        return true
    }

    /// When rows only moving on may be written: once the gap has passed since the board was last
    /// drawn, by a write from here or by a push.
    private func due(_ standing: Standing, now: Date) -> Date {
        LiveActivityCadence.writeAt(
            urgent: false, lastWrite: max(standing.writtenAt, standing.pushedAt), now: now, unseen: unseen,
            serverPushes: now.timeIntervalSince(standing.pushedAt) < Self.pushesWithin)
    }

    /// How recently a push must have shown a board for its server to be taken as pushing it.
    private static let pushesWithin: TimeInterval = 90

    /// Writes the board its rows waited for, or waits again when a push said them meanwhile.
    private func writeHeld(_ key: String, boardID: String, leaving: Bool = false) async {
        let writes = lock.withLock { () -> Bool in
            guard var standing = boards[key], standing.activity.id == boardID, standing.held != nil || leaving
            else { return false }
            standing.held?.cancel()
            standing.held = nil
            let waits = !leaving && hold(&standing, key: key, boardID: boardID)
            boards[key] = standing
            return !waits
        }
        guard writes else { return }
        await flush(key, boardID: boardID, alert: nil, timestamp: Date())
    }

    /// Whether nobody can see a board. Rows that begin to wait from now on wait by the new gap.
    func setUnseen(_ value: Bool) {
        lock.withLock { unseen = value }
    }

    /// Writes every board whose rows wait out the gap, or that was last dated for nobody seeing it,
    /// as the app leaves the screen.
    func writeEveryHeld() async {
        let waiting: [(key: String, boardID: String)] = lock.withLock {
            boards.compactMap { key, standing in
                standing.held != nil || standing.datedUnseen ? (key, standing.activity.id) : nil
            }
        }
        for board in waiting { await writeHeld(board.key, boardID: board.boardID, leaving: true) }
    }

    /// Takes the row off its board, and ends the board with its last row.
    func remove(_ key: String, row id: String, boardID: String, timestamp: Date) async {
        let removed = lock.withLock { () -> Bool in
            guard var standing = boards[key], standing.activity.id == boardID,
                standing.rows.removeValue(forKey: id) != nil
            else { return false }
            if standing.news == id { standing.news = nil }
            boards[key] = standing
            return true
        }
        guard removed else { return }
        MidgarLog.info("Live Activity row \(id) left the board for \(key)", category: .chat)
        await flush(key, boardID: boardID, alert: nil, timestamp: timestamp)
    }

    func state(_ key: String, row id: String, boardID: String) -> State? {
        lock.withLock {
            guard let standing = boards[key], standing.activity.id == boardID else { return nil }
            return standing.rows[id]
        }
    }

    func platform(_ key: String, row id: String, boardID: String) -> ActivityState {
        lock.withLock {
            guard let standing = boards[key], standing.activity.id == boardID,
                standing.rows[id] != nil
            else { return .dismissed }
            return standing.platform
        }
    }

    func token(_ key: String, boardID: String) -> String? {
        lock.withLock {
            guard let standing = boards[key], standing.activity.id == boardID else { return nil }
            return standing.token
        }
    }

    func contents(_ key: String, row id: String, boardID: String) -> AsyncStream<State> {
        AsyncStream { continuation in
            listen(Listener(board: boardID, row: id, contents: continuation, platforms: nil, tokens: nil), continuation)
        }
    }

    func platforms(_ key: String, row id: String, boardID: String) -> AsyncStream<ActivityState> {
        AsyncStream { continuation in
            listen(Listener(board: boardID, row: id, contents: nil, platforms: continuation, tokens: nil), continuation)
        }
    }

    /// The board's tokens, the one it has given at once; the board starts listening for them the
    /// first time a row asks, which is after the launch has settled.
    func tokens(_ key: String, boardID: String) -> AsyncStream<String> {
        let stream = AsyncStream<String> { continuation in
            listen(Listener(board: boardID, row: nil, contents: nil, platforms: nil, tokens: continuation), continuation)
            if let token = token(key, boardID: boardID) { continuation.yield(token) }
        }
        followTokens(key, boardID: boardID)
        return stream
    }

    private func listen<Element>(_ listener: Listener, _ continuation: AsyncStream<Element>.Continuation) {
        let id = UUID()
        lock.withLock { listeners[id] = listener }
        continuation.onTermination = { [weak self] _ in
            self?.lock.withLock { _ = self?.listeners.removeValue(forKey: id) }
        }
    }

    private func listening(_ boardID: String) -> [Listener] {
        lock.withLock { listeners.values.filter { $0.board == boardID } }
    }

    /// Every row on every board iOS lists, taking up the boards this process does not hold yet:
    /// at launch, and whenever the app comes forward to a board a server started meanwhile. A
    /// second board for a server hands its rows to the first and ends.
    func standingRows() -> [(handle: CardHandle, state: State, platform: ActivityState)] {
        for activity in Activity<BoardActivityAttributes>.activities where activity.activityState != .dismissed {
            take(activity)
        }
        return lock.withLock {
            boards.flatMap { key, standing in
                standing.rows.map { id, state in
                    let attributes = ChatActivityAttributes(
                        sessionID: id, sessionTitle: state.title ?? "",
                        serverName: standing.activity.attributes.serverName, profileID: key)
                    return (CardHandle(row: attributes, board: key, boardID: standing.activity.id), state, standing.platform)
                }
            }
        }
    }

    /// A board ActivityKit started or listed: followed from now on, its rows handed back as cards.
    @discardableResult
    func take(_ activity: Activity<BoardActivityAttributes>) -> [CardHandle] {
        let key = Self.key(activity.attributes)
        let shown = activity.content.state
        let platform = activity.activityState
        enum Verdict { case known, merge(Activity<BoardActivityAttributes>), new }
        let verdict = lock.withLock { () -> Verdict in
            guard let standing = boards[key] else { return .new }
            if standing.activity.id == activity.id { return .known }
            return AppActivityController.isStanding(standing.platform) ? .merge(standing.activity) : .new
        }
        switch verdict {
        case .known:
            return []
        case .merge(let kept):
            lock.withLock {
                for row in shown.rows where boards[key]?.rows[row.id] == nil {
                    boards[key]?.rows[row.id] = row.card
                }
            }
            MidgarLog.info("Live Activity a second board for \(key) handed its rows over", category: .chat)
            let extra = Owned(activity: activity)
            let keptID = kept.id
            Task.detached {
                await extra.activity.end(nil, dismissalPolicy: .immediate)
                await self.flush(key, boardID: keptID, alert: nil, timestamp: Date())
            }
            return shown.rows.map { row in handle(row.id, key: key, activity: kept, title: row.card.title) }
        case .new:
            guard AppActivityController.isStanding(platform) else { return [] }
            track(activity, rows: Dictionary(shown.rows.map { ($0.id, $0.card) }, uniquingKeysWith: { _, new in new }))
            return shown.rows.map { row in handle(row.id, key: key, activity: activity, title: row.card.title) }
        }
    }

    private func handle(
        _ id: String, key: String, activity: Activity<BoardActivityAttributes>, title: String?
    ) -> CardHandle {
        CardHandle(
            row: ChatActivityAttributes(
                sessionID: id, sessionTitle: title ?? "", serverName: activity.attributes.serverName,
                profileID: key),
            board: key, boardID: activity.id)
    }

    private struct Owned: @unchecked Sendable {
        let activity: Activity<BoardActivityAttributes>
    }

    /// Follows a board's own life: what pushes show and where it stands. Every stream is subscribed
    /// off the main thread, for the reason `AppActivityController` gives for its cards.
    private func track(_ activity: Activity<BoardActivityAttributes>, rows: [String: State]) {
        let key = Self.key(activity.attributes)
        let owned = Owned(activity: activity)
        let id = activity.id
        let contents = Task.detached { [weak self] in
            for await content in owned.activity.contentUpdates {
                guard let self, self.boardShowed(content.state, key: key, boardID: id) else { return }
            }
        }
        let lifecycle = Task.detached { [weak self] in
            for await state in owned.activity.activityStateUpdates {
                guard let self, self.boardMoved(state, key: key, boardID: id) else { return }
            }
        }
        lock.withLock {
            boards[key]?.watchers.forEach { $0.cancel() }
            boards[key]?.held?.cancel()
            boards[key] = Standing(
                activity: activity, rows: rows, platform: activity.activityState,
                token: activity.pushToken.map(AppActivityController.hex), watchers: [contents, lifecycle])
        }
        MidgarLog.info("Live Activity board standing for \(key) with \(rows.count) rows", category: .chat)
    }

    private func followTokens(_ key: String, boardID: String) {
        let owned = lock.withLock { () -> Owned? in
            guard var standing = boards[key], standing.activity.id == boardID, !standing.followsTokens
            else { return nil }
            standing.followsTokens = true
            boards[key] = standing
            return Owned(activity: standing.activity)
        }
        guard let owned else { return }
        let tokens = Task.detached { [weak self] in
            for await token in owned.activity.pushTokenUpdates {
                guard let self, self.tokenArrived(AppActivityController.hex(token), key: key, boardID: boardID)
                else { return }
            }
        }
        lock.withLock { boards[key]?.watchers.append(tokens) }
    }

    private func tokenArrived(_ hex: String, key: String, boardID: String) -> Bool {
        let fresh = lock.withLock { () -> Bool? in
            guard var standing = boards[key], standing.activity.id == boardID else { return nil }
            guard standing.token != hex else { return false }
            standing.token = hex
            boards[key] = standing
            return true
        }
        guard let fresh else { return false }
        if fresh { for listener in listening(boardID) { listener.tokens?.yield(hex) } }
        return true
    }

    /// A push showed the board: every row it carries is the truth, every row it leaves out is off
    /// the board, and a row nothing here held is handed to the controller to take up. The echo of
    /// this process's own write is not news.
    private func boardShowed(_ shown: Board, key: String, boardID: String) -> Bool {
        enum Heard { case gone, echo, news(gone: [String], fresh: [String]) }
        let heard = lock.withLock { () -> Heard in
            guard var standing = boards[key], standing.activity.id == boardID else { return .gone }
            guard standing.writing == 0, !standing.written.contains(shown) else { return .echo }
            let ids = Set(shown.rows.map(\.id)).union(shown.hidden ?? [])
            let gone = standing.rows.keys.filter { !ids.contains($0) }
            let fresh = shown.rows.map(\.id).filter { standing.rows[$0] == nil }
            for row in shown.rows {
                standing.rows[row.id] = Self.keepingWhole(row.card, over: standing.rows[row.id])
            }
            for id in gone { standing.rows[id] = nil }
            standing.news = shown.news
            standing.pushedAt = Date()
            boards[key] = standing
            return .news(gone: gone, fresh: fresh)
        }
        let gone: [String]
        let fresh: [String]
        switch heard {
        case .gone: return false
        case .echo: return true
        case .news(let left, let new):
            gone = left
            fresh = new
        }
        if !gone.isEmpty {
            MidgarLog.info(
                "Live Activity board for \(key) no longer shows \(gone.joined(separator: ", "))", category: .chat)
        }
        let rows = lock.withLock { boards[key]?.rows ?? [:] }
        for listener in listening(boardID) {
            guard let row = listener.row else { continue }
            if gone.contains(row) {
                listener.platforms?.yield(.dismissed)
            } else if let state = rows[row] {
                listener.contents?.yield(state)
            }
        }
        if !fresh.isEmpty, let activity = lock.withLock({ boards[key]?.activity }) {
            let handles = fresh.map { handle($0, key: key, activity: activity, title: rows[$0]?.title) }
            Task { @MainActor in
                for handle in handles {
                    await AppActivityController.shared.adoptStarted(AppActivityController.StartedCard(handle: handle))
                }
            }
        }
        return true
    }

    /// A pushed row keeps the parts of its brief only this device can know, which a server never
    /// sends: how full the context is.
    private static func keepingWhole(_ pushed: State, over held: State?) -> State {
        guard var brief = pushed.brief, brief.fill == nil, let fill = held?.brief?.fill,
            !pushed.isSettled
        else { return pushed }
        brief.fill = fill
        var state = pushed
        state.brief = brief
        return state
    }

    private func boardMoved(_ platform: ActivityState, key: String, boardID: String) -> Bool {
        let known = lock.withLock { () -> Bool in
            guard var standing = boards[key], standing.activity.id == boardID else { return false }
            standing.platform = platform
            boards[key] = standing
            return true
        }
        guard known else { return false }
        for listener in listening(boardID) where listener.row != nil {
            listener.platforms?.yield(platform)
        }
        guard platform == .dismissed || platform == .ended else { return true }
        lock.withLock {
            if boards[key]?.activity.id == boardID {
                boards[key]?.watchers.forEach { $0.cancel() }
                boards[key]?.held?.cancel()
                boards[key] = nil
            }
        }
        MidgarLog.info("Live Activity board for \(key) \(platform == .dismissed ? "dismissed" : "ended")", category: .chat)
        return false
    }

    /// Writes the board as its rows stand now, after every write before it: composed when its turn
    /// comes, so a burst of rows changing at once is said by the last write in full. A board with
    /// no row left ends.
    private func flush(_ key: String, boardID: String, alert: AlertConfiguration?, timestamp: Date) async {
        let task = lock.withLock { () -> Task<Void, Never>? in
            guard var standing = boards[key], standing.activity.id == boardID else { return nil }
            let previous = standing.queue
            let owned = Owned(activity: standing.activity)
            standing.writing += 1
            standing.held?.cancel()
            standing.held = nil
            let next = Task.detached { [weak self] in
                await previous?.value
                guard let self else { return }
                let composed = self.lock.withLock { () -> (board: Board, unseen: Bool)? in
                    guard var standing = self.boards[key], standing.activity.id == boardID else { return nil }
                    let board = Board.fitted(
                        standing.rows.map { Board.Row(id: $0.key, card: $0.value) }, news: standing.news)
                    standing.written = Array((standing.written + [board]).suffix(8))
                    standing.writtenAt = Date()
                    standing.datedUnseen = self.unseen
                    if board.rows.isEmpty { standing.platform = .ended }
                    self.boards[key] = standing
                    return (board, self.unseen)
                }
                if let (composed, unseen) = composed {
                    if composed.rows.isEmpty {
                        MidgarLog.info("Live Activity board for \(key) ends with its last row", category: .chat)
                        await owned.activity.end(Self.content(composed), dismissalPolicy: .immediate, timestamp: timestamp)
                    } else {
                        await owned.activity.update(
                            Self.content(composed, unseen: unseen), alertConfiguration: alert, timestamp: timestamp)
                    }
                }
                self.lock.withLock { self.boards[key]?.writing -= 1 }
            }
            standing.queue = next
            boards[key] = standing
            return next
        }
        await task?.value
    }

    /// The board's content: redrawn by itself when one of its moving rows would next read as quiet,
    /// as relevant as its most relevant row. One written while nobody sees it (`unseen`) is dated
    /// past the longer gap its next write waits.
    static func content(_ board: Board, unseen: Bool = false) -> ActivityContent<Board> {
        let moved = board.rows.filter { !$0.card.isSettled }.map { row -> Date? in
            let detail = row.card.detail.flatMap(LiveActivityDetail.init(rawValue:))
            return detail?.wantsYou == true ? nil : row.card.brief?.moved
        }
        let stale = LiveActivityQuiet.boardStaleDate(
            moved: moved, now: Date(), ceiling: AppActivityController.staleAfter,
            grace: unseen ? LiveActivityCadence.unseenGap - LiveActivityCadence.progressGap : 0)
        let relevance = board.rows.map { row in
            row.card.detail.flatMap(LiveActivityDetail.init(rawValue:))?.relevance
                ?? (row.card.isSettled ? 10 : 50)
        }.max() ?? 10
        return ActivityContent(state: board, staleDate: stale, relevanceScore: relevance)
    }
}
