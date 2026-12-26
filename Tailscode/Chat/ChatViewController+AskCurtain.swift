import MidgarCore
import QuartzCore
import TailscodeCore
import UIKit

/// The order an ask arrives in, by Core's `AskCurtain`: the card waits for the words before it,
/// then blooms in while the page glides up to meet it, and the needs-you tap starts with it
/// rather than before it.
extension ChatViewController {
    /// The rows that wait on the person: the question and the approval the agent is asking for now.
    var askRowIDs: [String] {
        [
            pendingQuestion.map { "question:\($0.id)" },
            pendingPermission.map { "permission:\($0.id)" },
        ].compactMap { $0 }
    }

    var heldAsks: Set<String> { askCurtain.held }

    /// Decides which asks stay off the page for this pass, and comes back when one may come.
    func closeAskCurtain() {
        let pass = askCurtain.pass(
            asks: askRowIDs, shown: lastRenderedIDs, opened: hasRevealed,
            writing: cascade.key != nil && cascade.owes, at: CACurrentMediaTime())
        askCurtainWake?.cancel()
        askCurtainWake = nil
        guard let wakeAt = pass.wakeAt else { return }
        let wait = max(0, wakeAt - CACurrentMediaTime())
        askCurtainWake = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled else { return }
            self.askCurtainWake = nil
            self.render(self.viewModel.state)
        }
    }

    /// Called on every frame of the hand and when it gives up: the moment it has nothing left to
    /// write starts the beat before the held asks come.
    func liftAskCurtainIfWritten() {
        guard askCurtain.isWaitingOnWords, !(cascade.key != nil && cascade.owes) else { return }
        closeAskCurtain()
    }

    /// The needs-you tap and what VoiceOver says, kept for the moment the card lands when this
    /// pass is dropping one in, and given at once otherwise.
    func feelAsk(_ feedback: @escaping () -> Void) {
        if askDropPlanned {
            askLandingFeedback.append(feedback)
        } else {
            feedback()
        }
    }

    /// Where each row on screen stands before a pass that brings an ask, by id, in the view's own
    /// coordinates: the ask can make room by moving them in the same frame (a short conversation
    /// sits on the floor and is pushed up whole), and they glide from here instead.
    func askPlaces() -> [String: CGFloat] {
        var places: [String: CGFloat] = [:]
        for cell in collectionView.visibleCells {
            guard let path = collectionView.indexPath(for: cell),
                let id = dataSource.itemIdentifier(for: path)
            else { continue }
            places[id] = cell.convert(cell.bounds, to: view).minY
        }
        return places
    }

    /// Puts every arriving card where its bloom starts and every row the pass moved back where it
    /// stood, in the frame the list took the card: the list draws once before its update finishes,
    /// and that frame must show the page as it was, not the card already in place.
    func poseArrivingAsks(_ ids: [String], from places: [String: CGFloat]) {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        collectionView.layoutIfNeeded()
        updateTranscriptInsets()
        collectionView.layoutIfNeeded()
        let arriving = Set(ids)
        var moved: [UICollectionViewCell] = []
        var lowest: (y: CGFloat, shift: CGFloat)?
        for cell in collectionView.visibleCells {
            guard let path = collectionView.indexPath(for: cell),
                let id = dataSource.itemIdentifier(for: path), !arriving.contains(id),
                let before = places[id]
            else { continue }
            let now = cell.convert(cell.bounds, to: view).minY
            let shift = before - now
            if now > (lowest?.y ?? -.infinity) { lowest = (now, shift) }
            guard abs(shift) > 0.5, AskArrival.hold(cell, by: shift) else { continue }
            moved.append(cell)
        }
        let lift = lowest?.shift ?? 0
        let cards = arrivingCells(ids).compactMap { $0 as? AskArrivalCell }
        cards.forEach { AskArrival.pose($0, lift: lift) }
        askPose = AskPose(lift: lift, rows: moved, cards: cards)
    }

    /// Puts every arriving card where its bloom starts, for a pass that moves the page itself
    /// (a send rising, the thinking row coming in) and so leaves the rows to it.
    func poseArrivingCards(_ ids: [String]) {
        guard !ids.isEmpty, !UIAccessibility.isReduceMotionEnabled else { return }
        arrivingCells(ids).compactMap { $0 as? AskArrivalCell }.forEach { AskArrival.pose($0) }
    }

    /// Brings the arriving asks on in a bloom (`AskArrival`): each card grows out of its own mark
    /// while its lines rise in, and the needs-you cue starts with the first frame. Rows the ask
    /// pushed aside glide from where they stood, and a reader at the end of the conversation is
    /// carried down to the card on the card's own spring, so the page makes room in the same
    /// breath the card arrives in.
    func dropInAsks(_ ids: [String], following: Bool) {
        let pose = askPose
        askPose = nil
        let follows =
            following && canvasPromptIDs.isEmpty && !userScrolledUp && !isFingerDown
        guard !UIAccessibility.isReduceMotionEnabled else {
            if follows { scrollToBottom(animated: false) }
            DispatchQueue.main.async { [weak self] in self?.feelAskLanding() }
            return
        }
        collectionView.layoutIfNeeded()
        pose?.rows.forEach(AskArrival.release)
        if follows, askFloorOffset() > collectionView.contentOffset.y + 0.5 {
            AskFollow.carry(collectionView) { [weak self] in self?.askFloorOffset() }
        }
        let posed = pose?.cards ?? []
        for card in arrivingCells(ids).compactMap({ $0 as? AskArrivalCell })
        where !posed.contains(where: { $0 === card }) {
            AskArrival.play(card)
        }
        posed.forEach { AskArrival.play($0, lift: pose?.lift ?? 0) }
        feelAskLanding()
    }

    private func arrivingCells(_ ids: [String]) -> [UICollectionViewCell] {
        let snapshot = dataSource.snapshot()
        return ids.compactMap { id in
            guard let index = snapshot.indexOfItem(id) else { return nil }
            return collectionView.cellForItem(at: IndexPath(item: index, section: 0))
        }
    }

    /// Where the transcript rests with its last row on the floor above the box.
    func askFloorOffset() -> CGFloat {
        let insets = collectionView.adjustedContentInset
        let floor = collectionView.contentSize.height + insets.bottom - collectionView.bounds.height
        return max(-insets.top, floor)
    }

    private func feelAskLanding() {
        askDropPlanned = false
        let feedback = askLandingFeedback
        askLandingFeedback = []
        feedback.forEach { $0() }
    }
}

