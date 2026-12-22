import UIKit

/// Where the Colosseum opens from: any screen, over whatever is on top of its window, out of the
/// button that was pressed, and closed again by the same road.
@MainActor
enum AgentsPresenter {
    /// Its mark wherever a button opens it.
    static let symbol = "building.columns"
    /// Posted with the window scene it covers as the object and `covered` in the user info, as it
    /// sets out and as it starts to leave.
    static let boardCoverDidChange = Notification.Name("tailscode.agents.boardCover")

    /// - Parameter source: the button or the row that was pressed, which the globe grows out of.
    @discardableResult
    static func present(
        from presenter: UIViewController, out source: (any UIPopoverPresentationControllerSourceItem)? = nil
    ) -> ColosseumViewController? {
        let chain = presented(from: presenter)
        if let standing = shown(in: chain) {
            standing.comeBack()
            return standing
        }
        return present(over: chain.last, door: ColosseumDoor(source, in: presenter.view.window))
    }

    /// Opens it for a finger that draws it out of the screen's edge.
    static func draw(from presenter: UIViewController, edge: CGRect) -> ColosseumViewController? {
        let chain = presented(from: presenter)
        return shown(in: chain) == nil ? present(over: chain.last, door: ColosseumDoor(edge: edge)) : nil
    }

    static func toggle(from presenter: UIViewController) {
        guard let standing = shown(in: presented(from: presenter)), !standing.passage.isLeaving else {
            present(from: presenter)
            return
        }
        standing.leave()
    }

    private static func present(over top: UIViewController?, door: ColosseumDoor) -> ColosseumViewController? {
        guard let top, !top.isBeingDismissed else { return nil }
        let colosseum = ColosseumViewController(door: door)
        Theme.Haptics.tap()
        top.view.endEditing(true)
        top.present(colosseum, animated: false)
        return colosseum
    }

    private static func shown(in chain: [UIViewController]) -> ColosseumViewController? {
        chain.lazy.compactMap { $0 as? ColosseumViewController }.first
    }

    private static func presented(from presenter: UIViewController) -> [UIViewController] {
        var chain = [presenter.view.window?.rootViewController ?? presenter]
        while let next = chain.last?.presentedViewController { chain.append(next) }
        return chain
    }
}
