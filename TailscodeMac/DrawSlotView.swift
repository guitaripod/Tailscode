import AppKit
import TailscodeCore

/// A pane that paints. It is not a second image surface: it is the Studio's Image lane at pane size —
/// the same stage, the same dock and a compact shelf strip, in the same workspace the sheet uses — over
/// a studio of its own, so two panes and the sheet never share a prompt and none can stop another's
/// render. The dividers resize it, zoom hides its siblings, and the layout snapshot restores that the
/// pane was a draw slot and which machine it painted on.
///
/// Closing the pane takes nothing back: what it had asked for is already on the machine, so it is
/// finished there and lands in the Studio.
@MainActor
final class DrawSlotView: NSView {
    let studio: ImageStudio
    private let lane: ImageLane
    private let workspace = StudioWorkspaceView(scoped: true)

    /// Told to the pane whenever the slot changes what it says about itself, so the identity strip and
    /// the persisted layout follow the machine rather than lag a state behind.
    var onChange: (() -> Void)?

    /// The strip of identity the pane floats over its top edge: the workspace leaves it clear.
    private static let identityClearance: CGFloat = 40

    init(endpoint: ImageGenEndpoint?, pane: PaneID) {
        studio = ImageStudio(endpoint: endpoint, owner: ImageGenQueue.owner(of: pane))
        lane = ImageLane(studio: studio)
        super.init(frame: .zero)
        wantsLayer = true
        workspace.topPadding = Self.identityClearance
        workspace.translatesAutoresizingMaskIntoConstraints = false
        addSubview(workspace)
        NSLayoutConstraint.activate([
            workspace.leadingAnchor.constraint(equalTo: leadingAnchor),
            workspace.trailingAnchor.constraint(equalTo: trailingAnchor),
            workspace.topAnchor.constraint(equalTo: topAnchor),
            workspace.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        workspace.setLane(lane)
        workspace.onChange = { [weak self] change in
            guard change == .everything else { return }
            self?.onChange?()
        }
        lane.onAnimate = { [weak self] opening in
            StudioWindowController.shared.animate(opening, in: self?.window)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var endpoint: ImageGenEndpoint { studio.endpoint }

    /// The name what it asks for goes by on the queue.
    var owner: String { studio.owner }

    /// What the identity strip says: the words of what is on the stage, and the machine that paints.
    var title: String { "\(studio.desk.title) · \(studio.endpoint.shortName)" }

    /// One line for the headless selftest: what the stage is doing and what the shelf holds.
    var summary: String {
        let doing: String
        switch studio.desk.stage {
        case .empty: doing = "empty"
        case .showing: doing = "showing"
        case .making: doing = "painting"
        case .failed: doing = "failed"
        }
        return "draw \(doing) \(studio.endpoint.address) out=\(studio.desk.out.count) tiles=\(lane.shelf.count)"
    }

    func point(at endpoint: ImageGenEndpoint) {
        studio.point(at: endpoint)
        onChange?()
    }

    func focusPrompt() {
        lane.dock.focusWords()
    }

    func shutdown() {
        studio.release()
    }
}
