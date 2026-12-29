import TailscodeCore
import UIKit

/// Where the Colosseum opens from: any screen, over whatever is on top of its window, out of the
/// button that was pressed, and closed again by the same road.
@MainActor
enum AgentsPresenter {
    /// Its mark wherever a button opens it.
    static let symbol = "building.columns"

    /// The mark of one of its rooms.
    static func symbol(of room: ColosseumRoom) -> String {
        switch room {
        case .hunt: return "pawprint.fill"
        case .board: return symbol
        case .raid: return "shield.lefthalf.filled"
        }
    }

    /// Posted with the window scene it covers as the object and `covered` in the user info, as it
    /// sets out and as it starts to leave.
    static let boardCoverDidChange = Notification.Name("tailscode.agents.boardCover")

    /// The Colosseum a finger that is down on a window onto it may be about to open, and that window.
    private static var ready: (colosseum: ColosseumViewController, source: any ColosseumDoorway, dropped: Task<Void, Never>)?
    /// How long it is kept for a finger that does not lift.
    private static let keeps = Duration.seconds(1)

    /// Has the world painted behind everything for as long as a finger is down on `source`, so it moves as soon as that
    /// lifts. Nothing is to be seen of it, and it is gone again unless it is opened.
    static func prepare(from presenter: UIViewController, out source: any ColosseumDoorway & UIPopoverPresentationControllerSourceItem) {
        guard ready == nil, let window = presenter.view.window, source.glass != nil, presented(from: presenter).count == 1 else { return }
        let colosseum = ColosseumViewController(door: ColosseumDoor(source, in: window))
        colosseum.prepare(behind: window)
        ready = (colosseum, source, Task {
            try? await Task.sleep(for: keeps)
            guard !Task.isCancelled else { return }
            forget()
        })
    }

    /// The finger opens nothing after all.
    static func forget() {
        ready?.dropped.cancel()
        ready?.colosseum.discard()
        ready = nil
    }

    /// The one that was made ready for `source`; any other is let go of.
    private static func taken(for source: (any UIPopoverPresentationControllerSourceItem)?) -> ColosseumViewController? {
        guard let ready, let source, ready.source === source else {
            forget()
            return nil
        }
        ready.dropped.cancel()
        Self.ready = nil
        return ready.colosseum
    }

    /// - Parameter source: the button or the row that was pressed, which the globe grows out of.
    @discardableResult
    static func present(
        from presenter: UIViewController, out source: (any UIPopoverPresentationControllerSourceItem)? = nil
    ) -> ColosseumViewController? {
        let chain = presented(from: presenter), made = taken(for: source)
        if let standing = shown(in: chain) {
            made?.discard()
            standing.comeBack()
            return standing
        }
        return present(made ?? ColosseumViewController(door: ColosseumDoor(source, in: presenter.view.window)), over: chain.last)
    }

    /// Opens it for a finger that draws it out of the screen's edge.
    static func draw(from presenter: UIViewController, edge: CGRect) -> ColosseumViewController? {
        let chain = presented(from: presenter)
        return shown(in: chain) == nil ? present(ColosseumViewController(door: ColosseumDoor(edge: edge)), over: chain.last) : nil
    }

    static func toggle(from presenter: UIViewController) {
        guard let standing = shown(in: presented(from: presenter)), !standing.passage.isLeaving else {
            present(from: presenter)
            return
        }
        standing.leave()
    }

    private static func present(_ colosseum: ColosseumViewController, over top: UIViewController?) -> ColosseumViewController? {
        guard let top, !top.isBeingDismissed else {
            colosseum.discard()
            return nil
        }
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
