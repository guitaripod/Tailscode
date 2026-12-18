import Testing
import UIKit

@testable import Tailscode
import TailscodeCore

/// The card a reply's closing questions raise stays compact: three questions with their answers fit
/// in a third of a phone's height, every answer is a pill inside the card, and none wraps past it.
@MainActor
struct CleanAskingCardTests {
    private static let reply = """
        Built the plan.

        Free cap of 12 keeps, or 8?
        If Premium lapses, do kept pictures stay open forever, or lock past 12?
        Start phase 1 now, or after the 7.0 iPhone review clears?
        """

    @MainActor
    private final class Transcript: NSObject, UICollectionViewDataSource {
        let asking: CleanAsking
        let window: UIWindow
        let list: UICollectionView

        init(width: CGFloat, asking: CleanAsking) {
            self.asking = asking
            window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 900))
            var config = UICollectionLayoutListConfiguration.themed(.plain)
            config.showsSeparators = false
            list = UICollectionView(frame: window.bounds, collectionViewLayout: TranscriptLayout(config: config))
            super.init()
            list.selfSizingInvalidation = .enabled
            list.register(CleanAskingCell.self, forCellWithReuseIdentifier: CleanAskingCell.reuseID)
            list.dataSource = self
            window.addSubview(list)
            window.isHidden = false
            list.reloadData()
            list.layoutIfNeeded()
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 1 }

        func collectionView(
            _ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath
        ) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: CleanAskingCell.reuseID, for: indexPath) as! CleanAskingCell
            cell.configure(asking, onPick: { _, _ in }, onSend: {}, onYourCall: {})
            return cell
        }

        var cell: CleanAskingCell? { list.cellForItem(at: IndexPath(item: 0, section: 0)) as? CleanAskingCell }
    }

    private static func buttons(in view: UIView) -> [UIButton] {
        view.subviews.flatMap { sub -> [UIButton] in
            if let button = sub as? UIButton { return [button] }
            return buttons(in: sub)
        }
    }

    /// Writes the card to `CLEAN_CARD_SHOTS` (passed as `TEST_RUNNER_CLEAN_CARD_SHOTS`) for a look.
    private static func shoot(_ transcript: Transcript, width: CGFloat) {
        guard let folder = ProcessInfo.processInfo.environment["CLEAN_CARD_SHOTS"], let cell = transcript.cell else { return }
        transcript.window.overrideUserInterfaceStyle = .dark
        transcript.list.backgroundColor = Theme.Color.background
        transcript.list.layoutIfNeeded()
        let size = CGSize(width: width, height: cell.frame.maxY + 16)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            transcript.window.layer.render(in: context.cgContext)
        }
        try? image.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("clean-card-\(Int(width)).png"))
    }

    @Test(arguments: [375.0, 402.0, 744.0])
    func threeQuestionsStayCompactAndInsideTheCard(width: CGFloat) {
        let decisions = CleanDecisions.read(CleanText.blocks(Self.reply)).decisions
        #expect(decisions.count == 3)
        let asking = CleanAsking(key: "clean-card-test-\(Int(width))", chat: nil, decisions: decisions, active: true)
        let transcript = Transcript(width: width, asking: asking)
        guard let cell = transcript.cell else {
            Issue.record("no cell at \(width)")
            return
        }
        cell.layoutIfNeeded()
        print("clean card height \(cell.bounds.height) at \(width)")
        #expect(cell.bounds.height <= 290, "card is \(cell.bounds.height) tall at \(width)")
        let buttons = Self.buttons(in: cell.contentView)
        #expect(buttons.count >= 5)
        for button in buttons where !button.isHidden {
            let frame = button.convert(button.bounds, to: cell.contentView)
            #expect(frame.minX >= 0 && frame.maxX <= cell.contentView.bounds.width + 0.5, "\(button.currentTitle ?? "") at \(frame)")
            #expect(frame.height <= 44, "\(button.configuration?.title ?? "") is \(frame.height) tall")
        }
        Self.shoot(transcript, width: width)
    }
}
