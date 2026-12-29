import CodingAgentKit
import TailscodeCore
import UIKit

@MainActor
protocol TextBubbleCellDelegate: AnyObject {
    func textBubbleCell(_ cell: TextBubbleCell, didTapLink url: URL)
    /// A Clean mark was pressed: `steps` 0 opens or tidies the reply, otherwise the chat moves that
    /// many stops shorter (positive) or fuller.
    func textBubbleCell(_ cell: TextBubbleCell, took act: CleanMark.Choice.Act, onCleanMark address: URL)
}

struct ChatRow: Hashable {
    let id: String
    let messageID: String
    let role: MessageRole
    let content: Content
    /// The Clean mark a reply's last words end on: a glyph after the final word that opens the
    /// reply whole, in place of a line of its own under it.
    var clean: CleanBar? = nil
    /// Words held until they were tidied. The cascade writes them; they are not pasted.
    var writesCleaned = false
    /// The first message of a peer's chat, or a question from another of the person's: words a model
    /// wrote, never the person's own.
    var fromLead = false
    /// Where a chat's chip stood in the person's words, each the way to that chat.
    var chats: [PeerSpan] = []

    enum Content: Hashable {
        case text(String)
        case code(CodeBlock)
        case table(MarkdownTable)
        /// A table still being written: its card, its count, and none of its rows measured.
        case tableDraft(TableDraft)
        case activity([ActivityStep])
        /// Everything one turn did before its answer, drawn as one head.
        case brain(BrainRow)
        case subagent(SubagentCard)
        case workflow(WorkflowRun)
        /// A turn's finished runs as one line, their cards under it while it is open.
        case workflowGroup(WorkflowGroupRow)
        case subagentGroup(SubagentGroup)
        case peer(PeerCardRow)
        case peerGroup(PeerGroupRow)
        case compaction(CompactionRow)
        /// Where the answering model changed, as one flat line before the answer it changed on.
        case modelSeam(ModelSwitch)
        /// Whose words follow, in a conversation more than one model speaks in.
        case voice(ChatVoice)
        /// Where a chapter of the conversation began, above the message that opened it.
        case chapterHeading(ChapterHeading)
        /// Who asks, over a question from another of the person's chats, and the way there.
        case asker(PeerTaskHeader)
        /// The first row of a chat that was carried from another: where it came from.
        case carried(CarryReading)
        /// A long paste in a message the person sent, folded to one card that opens it.
        case pasted(FoldedPaste)
        case taskBoard(TaskBoard)
        /// A board of design alternatives the agent wrote, standing where the manifest that made
        /// it was written rather than as a line about a file.
        case designBoard(DesignSighting)
        case file(FileReference)
        case image(FileReference)
        case timestamp(String)
        case failed(FailedTurn)
        case answerless(AnswerlessTurn)
        /// What the server wrote for the reader rather than the model: a quiet line, never a
        /// message, standing between the turns it separates.
        case note(TranscriptNoteLine)
        /// What the answer above it took, drawn only where the reader asked for it.
        case responseStats(ResponseStats)
        /// The addresses a run of prose mentioned, as one line docked where the run closes.
        case linkRail(LinkRailRun)
        /// Consecutive pictures the agent made, sharing one wrapping row.
        case pictures([FileReference])
        /// Consecutive videos the agent named, sharing one strip of small tiles.
        case videos([FileReference])
        /// The line under a turn's pictures that opens everything the agent worked through.
        case pictureFeed(PictureFeedLine)
        /// A reply held until it is tidied, drawn in its place as what is on its way.
        case cleanHolding(CleanHolding)
        /// The questions a tidied reply asks, as buttons.
        case cleanAsking(CleanAsking)
    }
}

/// What a link rail is made of: the addresses of one settled prose run, in the order written. The
/// rail's open state and what the network has said about each page are the cell's and the store's,
/// so a fetch landing or a tap never makes the row a different value.
struct LinkRailRun: Hashable {
    let addresses: [String]
}

