import TailscodeCore
import UIKit

/// The parts of a chat's screen that are the same for every chat, made ahead of the press that
/// needs them.
///
/// A composer is a text view, a glass bar and a microphone; with the bar's model and the chips of
/// the facts row it is most of what making a chat's screen costs on an older phone, and that cost
/// sat between the press on a row and the first frame of the push. So one set is kept made while
/// nobody is waiting on it, a part to a turn of the run loop so that making it never holds a frame.
/// A part handed out has never been in a window, shown a word or had a target, so it is exactly a
/// new one, and it takes the colours and type of the window it joins the way any view does. A
/// press that finds no spare makes the part on the spot, as before.
@MainActor
enum ChatSpares {
    private static var composer: ComposerView?
    private static var modelBar: ModelBarView?
    private static var palette: SlashCommandPalette?
    private static var banner: BannerView?
    private static var placeholder: WorkingPlaceholderView?
    private static var chips: [ChatChrome.Kind: [ChatChip]] = [:]
    private static var facePanel: FacePanelView?
    private static var preparing = false

    /// How many chips of each kind one chat's facts row holds.
    private static let chipsPerChat: [(kind: ChatChrome.Kind, count: Int)] = [
        (.live, 3), (.fact, 6), (.control, 1),
    ]

    static func takeComposer() -> ComposerView {
        defer { composer = nil }
        return composer ?? ComposerView()
    }

    static func takeModelBar() -> ModelBarView {
        defer { modelBar = nil }
        return modelBar ?? ModelBarView()
    }

    static func takePalette() -> SlashCommandPalette {
        defer { palette = nil }
        return palette ?? SlashCommandPalette()
    }

    static func takeBanner() -> BannerView {
        defer { banner = nil }
        return banner ?? BannerView()
    }

    static func takePlaceholder() -> WorkingPlaceholderView {
        defer { placeholder = nil }
        return placeholder ?? WorkingPlaceholderView()
    }

    /// The panel the face opens, one for every chat and never handed over: the chat in front has it stand ready in its
    /// window. One that is open in another window stays there, and `face` gets one that goes when it is closed.
    static func facePanel(for face: HeaderFaceButton) -> FacePanelView {
        if let facePanel, facePanel.isAway || facePanel.superview == nil || facePanel.hangs(from: face) { return facePanel }
        let panel = FacePanelView()
        if facePanel == nil { facePanel = panel }
        return panel
    }

    /// Whether the panel is made and nobody has it open.
    static var isFacePanelIdle: Bool { facePanel.map { $0.isAway || $0.superview == nil } ?? false }

    /// Makes the panel where there is none, and says whether it did.
    static func makeFacePanel() -> Bool {
        guard facePanel == nil else { return false }
        facePanel = FacePanelView()
        return true
    }

    /// The turn as the panel of `face` says it, open or standing ready.
    static func shownPulse(on face: HeaderFaceButton) -> TurnPulse? {
        let panel = face.panel ?? facePanel
        return panel.flatMap { $0.hangs(from: face) ? $0.pulse : nil }
    }

    static func keeps(_ panel: FacePanelView) -> Bool { panel === facePanel }

    /// The chat `face` is in has gone from the front: its panel sinks back if it was open, and hangs in no window after.
    static func releaseFacePanel(of face: HeaderFaceButton) {
        face.panel?.leaveForGood()
        if let facePanel, facePanel.hangs(from: face), facePanel.superview != nil { facePanel.leaveForGood() }
    }

    static func takeChip(_ kind: ChatChrome.Kind) -> ChatChip {
        chips[kind]?.popLast() ?? ChatChip(kind: kind)
    }

    /// Makes whatever is missing a moment from now, once the screen that asked has settled, and
    /// only while the app is in front: nothing is built for a press that cannot come.
    static func prepare() {
        _ = watch
        guard !preparing else { return }
        preparing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(900)) {
            RunLoopTurn.whenStill { makeNext() }
        }
    }

    /// A part is made at the type size in force, and held for nobody under memory pressure: a
    /// change of size or a warning drops the set, and the next screen to settle makes another.
    private static let watch: Void = {
        for name in [
            UIContentSizeCategory.didChangeNotification,
            UIApplication.didReceiveMemoryWarningNotification,
        ] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { drop() }
            }
        }
    }()

    private static func drop() {
        composer = nil
        modelBar = nil
        palette = nil
        banner = nil
        placeholder = nil
        if let facePanel, facePanel.isAway { facePanel.takeDown() }
        facePanel = nil
        chips = [:]
    }

    private static func makeNext() {
        guard UIApplication.shared.applicationState == .active, makeOnePart() else {
            preparing = false
            return
        }
        RunLoopTurn.whenStill { makeNext() }
    }

    /// Makes the first part found missing and says whether there was one.
    private static func makeOnePart() -> Bool {
        if composer == nil {
            composer = ComposerView()
        } else if modelBar == nil {
            modelBar = ModelBarView()
        } else if palette == nil {
            palette = SlashCommandPalette()
        } else if banner == nil {
            banner = BannerView()
        } else if placeholder == nil {
            placeholder = WorkingPlaceholderView()
        } else if facePanel == nil {
            facePanel = FacePanelView()
        } else if let short = chipsPerChat.first(where: { (chips[$0.kind]?.count ?? 0) < $0.count }) {
            chips[short.kind, default: []].append(ChatChip(kind: short.kind))
        } else {
            return false
        }
        return true
    }
}
