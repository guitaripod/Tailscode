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

    /// The same list for a chat, which has the party at its head.
    private func chatOrder(effort: String? = nil, onPick: @escaping (ModelPick) -> Void = { _ in }) -> ModelPickerOrder {
        var order = order(["opus", "sonnet"])
        order.party = PartyAim(model: nil, effort: effort, agentOptions: [], isBusy: false)
        order.onSelect = onPick
        return order
    }

    @Test func thePartyLeadsAChatsListAndNoOther() {
        #expect(standing(for: chatOrder()).partyLane.isHidden == false)
        #expect(standing(for: order(["opus"])).partyLane.isHidden)
    }

    @Test func anotherPartyTellsTheListAgain() {
        let picker = standing(for: chatOrder())
        var busy = chatOrder()
        #expect(!picker.saysAnotherParty(than: busy))
        busy.party?.isBusy = true
        #expect(picker.saysAnotherParty(than: busy))
        #expect(picker.settle(on: busy, ask: busy.ask()) == "another party")
        #expect(!picker.saysAnotherParty(than: busy))
    }

    /// A navigation controller laid out in a window for the first time takes the keyboard, and a list
    /// is made ready while its screen may be being written on.
    @Test func aListMadeReadyLeavesTheKeyboardWithTheWriter() throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let screen = UIViewController()
        window.rootViewController = screen
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let field = UITextField(frame: CGRect(x: 0, y: 100, width: 200, height: 40))
        screen.view.addSubview(field)
        #expect(field.becomeFirstResponder())
        let list = ModelPickerViewController.dressed(standing(for: order(["opus"])), over: screen)
        let wings = PickerWings()
        wings.stand(list, over: screen, size: window.bounds.size)
        #expect(PickerWings.hold(list))
        #expect(field.isFirstResponder)
        withExtendedLifetime(wings) {}
    }

    @Test func aSlotIsFilledFromTheListAndTheListIsTheChatsAgain() {
        let saved = UserDefaults.standard.string(forKey: "tailscode.modelParty")
        defer {
            if let saved {
                UserDefaults.standard.set(saved, forKey: "tailscode.modelParty")
            } else {
                UserDefaults.standard.removeObject(forKey: "tailscode.modelParty")
            }
        }
        UserDefaults.standard.removeObject(forKey: "tailscode.modelParty")
        let picker = standing(for: chatOrder { _ in Issue.record("a slot is not the chat") })
        #expect(picker.keyCommands?.contains { $0.input == "1" } == true)
        picker.partyFill(slot: 2)
        #expect(picker.context == .party)
        #expect(picker.partyLane.mode == .filling(2))
        #expect(picker.keyCommands?.contains { $0.input == "1" } == false)
        #expect(picker.keyCommands?.contains { $0.input == UIKeyCommand.inputEscape } == true)
        picker.commit(
            ModelPick(
                profileID: "p", selection: ModelSelection(providerID: "anthropic", modelID: "opus"),
                isElsewhere: false, serverName: "arch", modelName: "opus"))
        #expect(ModelParty.slot(2)?.preset.selection.modelID == "opus")
        #expect(ModelParty.slot(2)?.home == "p")
        #expect(picker.context == .chat)
        #expect(picker.partyLane.mode == .standing)
    }
}
