import CodingAgentKit
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// The model list wears the icons chosen now: one kept from an earlier opening when it opens again, and
/// one that is open while a row's own menu changes them.
@MainActor
@Suite(.serialized)
struct ModelPickerIconTests {
    private static func order() -> ModelPickerOrder {
        let sources = ModelChooserDemo.sources(), selected = ModelChooserDemo.selected
        return ModelPickerOrder(
            sources: sources, selected: selected, recents: [],
            dial: ModelPickerViewController.Dial(
                modelName: "Opus",
                mark: MarkLook.maker(of: selected, in: sources.first(where: \.isCurrent)?.models ?? []),
                options: ["low", "medium", "high"], agentOptions: ["low", "medium", "high"],
                effort: "high", contextTokens: nil, onEffort: { _ in })
        ) { _ in }
    }

    private func restoring(_ body: () async throws -> Void) async rethrows {
        let before = MarkLooks.current
        MarkLookStore.update { $0 = .automatic }
        defer { MarkLookStore.update { $0 = before } }
        try await body()
    }

    /// The tints of the rows on screen whose model is made by the house, against the one they should wear.
    private func wears(_ mark: BrandMark, in picker: ModelPickerViewController) -> Bool {
        let list = picker.collectionView!
        list.layoutIfNeeded()
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let tints = list.visibleCells.compactMap { cell -> UIColor? in
            guard let path = list.indexPath(for: cell), let id = picker.dataSource.itemIdentifier(for: path),
                picker.row(for: id)?.mark?.mark == mark
            else { return nil }
            return (cell.contentConfiguration as? UIListContentConfiguration)?.imageProperties.tintColor
        }
        let wanted = Theme.Color.brandMark(mark).resolvedColor(with: dark)
        return !tints.isEmpty && tints.allSatisfy { $0.resolvedColor(with: dark) == wanted }
    }

    @Test func aListKeptFromBeforeOpensInTheIconChosenSince() async throws {
        try await restoring {
            let order = Self.order(), window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 1400))
            let picker = ModelPickerViewController(order: order)
            window.rootViewController = UINavigationController(rootViewController: picker)
            window.isHidden = false
            window.layoutIfNeeded()
            try #require(wears(.claude, in: picker))
            MarkLookStore.update { $0.set(MarkChoice(mark: .hermes), for: .house(.claude)) }
            let next = Self.order()
            #expect(picker.settle(on: next, ask: next.ask()) != nil)
            window.layoutIfNeeded()
            #expect(wears(.hermes, in: picker))
        }
    }

    @Test func anOpenListWearsAChoiceMadeOverIt() async throws {
        try await restoring {
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let host = UIViewController(), window = UIWindow(windowScene: scene)
            window.rootViewController = host
            window.isHidden = false
            let picker = ModelPickerViewController(order: Self.order())
            host.present(UINavigationController(rootViewController: picker), animated: false)
            picker.loadViewIfNeeded()
            window.layoutIfNeeded()
            picker.view.window?.layoutIfNeeded()
            try #require(picker.isOut && wears(.claude, in: picker))
            MarkLookStore.update { $0.set(MarkChoice(mark: .hermes), for: .house(.claude)) }
            try await Task.sleep(for: .milliseconds(300))
            #expect(wears(.hermes, in: picker))
            #expect(picker.dial?.mark?.mark == .hermes)
            host.dismiss(animated: false)
        }
    }
}