enum ActivityStep: Hashable {
    case reasoning(String)
    case tool(ToolCall)

    /// About how many lines the step takes when it is drawn, which is what `StepWindow` counts.
    var drawnLines: Int {
        switch self {
        case .reasoning(let text): return StepWindow.lines(of: text, limit: StepWindow.diffLines)
        case .tool(let call): return StepWindow.lines(of: call)
        }
    }
}

struct CodeBlock: Hashable {
    let language: String?
    let source: String
}

extension MessageSegment {
    /// The shared splitter's rows in this client's grammar, so every consumer maps a segment the
    /// same way.
    var chatContent: ChatRow.Content {
        switch self {
        case .prose(let text):
            return .text(text)
        case .code(let language, let body):
            return .code(CodeBlock(language: language, source: body))
        case .table(let table):
            return .table(table)
        case .picture(let file):
            return .image(file)
        }
    }
}

/// A rule drawn as the width of whatever line holds it. It asks the layout for the line's width
/// each time the line is laid out, so a window that changes width or a type size that changes the
/// line height never leaves it short or wrapped.
final class HairlineAttachment: NSTextAttachment {
    private let height: CGFloat = 1
    private let lift: CGFloat

    init(font: UIFont) {
        lift = (font.capHeight - height) / 2
        super.init(data: nil, ofType: nil)
        image = Self.solid
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static let solid: UIImage = {
        let size = CGSize(width: 2, height: 2)
        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }.withRenderingMode(.alwaysTemplate)
    }()

    override func attachmentBounds(
        for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect,
        glyphPosition position: CGPoint, characterIndex charIndex: Int
    ) -> CGRect {
        let padding = (textContainer?.lineFragmentPadding ?? 0) * 2
        return CGRect(x: 0, y: lift, width: max(0, lineFrag.width - padding), height: height)
    }
}

/// A bubble that places its words by frame when asked to, so a row that measures itself is not also
/// solved for by the constraint engine.
final class BubbleView: UIView {
    var placedContent: UIView?
    var contentInsets: UIEdgeInsets = .zero
    /// The corner the plate asks for, shaped to its height on every layout (`shapePlate`).
    var plateRadius: CGFloat? {
        didSet { setNeedsLayout() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let plateRadius { shapePlate(radius: plateRadius) }
        guard let placedContent else { return }
        let target = bounds.inset(by: contentInsets)
        if placedContent.frame != target { placedContent.frame = target }
    }
}

extension UIFont {
    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        guard let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.union(traits))
        else { return self }
        return UIFont(descriptor: descriptor, size: 0)
    }

    /// Digits of one width, for anything that changes while a person is looking at it.
    func monospacedDigits() -> UIFont {
        let settings: [UIFontDescriptor.FeatureKey: Int] = [
            .type: kNumberSpacingType, .selector: kMonospacedNumbersSelector,
        ]
        return UIFont(
            descriptor: fontDescriptor.addingAttributes([.featureSettings: [settings]]), size: 0)
    }
}

extension UIView {
    /// Shapes a plate's corners for the height it has. A continuous corner blends into its edge
    /// over about one and a half times its radius, and a plate shorter than that — a prompt of one
    /// line — has no edge to blend into: the curve was squeezed into a lemon, flat across the top
    /// and bulging at the ends. Such a plate is a true capsule instead, its ends half circles; a
    /// plate tall enough for the continuous corner keeps it.
    func shapePlate(radius: CGFloat) {
        let half = bounds.height / 2
        guard half > 0 else { return }
        if half < radius * Self.continuousReach {
            let corner = min(radius, half)
            if layer.cornerRadius != corner { layer.cornerRadius = corner }
            if layer.cornerCurve != .circular { layer.cornerCurve = .circular }
        } else {
            if layer.cornerRadius != radius { layer.cornerRadius = radius }
            if layer.cornerCurve != .continuous { layer.cornerCurve = .continuous }
        }
    }

    /// How far past its radius a continuous corner reaches into the edge it meets.
    static let continuousReach: CGFloat = 1.528
}

