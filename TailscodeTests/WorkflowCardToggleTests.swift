import CodingAgentKit
import Testing
import TailscodeCore
import UIKit

@testable import Tailscode

/// The workflow card folds from its one-line head: a press anywhere on that line opens or closes
/// it at every text size, and the toggle that answers it never takes a press meant for a row the
/// open card shows under the line.
@MainActor
struct WorkflowCardToggleTests {
    private static let run: WorkflowRun = {
        let now = Date()
        let agents = (0..<3).map {
            WorkflowAgent(
                id: "a\($0)", title: "agent \($0)", isActive: true, isCompleted: false,
                currentTool: "Bash", startedAt: now, updatedAt: now)
        }
        return WorkflowRun(id: "r", name: "review-changes", agents: agents, state: .running)
    }()

    private func laidOut(_ size: UIContentSizeCategory) -> (UIWindow, WorkflowCardCell) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 1600))
        window.traitOverrides.preferredContentSizeCategory = size
        let cell = WorkflowCardCell(frame: CGRect(x: 0, y: 0, width: 390, height: 100))
        window.addSubview(cell)
        window.isHidden = false
        cell.configure(Self.run, at: Date(), expanded: true, onToggle: {}, onAgentTap: { _ in }, onMoreAgents: {})
        let fitting = cell.contentView.systemLayoutSizeFitting(
            CGSize(width: 390, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        cell.frame.size = CGSize(width: 390, height: fitting.height)
        cell.layoutIfNeeded()
        return (window, cell)
    }

    private func buttons(in view: UIView) -> [UIButton] {
        view.subviews.flatMap { sub -> [UIButton] in
            let own = (sub as? UIButton).map { [$0] } ?? []
            return own + buttons(in: sub)
        }
    }

    private func toggle(of cell: WorkflowCardCell) -> UIButton? {
        buttons(in: cell).first { $0.accessibilityLabel == Self.run.name }
    }

    private func visible(_ view: UIView, in cell: UIView) -> Bool {
        var node: UIView? = view
        while let current = node, current !== cell {
            if current.isHidden || current.alpha < 0.01 { return false }
            node = current.superview
        }
        return view.bounds.height > 0
    }

    @Test(
        "No row of an open card loses its press to the toggle",
        arguments: [UIContentSizeCategory.extraSmall, .large, .accessibilityExtraExtraExtraLarge])
    func rowsKeepTheirPresses(size: UIContentSizeCategory) throws {
        let (window, cell) = laidOut(size)
        defer { window.isHidden = true }
        let toggle = try #require(toggle(of: cell))
        let rows = buttons(in: cell).filter { $0 !== toggle && visible($0, in: cell) }
        #expect(!rows.isEmpty)
        for row in rows {
            let top = row.convert(CGPoint(x: row.bounds.midX, y: row.bounds.minY + 1), to: cell)
            let hit = cell.hitTest(top, with: nil)
            #expect(hit?.isDescendant(of: row) == true, "\(size.rawValue): \(row) lost its top edge to \(String(describing: hit))")
        }
    }

    @Test("A closed card makes no row of its agents, and opening it makes them all")
    func closedMakesNoBody() {
        let cell = WorkflowCardCell(frame: CGRect(x: 0, y: 0, width: 390, height: 100))
        let rows = { self.buttons(in: cell).filter { $0.accessibilityLabel?.hasPrefix("agent ") == true }.count }
        cell.configure(Self.run, at: Date(), expanded: false, onToggle: {}, onAgentTap: { _ in }, onMoreAgents: {})
        #expect(rows() == 0)
        cell.configure(Self.run, at: Date(), expanded: true, onToggle: {}, onAgentTap: { _ in }, onMoreAgents: {})
        #expect(rows() == Self.run.agents.count)
    }

    @Test(
        "The whole head line folds the card",
        arguments: [UIContentSizeCategory.extraSmall, .large, .accessibilityExtraExtraExtraLarge])
    func theHeadLineToggles(size: UIContentSizeCategory) throws {
        let (window, cell) = laidOut(size)
        defer { window.isHidden = true }
        let toggle = try #require(toggle(of: cell))
        let title = try #require(
            cell.contentView.allLabels.first { $0.text == Self.run.name })
        let bottom = title.convert(CGPoint(x: title.bounds.midX, y: title.bounds.maxY - 1), to: cell)
        let hit = cell.hitTest(bottom, with: nil)
        #expect(hit?.isDescendant(of: toggle) == true, "\(size.rawValue): the title's foot hit \(String(describing: hit))")
        #expect(toggle.bounds.height >= 44 && !toggle.hasAmbiguousLayout)
    }
}

extension UIView {
    fileprivate var allLabels: [UILabel] {
        subviews.flatMap { sub -> [UILabel] in ((sub as? UILabel).map { [$0] } ?? []) + sub.allLabels }
    }
}
