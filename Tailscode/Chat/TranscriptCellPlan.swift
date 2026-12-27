import CodingAgentKit
import TailscodeCore
import UIKit

/// Which cell one transcript row is drawn by, decided before anything is dequeued.
///
/// UIKit aborts the app when a reconfigured item dequeues a reuse identifier other than its
/// existing cell's, and it reconfigures prefetched cells off screen as well as visible ones. A row
/// whose cell changes kind therefore has to be replaced, and only a plan read before the dequeue
/// can say so.
@MainActor
enum TranscriptCellPlan {
    case queued(QueueRow, QueueDisplay)
    case queuedLevel(QueueRow, QueueLevelFace)
    case queuePaused(QueueDisplay)
    case thinking
    case liveCompaction(CompactionRow)
    case pendingPicture(PendingSend, index: Int)
    case pendingStatus(PendingSend)
    case pending(ChatRow)
    case interrupted(InterruptedTurn)
    case master(MasterCardFace)
    case retry(TurnRetry)
    case revert(RevertBanner)
    case question(QuestionRequest)
    case permission(PermissionRequest)
    case row(ChatRow)
    case blank

    var reuseID: String {
        switch self {
        case .queued, .blank: return TextBubbleCell.reuseID
        case .queuedLevel: return QueuedLevelCell.reuseID
        case .queuePaused: return QueuePausedCell.reuseID
        case .thinking: return ThinkingCell.reuseID
        case .liveCompaction: return CompactionCell.reuseID
        case .pendingPicture: return ImageBubbleCell.reuseID
        case .pendingStatus: return PendingSendCell.reuseID
        case .pending(let row):
            if case .pasted = row.content { return PastedTextCell.reuseID }
            return TextBubbleCell.reuseID
        case .interrupted: return InterruptedTurnCell.reuseID
        case .master: return MasterDebriefCell.reuseID
        case .retry: return ProviderRetryCell.reuseID
        case .revert: return RevertBannerCell.reuseID
        case .question: return QuestionCell.reuseID
        case .permission: return PermissionCell.reuseID
        case .row(let row): return Self.reuseID(for: row)
        }
    }

    private static func reuseID(for row: ChatRow) -> String {
        switch row.content {
        case .timestamp, .text: return TextBubbleCell.reuseID
        case .code: return CodeBlockCell.reuseID
        case .table: return TableCell.reuseID
        case .tableDraft: return TableDraftCell.reuseID
        case .activity: return ActivityGroupCell.reuseID
        case .brain: return NeuralBrainCell.reuseID
        case .workflow: return WorkflowCardCell.reuseID
        case .subagent: return SubagentCardCell.reuseID
        case .subagentGroup, .workflowGroup: return SubagentGroupCell.reuseID
        case .peer: return PeerCardCell.reuseID
        case .peerGroup: return PeerGroupCell.reuseID
        case .compaction: return CompactionCell.reuseID
        case .chapterHeading: return ChapterHeadingCell.reuseID
        case .modelSeam: return ModelSeamCell.reuseID
        case .carried: return CarriedLineCell.reuseID
        case .asker: return ChatAskerCell.reuseID
        case .pasted: return PastedTextCell.reuseID
        case .taskBoard: return TaskBoardCell.reuseID
        case .designBoard: return DesignBoardCell.reuseID
        case .file(let file):
            guard ChatViewController.showsMedia(file, of: row.role) else { return TextBubbleCell.reuseID }
            return ChatViewController.namedMediaReuseID(file) ?? TextBubbleCell.reuseID
        case .image: return ImageBubbleCell.reuseID
        case .failed: return FailedTurnCell.reuseID
        case .answerless: return AnswerlessTurnCell.reuseID
        case .responseStats: return ResponseStatsCell.reuseID
        case .cleanBar: return CleanBarCell.reuseID
        case .cleanHolding: return CleanHoldingCell.reuseID
        case .cleanAsking: return CleanAskingCell.reuseID
        case .linkRail: return LinkRailCell.reuseID
        case .pictures: return PictureGalleryCell.reuseID
        case .videos: return VideoStripCell.reuseID
        case .pictureFeed: return PictureFeedLineCell.reuseID
        case .note: return TranscriptNoteCell.reuseID
        }
    }
}
