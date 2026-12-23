import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The message box's pill for model and level: it stands in its own place whatever came and went
/// beside it, and told one thing after another it says just what a pill told the last of them does.
@MainActor
struct ComposerPillTests {
    private static let claude = ["low", "medium", "high", "xhigh", "max", "ultracode"]

    @Test func thePillTakesThePaperclipsPlaceAndGivesItBack() {
        let composer = ComposerView(frame: CGRect(x: 0, y: 0, width: 402, height: 130))
        let pill = ModelDialPill()
        pill.content = .init(modelWord: "Opus", chip: nil, effort: "high", options: Self.claude, choosesModel: true)
        composer.accessory = pill
        func stands() -> CGFloat {
            composer.setNeedsLayout()
            composer.layoutIfNeeded()
            return pill.frame.minX
        }
        let beside = stands()
        for _ in 0..<3 {
            composer.showsAttach = false
            #expect(stands() < beside - 20)
            composer.showsAttach = true
            #expect(stands() == beside)
        }
    }

    @Test func aPillToldOneThingAfterAnotherSaysWhatOneToldTheLastDoes() {
        let opus = ModelChip(name: "Opus", family: .opus, effort: nil), other = ModelChip(name: "GPT", family: .gpt, effort: nil)
        var contents: [ModelDialPill.Content] = []
        for (word, chip) in [("Opus", opus), ("GPT", other), ("Opus", nil)] as [(String, ModelChip?)] {
            for options in [Self.claude, ["low", "high"], []] {
                for effort in [nil] + options.map(Optional.some) {
                    contents.append(.init(modelWord: word, chip: chip, effort: effort, options: options, choosesModel: chip != nil))
                }
            }
        }
        let walked = ModelDialPill()
        for step in 0..<contents.count * 2 {
            let content = contents[(step * 7 + step / contents.count) % contents.count], fresh = ModelDialPill()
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
            guard !view.isHidden else { return said.append("no \(type(of: view))") }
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
