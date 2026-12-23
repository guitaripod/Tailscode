import CodingAgentKit
import Foundation
import TailscodeCore
import Testing
import UIKit

@testable import Tailscode

/// A model list made before the press is only right while it says what the press would have it say.
@MainActor
struct PickerReadyTests {
    private func order(_ models: [String]) -> ModelPickerOrder {
        ModelPickerOrder(
            sources: [
                ModelSource(
                    profileID: "p", name: "arch", backend: .claudeCode,
                    models: models.map { ModelInfo(id: $0, name: $0, providerID: "anthropic") },
                    isCurrent: true, allowsServerDefault: true, acceptsAnyModelID: false)
            ], selected: nil, recents: []
        ) { _ in }
    }

    private func standing(for order: ModelPickerOrder) -> ModelPickerViewController {
        let ask = order.ask()
        let picker = ModelPickerViewController(order: order, ask: ask)
        picker.settle(on: order, ask: ask)
        return picker
    }

    @Test func aListStandsForTheOrderItWasMadeFrom() {
        let order = order(["opus", "sonnet"])
        let picker = standing(for: order)
        #expect(picker.stale(for: order, ask: order.ask()) == nil)
    }

    @Test func aChangedCatalogTellsTheListAgain() {
        let picker = standing(for: order(["opus", "sonnet"]))
        let next = order(["opus", "sonnet", "haiku"])
        #expect(picker.stale(for: next, ask: next.ask()) != nil)
        picker.settle(on: next, ask: next.ask())
        #expect(picker.stale(for: next, ask: next.ask()) == nil)
        #expect(picker.collectionView.numberOfItems(inSection: 0) > 0)
    }

    /// A picker that waits inside its screen is taken out of the window and put back with it, and going back
    /// from a chat waits for that.
    @Test func aPickerWaitsOutsideTheScreensAStackMoves() {
        let home = UIViewController()
        let stack = UINavigationController(rootViewController: home)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = stack
        window.isHidden = false
        window.layoutIfNeeded()
        let picker = UIViewController()
        var wings: PickerWings? = PickerWings()
        wings?.stand(picker, over: home, size: CGSize(width: 390, height: 500))
        #expect(PickerWings.hold(picker))
        #expect(!picker.view.isDescendant(of: home.view))
        #expect(picker.traitCollection.userInterfaceLevel == .elevated)
        stack.pushViewController(UIViewController(), animated: false)
        window.layoutIfNeeded()
        #expect(home.view.window == nil)
        #expect(picker.view.window === window)
        wings = nil
        #expect(picker.view.window == nil)
        #expect(!stack.children.contains { $0 === picker.parent })
    }

    @Test func thePartysNumberKeysRestWhileTheListHasItsSheet() {
        let party = PartyViewController(
            sources: { [] },
            aim: { PartyAim(model: nil, effort: nil, agentOptions: [], isBusy: false) },
            actions: PartyViewController.Actions(
                take: { _ in }, takeModel: { _ in }, takeElsewhere: { _ in }, browseAll: {},
                fill: { _, _ in }),
            editing: false)
        party.loadViewIfNeeded()
        #expect(party.keyCommands?.contains { $0.input == "1" } == true)
        party.giveWay(to: UINavigationController(rootViewController: UIViewController()))
        #expect(party.keyCommands?.contains { $0.input == "1" } == false)
        #expect(party.keyCommands?.contains { $0.input == UIKeyCommand.inputEscape } == true)
    }
}
