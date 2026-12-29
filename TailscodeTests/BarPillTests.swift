import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The pills a person puts over a box stand where they were put, keep their place while the readings come and go,
/// and are never pressed in place of another.
@MainActor
struct BarPillTests {
    private func reading(_ words: String, isHidden: Bool = true) -> ChatChip {
        let chip = ChatChip(kind: .fact)
        chip.text = words
        chip.isHidden = isHidden
        return chip
    }

    private func laid(_ row: ChatFactsRow, width: CGFloat = 402) -> UIView {
        let host = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 60))
        host.isHidden = false
        row.frame = CGRect(x: 16, y: 10, width: width - 32, height: 24)
        host.addSubview(row)
        host.layoutIfNeeded()
        return host
    }

    private func order(of chips: [ChatChip], in host: UIView) -> [Int] {
        host.layoutIfNeeded()
        return chips.enumerated().filter { $0.element.superview != nil && !$0.element.isHidden }
            .map { ($0.offset, $0.element.convert($0.element.bounds, to: host).minX) }
            .sorted { $0.1 < $1.1 }.map(\.0)
    }

    @Test func aReadingComesInAtItsPlaceAndTheRowIsEmptyWithNothingButItsEditGlyph() {
        let row = ChatFactsRow(), edit = ChatChip.barEdit {}
        let first = reading("15%"), last = reading("master")
        row.arrange([first, last], tail: edit)
        row.refresh()
        #expect(!row.hasContent && row.isHidden)
        let host = laid(row)
        last.isHidden = false
        first.isHidden = false
        row.refresh()
        #expect(!row.isHidden)
        #expect(order(of: [first, last, edit], in: host) == [0, 1, 2])
    }

    @Test func aNewOrderIsStoodAtOnceAndWhatLeftIsGone() {
        let row = ChatFactsRow(), edit = ChatChip.barEdit {}
        let context = reading("15%", isHidden: false), git = reading("master", isHidden: false)
        let status = ChatChip.bar(BarItem(.status))
        row.arrange([context, git], tail: edit)
        let host = laid(row)
        row.arrange([status, git], tail: edit)
        #expect(order(of: [status, git, edit], in: host) == [0, 1, 2])
        #expect(context.superview == nil)
        context.isHidden = true
        context.isHidden = false
        #expect(context.superview == nil)
        row.arrange([git, status, context], tail: edit)
        #expect(order(of: [git, status, context, edit], in: host) == [0, 1, 2, 3], "\([git, status, context, edit].map(\.frame))")
    }

    @Test func aLongReadingKeepsItsCeilingWhenItIsTakenOffAndPutBack() {
        let row = ChatFactsRow(), edit = ChatChip.barEdit {}
        let goal = reading(String(repeating: "every test passes ", count: 20), isHidden: false)
        goal.limitText(toShareOf: row, share: 0.6)
        let host = laid(row)
        row.arrange([goal], tail: edit)
        host.layoutIfNeeded()
        let width = goal.bounds.width
        #expect(width < 300)
        row.arrange([], tail: edit)
        host.layoutIfNeeded()
        row.arrange([goal], tail: edit)
        host.layoutIfNeeded()
        #expect(goal.bounds.width == width)
    }

    @Test func aGlyphAloneIsNarrowerAndStillSaysItsName() {
        var item = BarItem(.terminal)
        let whole = ChatChip.bar(item).naturalWidth
        item.isIcon = true
        let glyph = ChatChip.bar(item)
        #expect(glyph.naturalWidth < whole - 30)
        #expect(glyph.accessibilityLabel == BarButton.terminal.title)
    }

    /// Lays the editor out with the longest names there are on a phone as narrow as they come and with letters as
    /// large as they come, for either bar, empty and full.
    @Test(arguments: [CGFloat(320), 402, 1024], [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge])
    func theEditorHoldsEveryPillInALine(width: CGFloat, size: UIContentSizeCategory) throws {
        defer { BarSurface.allCases.forEach { ComposerBarStore.reset($0) } }
        for surface in BarSurface.allCases {
            for isFull in [false, true] {
                ComposerBarStore.update(surface) { bar in
                    bar.items.forEach { bar.remove($0.id) }
                    guard isFull else { return }
                    for count in 0..<ComposerBar.limit {
                        bar.add(BarItem(words: String(repeating: "wide words ", count: count), sends: count.isMultiple(of: 2)))
                    }
                }
                let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 900))
                window.traitOverrides.preferredContentSizeCategory = size
                let editor = BarEditorViewController(surface)
                window.rootViewController = editor
                window.isHidden = false
                window.layoutIfNeeded()
                let list = try #require(editor.view.subviews.lazy.compactMap { $0 as? UICollectionView }.first)
                list.layoutIfNeeded()
                #expect(!list.visibleCells.isEmpty)
                #expect(list.visibleCells.allSatisfy { $0.frame.minX >= 15.5 && $0.frame.maxX <= width - 15.5 })
                window.isHidden = true
            }
        }
    }

    private func home(_ items: [BarItem], lane: QuickAskLane = .chat, width: CGFloat = 402) -> HomeComposerBar {
        let bar = HomeComposerBar(frame: CGRect(x: 0, y: 0, width: width, height: 120))
        bar.pills.carry(items) { _ in nil }
        bar.setLane(lane, animated: false)
        bar.setContext(icon: UIImage(systemName: "desktopcomputer"), title: "pulse-server · studio", menu: UIMenu(children: []))
        bar.frame.size = bar.systemLayoutSizeFitting(
            CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        bar.layoutIfNeeded()
        return bar
    }

    private func pill(_ id: String, in view: UIView) -> ChatChip? {
        if let chip = view as? ChatChip, chip.accessibilityIdentifier == "bar." + id { return chip }
        return view.subviews.lazy.compactMap { pill(id, in: $0) }.first
    }

    @Test func homeStandsNothingMoreUntilAPillIsPutThere() throws {
        #expect(try #require(pill("edit", in: home([]))).isHidden)
        let bar = home([BarItem(.usage), BarItem(words: "In Tailscode, ", sends: false)])
        #expect(try #require(pill("edit", in: bar)).isHidden == false)
        #expect(try #require(pill("usage", in: bar)).isHidden == false)
    }

    @Test func homesOwnPillsLeaveForAPictureAndTheActionsAreNeverThereTwice() throws {
        let items = [BarItem(.actions), BarItem(.usage)]
        for lane in QuickAskLane.order {
            let bar = home(items, lane: lane)
            #expect(try #require(pill("usage", in: bar)).isHidden == lane.needsRenderer, "\(lane)")
            #expect(try #require(pill("actions", in: bar)).isHidden == (lane != .chat), "\(lane)")
        }
    }

    @Test func aPillPressedOnHomeIsTheOneUnderTheFinger() throws {
        var pressed: [String] = []
        let bar = home([BarItem(.usage), BarItem(.studio)], width: 744)
        bar.pills.onItem = { item, _ in pressed.append(item.id) }
        for id in ["studio", "usage"] {
            let chip = try #require(pill(id, in: bar))
            let hit = bar.hitTest(chip.convert(CGPoint(x: chip.bounds.midX, y: -8), to: bar), with: nil)
            #expect(hit === chip)
            (hit as? UIControl)?.sendActions(for: .touchUpInside)
        }
        #expect(pressed == ["studio", "usage"])
    }
}
