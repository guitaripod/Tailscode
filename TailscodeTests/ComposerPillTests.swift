import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The chip for model and level beside a message box, and the box it left: one line while its words
/// fit on one, a page of its own width from the second. A chip told one thing after another says
/// just what a chip told the last of them does.
@MainActor
struct ComposerPillTests {
    private static let claude = ["low", "medium", "high", "xhigh", "max", "ultracode"]

    @Test("a finger on the level's bars opens the models, as one on the model's half does")
    func theWholePillOpensTheModels() throws {
        let pill = ModelDialPill(on: .lane)
        pill.content = ModelDialPill.Content(
            modelWord: "Opus", chip: nil, effort: "high", options: Self.claude, choosesModel: true)
        pill.frame.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        #expect(pill.showsLevel)
        var opened = 0
        pill.onOpenModels = { opened += 1 }
        for x in [14, pill.bounds.maxX - 12, pill.bounds.maxX - 1] {
            let hit = try #require(pill.hitTest(CGPoint(x: x, y: pill.bounds.midY), with: nil) as? UIButton)
            hit.sendActions(for: .touchDown)
        }
        #expect(opened == 3)
        #expect(pill.content.effort == "high")
    }

    private func composer(width: CGFloat = 402) -> ComposerView {
        let composer = ComposerView(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        composer.layoutIfNeeded()
        return composer
    }

    @Test func aBoxHoldsOneLineUntilItsWordsTakeASecond() {
        let composer = composer()
        #expect(composer.shape == .line)
        composer.setDraft("Run the tests", focus: false, cursorAtEnd: true)
        composer.layoutIfNeeded()
        #expect(composer.shape == .line)
        composer.setDraft("Run the tests, and if the reauth one still fails show me the log and the diff that broke it", focus: false, cursorAtEnd: true)
        composer.layoutIfNeeded()
        #expect(composer.shape == .page)
        composer.setDraft("", focus: false, cursorAtEnd: true)
        composer.layoutIfNeeded()
        #expect(composer.shape == .line)
    }

    @Test func wordsTakeThePaperclipsPlaceAndGiveItBack() {
        let composer = composer()
        func starts() -> CGFloat {
            composer.setNeedsLayout()
            composer.layoutIfNeeded()
            return composer.textView.frame.minX
        }
        let beside = starts()
        for _ in 0..<3 {
            composer.showsAttach = false
            #expect(starts() < beside - 20)
            composer.showsAttach = true
            #expect(starts() == beside)
        }
    }

    @Test func aPillToldOneThingAfterAnotherSaysWhatOneToldTheLastDoes() {
        let opus = ModelChip(name: "Opus", family: .opus, effort: nil), other = ModelChip(name: "GPT", family: .gpt, effort: nil)
        var contents: [ModelDialPill.Content] = []
        for (word, chip, mark) in [("Opus", opus, MarkLook(.claude)), ("GPT", other, MarkLook(.openAI, badge: .codex)), ("Opus", nil, nil)] as [(String, ModelChip?, MarkLook?)] {
            for options in [Self.claude, ["low", "high"], []] {
                for effort in [nil] + options.map(Optional.some) {
                    contents.append(
                        .init(
                            modelWord: word, chip: chip, mark: mark, effort: effort, options: options,
                            choosesModel: chip != nil))
                }
            }
        }
        let walked = ModelDialPill(on: .form)
        for step in 0..<contents.count * 2 {
            let content = contents[(step * 7 + step / contents.count) % contents.count], fresh = ModelDialPill(on: .form)
            walked.content = content
            fresh.content = content
            let differing = zip(Self.reads(walked), Self.reads(fresh)).first { $0 != $1 }
            #expect(differing == nil, "\(content)")
        }
    }

    /// All a pill shows and says, laid out as wide as it wants to be: every word and picture seen in it.
    private static func reads(_ pill: ModelDialPill) -> [String] {
        pill.bounds.size = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        pill.layoutIfNeeded()
        var said = ["\(pill.bounds.size)"]
        func walk(_ view: UIView) {
            guard !view.isHidden, view.alpha > 0 else { return said.append("no \(type(of: view))") }
            said.append("\(type(of: view)) \(view.accessibilityLabel ?? "-") \(view.accessibilityValue ?? "-")")
            if let words = (view as? UILabel)?.attributedText {
                words.enumerateAttributes(in: NSRange(location: 0, length: words.length)) { run, range, _ in
                    let ink = (run[.foregroundColor] as? UIColor)?.resolvedColor(with: view.traitCollection)
                    let font = run[.font] as? UIFont
                    said.append("\(words.attributedSubstring(from: range).string) \(ink as Any) \(font?.fontName ?? "-") \(font?.pointSize ?? 0)")
                }
            }
            if let button = view as? UIButton {
                said.append("\(button.isUserInteractionEnabled) \(button.configuration?.image?.pngData()?.hashValue ?? 0)")
            }
            view.subviews.forEach(walk)
        }
        walk(pill)
        return said
    }
}
