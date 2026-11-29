import CodingAgentKit
import Testing
import UIKit

@testable import Tailscode

/// A prompt bubble hugs its words and grows with them: whatever cell it is drawn in, whatever row
/// that cell held before and whatever air sits above it, the bubble is as wide as its words need
/// up to its cap and tall enough for every line, and the row is tall enough for the bubble.
@MainActor
struct PromptBubbleFitTests {
    private static let long =
        "why are you using simulator to record? can you not use real hardware for that? the video must come from the phone itself, recorded on its own screen, and then framed"
    private static let short = "resume"
    private static let line = "so these will now apply on next app update?"
    private static let medium = "gimme a video of those on the iphone, framed"

    /// A transcript of prompts in the chat's own list layout, each with the air the chat gave it.
    @MainActor
    private final class Transcript: NSObject, UICollectionViewDataSource {
        var rows: [(text: String, gap: CGFloat)] = []
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 2400))
        let list: UICollectionView

        override init() {
            var config = UICollectionLayoutListConfiguration.themed(.plain)
            config.showsSeparators = false
            list = UICollectionView(
                frame: window.bounds, collectionViewLayout: TranscriptLayout(config: config))
            super.init()
            list.selfSizingInvalidation = .enabled
            list.register(TextBubbleCell.self, forCellWithReuseIdentifier: TextBubbleCell.reuseID)
            list.dataSource = self
            window.addSubview(list)
            window.isHidden = false
        }

        func show(_ rows: [(text: String, gap: CGFloat)]) {
            self.rows = rows
            list.reloadData()
            list.layoutIfNeeded()
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            rows.count
        }

        func collectionView(
            _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
        ) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: TextBubbleCell.reuseID, for: indexPath) as! TextBubbleCell
            cell.configure(text: rows[indexPath.item].text, role: .user, reasoning: false)
            cell.gapAbove = rows[indexPath.item].gap
            return cell
        }
    }

    private func expectEveryRowFits(_ transcript: Transcript, pass: Int) {
        let width = transcript.list.bounds.width
        for (item, row) in transcript.rows.enumerated() {
            guard
                let cell = transcript.list.cellForItem(at: IndexPath(item: item, section: 0))
                    as? TextBubbleCell
            else {
                Issue.record("pass \(pass) row \(item) has no cell")
                continue
            }
            let label = "pass \(pass) row \(item) gap \(row.gap) \(row.text.prefix(16))"
            let words = cell.textView
            let needed = words.sizeThatFits(
                CGSize(width: words.bounds.width, height: .greatestFiniteMagnitude)
            ).height
            #expect(words.bounds.height >= needed - 0.5, "\(label): words \(words.bounds.height) need \(needed)")
            #expect(
                abs(cell.bubble.frame.minY - row.gap) <= 0.5,
                "\(label): bubble top \(cell.bubble.frame.minY)")
            #expect(
                cell.bubble.frame.maxY <= cell.bounds.height + 0.5,
                "\(label): bubble bottom \(cell.bubble.frame.maxY) row \(cell.bounds.height)")
            let wordsBottom = words.frame.maxY
            #expect(
                wordsBottom <= cell.bubble.bounds.height + 0.5,
                "\(label): words end \(wordsBottom) below bubble \(cell.bubble.bounds.height)")
            let ink = words.attributedText.boundingRect(
                with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin], context: nil
            ).width
            let insets = cell.bubble.frame.width - words.frame.width
            let hug = min(ceil(ink) + insets, width * 0.82)
            #expect(
                cell.bubble.frame.width <= hug + 2,
                "\(label): bubble \(cell.bubble.frame.width) wider than its words \(hug)")
        }
    }

    @Test func everyPromptHugsAndHoldsItsWordsAcrossReuseAndGaps() {
        let transcript = Transcript()
        let passes: [[(text: String, gap: CGFloat)]] = [
            [(Self.long, 0), (Self.short, 18), (Self.line, 30), (Self.medium, 12)],
            [(Self.short, 0), (Self.long, 30), (Self.medium, 18), (Self.line, 0)],
            [(Self.line, 18), (Self.medium, 0), (Self.short, 30), (Self.long, 12)],
            [(Self.medium, 30), (Self.line, 12), (Self.long, 18), (Self.short, 0)],
        ]
        for (pass, rows) in passes.enumerated() {
            transcript.show(rows)
            expectEveryRowFits(transcript, pass: pass)
        }
    }
}