/// A bloom posed in the frame the list took its cards and waiting for the list to finish: the
/// cards at their start, the rows the pass moved put back where they stood, and how far the
/// cards' place moved with them.
struct AskPose {
    let lift: CGFloat
    let rows: [UICollectionViewCell]
    let cards: [AskArrivalCell]
}

/// The page carried down to an arriving card on the card's own spring, one frame at a time.
/// Animating the offset in a single change lays the list out at its end at once, and every row
/// that only stands between here and there is dropped before the page has passed it; moved a frame
/// at a time, the list lays out each frame it shows. A finger on the page takes it back at once.
@MainActor
final class AskFollow: NSObject {
    private static weak var current: AskFollow?
    private weak var list: UIScrollView?
    private let floor: () -> CGFloat?
    private let start: CGFloat
    private var began: CFTimeInterval?
    private var link: CADisplayLink?

    private init(list: UIScrollView, floor: @escaping () -> CGFloat?) {
        self.list = list
        self.floor = floor
        start = list.contentOffset.y
    }

    static func carry(_ list: UIScrollView, to floor: @escaping () -> CGFloat?) {
        current?.stop()
        let follow = AskFollow(list: list, floor: floor)
        let link = CADisplayLink(target: follow, selector: #selector(step))
        link.preferredFrameRateRange = MidgarFrameRate.motion.range()
        link.add(to: .main, forMode: .common)
        follow.link = link
        current = follow
    }

    /// A critically damped spring with the bloom's response, read at the time the frame will be
    /// shown, so the page and the card it carries arrive together.
    @objc private func step(_ link: CADisplayLink) {
        guard let list, !list.isTracking, !list.isDecelerating, let end = floor() else {
            stop()
            return
        }
        let began = self.began ?? link.timestamp
        self.began = began
        let omega = 2 * Double.pi / AskCurtain.Bloom.response
        let time = max(0, link.targetTimestamp - began)
        let rest = (1 + omega * time) * exp(-omega * time)
        guard rest > 0.002 else {
            list.contentOffset.y = end
            stop()
            return
        }
        list.contentOffset.y = end + (start - end) * CGFloat(rest)
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }
}
