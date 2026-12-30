import CodingAgentKit
import TailscodeCore
import UIKit

/// One turn read as the chat reads it: the rows `ChatRowBuilder` makes of the turn's own
/// messages, drawn by the chat's own cells, so prose, code, tables, pictures, work and cards look
/// and behave in the phone's account sheet exactly as they do in the conversation under it. The
/// turn's result stands at its foot. It holds no state of its own that the chat also holds: what
/// is opened here is open there.
@MainActor
final class TurnFeedView: UIView, UICollectionViewDelegate {
    private weak var chat: ChatViewController?
    let turnID: String
    private(set) var list: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private(set) var rows: [String: ChatRow] = [:]
    private(set) var order: [String] = []
    private var messages: [ChatMessage] = []
    private var result: NeuralAccount.Result?
    private var env: BrainAccountEnv?
    private var allowed: Set<String>?

    /// Somebody moved the page by hand.
    var onUserScroll: (() -> Void)?

    private static let resultID = "feed:result"

    init(chat: ChatViewController, turnID: String) {
        self.chat = chat
        self.turnID = turnID
        super.init(frame: .zero)
        var config = UICollectionLayoutListConfiguration.themed(.plain)
        config.showsSeparators = false
        config.backgroundColor = .clear
        list = TranscriptListView(frame: .zero, collectionViewLayout: TranscriptLayout(config: config))
        list.backgroundColor = .clear
        list.alwaysBounceVertical = true
        list.allowsSelection = false
        list.contentInsetAdjustmentBehavior = .never
        list.selfSizingInvalidation = .enabled
        list.delegate = self
        list.accessibilityLabel = Localized.text("The agent's account of this turn")
        ChatViewController.registerTranscriptCells(on: list)
        list.register(BrainItemCell.self, forCellWithReuseIdentifier: Self.resultID)
        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: list) {
            [weak self] collection, indexPath, id in
            self?.cell(collection, indexPath: indexPath, id: id)
        }
        addSubview(list)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        list.frame = bounds
    }

    var bottomInset: CGFloat {
        get { list.contentInset.bottom }
        set { list.contentInset.bottom = newValue }
    }

    /// Takes the turn as it now stands. `shownSteps` narrows it to the steps a filter or a stage
    /// leaves; nil is the whole turn.
    func show(env newEnv: BrainAccountEnv, shownSteps: Set<String>?, result newResult: NeuralAccount.Result?) {
        env = newEnv
        allowed = shownSteps
        result = shownSteps == nil ? newResult : nil
        refresh()
    }

    /// Builds the rows again from what the chat holds now, redrawing only the ones that changed.
    func refresh() {
        guard let chat else { return }
        messages = turnMessages(in: chat)
        let made = chat.feedRows(of: messages)
        let previous = rows
        rows = Dictionary(made.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ids = made.map(\.id).filter { rows[$0] != nil }
        var seen = Set<String>()
        ids = ids.filter { seen.insert($0).inserted }
        if result?.isEmpty == false { ids.append(Self.resultID) }
        order = ids
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids, toSection: 0)
        let standing = Set(dataSource.snapshot().itemIdentifiers)
        var redrawn: [String] = []
        var replaced: [String] = []
        for id in ids where standing.contains(id) {
            if id == Self.resultID {
                redrawn.append(id)
                continue
            }
            guard let old = previous[id], let new = rows[id], old != new else { continue }
            if TranscriptCellPlan.row(old).reuseID == TranscriptCellPlan.row(new).reuseID {
                redrawn.append(id)
            } else {
                replaced.append(id)
            }
        }
        if !redrawn.isEmpty { snapshot.reconfigureItems(redrawn) }
        if !replaced.isEmpty { snapshot.reloadItems(replaced) }
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// Draws again rows whose picture arrived or whose card was opened.
    func remeasure(_ ids: Set<String>) {
        var snapshot = dataSource.snapshot()
        let standing = snapshot.itemIdentifiers.filter(ids.contains)
        guard !standing.isEmpty else { return }
        snapshot.reconfigureItems(standing)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// The person's prompt and everything the agent did about it, narrowed to what is shown.
    private func turnMessages(in chat: ChatViewController) -> [ChatMessage] {
        let all = chat.pictureSource?.messages ?? chat.viewModel.state.messages
        guard let start = all.firstIndex(where: { $0.id == turnID }) else { return [] }
        let end = all[start...].firstIndex { $0.role == .user } ?? all.endIndex
        let prompt = all[..<start].last { $0.role == .user }
        let turn = Array(all[start..<end])
        guard let allowed else { return (prompt.map { [$0] } ?? []) + turn }
        return turn.compactMap { message in
            var narrowed = message
            narrowed.parts = message.parts.filter { allowed.contains("\(message.id):\($0.id)") }
            return narrowed.parts.isEmpty ? nil : narrowed
        }
    }

    private func cell(_ collection: UICollectionView, indexPath: IndexPath, id: String) -> UICollectionViewCell? {
        if id == Self.resultID {
            let cell = collection.dequeueReusableCell(withReuseIdentifier: id, for: indexPath) as! BrainItemCell
            guard let env, let result else { return cell }
            let view = (cell.content as? BrainResultView) ?? BrainResultView()
            if cell.content !== view { cell.install(view) }
            view.configure(result: result, env: env)
            return cell
        }
        guard let chat, let row = rows[id] else {
            return collection.dequeueReusableCell(withReuseIdentifier: TextBubbleCell.reuseID, for: indexPath)
        }
        let cell = chat.feedCell(collection, indexPath, id, row: row, feed: self)
        (cell as? RowGapCell)?.gapAbove = gap(before: indexPath.item)
        return cell
    }

    private func gap(before index: Int) -> CGFloat {
        guard order.indices.contains(index), let row = rows[order[index]] else { return Theme.Spacing.m }
        let previous = index > 0 ? rows[order[index - 1]] : nil
        func stamp(_ row: ChatRow?) -> Bool {
            if case .timestamp? = row?.content { return true }
            return false
        }
        return ChatSpacing.gap(
            from: previous.map(ChatSpacing.rowClass(of:)), to: ChatSpacing.rowClass(of: row),
            sameSend: previous.map { $0.role == .user && row.role == .user && $0.messageID == row.messageID } ?? false,
            metrics: Theme.Chat.metrics, previousIsStamp: stamp(previous), nextIsStamp: stamp(row))
    }

    // MARK: Places

    /// The row that shows a step: its own words, or the run of work it is part of.
    private func rowID(showing step: String) -> String? {
        if let exact = order.first(where: { $0 == step || $0.hasPrefix(step + ":") }) { return exact }
        let call = messages.lazy.flatMap { message in
            message.parts.lazy.compactMap { part -> String? in
                guard "\(message.id):\(part.id)" == step, case .tool(let call) = part.kind else { return nil }
                return call.id
            }
        }.first
        guard let call else { return nil }
        return order.first { id in
            switch rows[id]?.content {
            case .activity(let steps):
                return steps.contains { if case .tool(let held) = $0 { return held.id == call } else { return false } }
            default: return false
            }
        }
    }

    func reveal(step: String, animated: Bool) {
        guard let id = rowID(showing: step), let path = dataSource.indexPath(for: id) else { return }
        list.layoutIfNeeded()
        list.scrollToItem(at: path, at: .top, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    /// Opens the run of work a step is in.
    func open(step: String) {
        guard let chat, let id = rowID(showing: step), case .activity? = rows[id]?.content,
            !chat.expandedReasoning.contains(id)
        else { return }
        chat.toggleReasoning(id)
    }

    private var foldableIDs: [String] {
        order.filter { if case .activity? = rows[$0]?.content { return true } else { return false } }
    }

    var hasOpenLines: Bool {
        guard let chat else { return false }
        return foldableIDs.contains { chat.expandedReasoning.contains($0) }
    }

    func setAllLines(open: Bool) {
        guard let chat else { return }
        let ids = foldableIDs.filter { chat.expandedReasoning.contains($0) != open }
        for id in ids {
            if open { chat.expandedReasoning.insert(id) } else { chat.expandedReasoning.remove(id) }
        }
        remeasure(Set(ids))
    }

    func scrollToEnd(animated: Bool) {
        list.layoutIfNeeded()
        let target = max(-list.contentInset.top, list.contentSize.height + list.contentInset.bottom - list.bounds.height)
        list.setContentOffset(
            CGPoint(x: 0, y: target), animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    func scrollToStart(animated: Bool) {
        list.setContentOffset(.zero, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    var isAtEnd: Bool {
        list.contentOffset.y >= list.contentSize.height + list.contentInset.bottom - list.bounds.height - 4
    }

    // MARK: Hands on the page

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { onUserScroll?() }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
        point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let path = indexPaths.first, let id = dataSource.itemIdentifier(for: path),
            let words = words(of: id), let env
        else { return nil }
        return UIContextMenuConfiguration.offering(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [
                UIAction(title: NeuralReading.copyLabel, image: UIImage(systemName: "doc.on.doc")) { _ in
                    env.copyText(words)
                },
                UIAction(title: NeuralReading.replyLabel, image: UIImage(systemName: "arrowshape.turn.up.left")) {
                    [weak self] _ in
                    self?.chat?.replyFromFeed(words)
                },
            ])
        }
    }

    private func words(of id: String) -> String? {
        switch rows[id]?.content {
        case .text(let text): return text
        case .code(let block): return block.source
        default: return nil
        }
    }
}
