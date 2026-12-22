import MidgarCore
import TailscodeCore
import UIKit

extension ChatViewController {
    /// The views that leave together when the box steps aside: the box, the chips over it and the
    /// fade the chips stand on.
    private var boxParts: [UIView] { [composer, composerAccessories, factsScrim] }

    func watchReadingRoom() {
        placeStatusShade()
        NotificationCenter.default.addObserver(
            self, selector: #selector(readingRoomSettingChanged),
            name: ReadingRoomSetting.didChange, object: nil)
        for name in [
            UIAccessibility.voiceOverStatusDidChangeNotification,
            UIAccessibility.switchControlStatusDidChangeNotification,
        ] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(readingRoomSettingChanged), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(readingTypingBegan),
            name: UITextView.textDidBeginEditingNotification, object: nil)
        if #available(iOS 27.0, *) {
            #if canImport(UIKit, _version: 9127.0.85)
                navigationItem.navigationBarMinimization.minimizationBehavior = .never
            #endif
        }
    }

    /// Reads again what this window lets step aside, on every layout pass: a turn, a fold, a
    /// window dragged taller, the bar moving to a side. Whatever may no longer stay aside comes
    /// home, and a box that is aside is drawn for the depth the new layout gives it.
    func refreshReadingRoom(fold: FoldReading?) {
        let screenReader = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        placeTitle(spoken: screenReader)
        let parts = ReadingRoom.parts(
            windowHeight: Double(view.bounds.height), barOnSide: sideBar.isVertical,
            headerFloats: headerFloats, laptopPose: fold?.isLaptop == true,
            enabled: ReadingRoomSetting.isEnabled, screenReader: screenReader)
        if parts != readingParts {
            let lost = (readingParts.header && !parts.header) || (readingParts.box && !parts.box)
            if lost, readingRoom.stance != .docked {
                bringReadingHome(felt: false)
                readingParts = parts
                return
            }
            readingParts = parts
        }
        if keepsTopThroughDock, readingRoom.stance != .aside { keepTopUnderBar() }
        guard readingRoom.stance != .docked else { return }
        if readingHeld {
            bringReadingHome(felt: false)
            return
        }
        drawBox(at: readingPage(), animated: false)
    }

    /// The phone's header is Home's: floating buttons over the page with no title between them, so
    /// it covers nothing worth reading and never has to leave. The title and the status line under
    /// it stay drawn for a screen reader, which reads the header to know where it is.
    private var headerFloats: Bool { traitCollection.userInterfaceIdiom == .phone }

    func placeTitle(spoken: Bool) {
        let floating = headerFloats && !spoken
        seatHeaderFace(floating: floating)
        let wanted: UIView = floating ? floatingTitle : navTitleRow
        if navigationItem.titleView !== wanted { navigationItem.titleView = wanted }
        if #available(iOS 26.0, *) {
            let edge: UIScrollEdgeEffect.Style = floating ? .soft : .hard
            if collectionView.topEdgeEffect.style != edge { collectionView.topEdgeEffect.style = edge }
        }
    }

    /// The face stands alone in the floating bar's empty middle, which it sizes, and leads the
    /// title wherever the bar shows one.
    private func seatHeaderFace(floating: Bool) {
        headerFace.stand(at: floating ? .bar(floatingFaceSide) : .header)
        let home: UIView = floating ? floatingTitle : navTitleRow
        guard headerFaceButton.superview !== home else { return }
        headerFaceButton.removeFromSuperview()
        if floating {
            floatingTitle.addSubview(headerFaceButton)
            NSLayoutConstraint.activate([
                headerFaceButton.topAnchor.constraint(equalTo: floatingTitle.topAnchor),
                headerFaceButton.bottomAnchor.constraint(equalTo: floatingTitle.bottomAnchor),
                headerFaceButton.leadingAnchor.constraint(equalTo: floatingTitle.leadingAnchor),
                headerFaceButton.trailingAnchor.constraint(equalTo: floatingTitle.trailingAnchor),
            ])
        } else {
            navTitleRow.insertArrangedSubview(headerFaceButton, at: 0)
        }
    }

    /// As large as the floating bar has room for: the bar's own thickness and a little past it,
    /// into the gap the system leaves over its buttons and the air under them. An older bar has a
    /// ground of its own with an edge, which the face stays on.
    private var floatingFaceSide: CGFloat {
        let bar = navigationController?.navigationBar.bounds.size ?? .zero
        let thickness = min(bar.width, bar.height)
        guard thickness > 0 else { return 64 }
        if #available(iOS 26.0, *) { return min(64, thickness + 10) }
        return min(64, thickness + 2)
    }

    /// Anything that wants the box itself keeps it home: words being typed, a lift, the list over
    /// it, a find, a take or a call, the rewrite overlay, a page that has not been shown yet.
    private var readingHeld: Bool {
        !hasRevealed || composer.isEditing || composer.lifted || paletteWanted || findVisible
            || composer.dictation.isOpen || composer.dictation.callLive || enhanceOverlay != nil
    }

    /// The page as the room reads it: how far it stands from its two resting ends, the top read
    /// as it stands with the header away, so the header leaving never sets the page on its top.
    func readingPage() -> ReadingRoom.Page {
        let inset = collectionView.adjustedContentInset
        let offset = collectionView.contentOffset.y
        let end = max(
            -inset.top, collectionView.contentSize.height + inset.bottom - collectionView.bounds.height)
        return ReadingRoom.Page(
            offset: Double(offset), fromEnd: Double(end - offset),
            fromTop: Double(offset + inset.top - headerShare))
    }

    /// The part of the page's top inset the header holds while it is shown and may step aside.
    private var headerShare: CGFloat {
        guard readingParts.header, let navigationController,
            navigationController.topViewController === self,
            !navigationController.isNavigationBarHidden
        else { return 0 }
        return max(0, collectionView.safeAreaInsets.top - (view.window?.safeAreaInsets.top ?? 0))
    }

    /// How far the box and its chips must drop to leave the window, their shadow included.
    private var boxDepth: CGFloat {
        let box = composer.restingFrame
        let chips = composerAccessories.restingFrame
        let top = chips.height > 0 ? min(box.minY, chips.minY) : box.minY
        return max(0, view.bounds.maxY - top) + Theme.Spacing.l
    }

    func readingDragBegan() {
        readerScrolling = true
        guard readingParts.any, !readingHeld else { return }
        readingRoom.dragBegan(at: readingPage())
    }

    func readingScrolled() {
        guard readingParts.any else { return }
        let page = readingPage()
        guard !readingHeld else { return }
        if let change = readingRoom.scrolled(
            to: page, byReader: readerScrolling, depth: Double(boxDepth))
        {
            show(change, at: page, felt: readerScrolling)
        } else if readingRoom.stance != .docked {
            drawBox(at: page, animated: false)
        }
    }

    /// The finger lifted toward `target`: a page that will come to rest on its end, or on the first
    /// row, brings everything home while it is still gliding there. One that would stop less than a
    /// line short of the end is put on it, so the box never lands over the last line; one that
    /// stops further up stays where the hand left it.
    func readingReleased(toward target: inout CGPoint) {
        guard readingParts.any, !readingHeld else { return }
        var landing = readingPage()
        let travel = Double(target.y) - landing.offset
        landing.offset += travel
        landing.fromEnd -= travel
        landing.fromTop += travel
        guard let change = readingRoom.released(toward: landing, depth: Double(boxDepth)) else { return }
        if change == .docked, landing.fromTop > ReadingRoom.arrival, landing.fromEnd > 0 {
            target.y += CGFloat(landing.fromEnd)
            landing.offset += landing.fromEnd
            landing.fromTop += landing.fromEnd
            landing.fromEnd = 0
        }
        show(change, at: landing, felt: true)
    }

    func readingSettled() {
        readerScrolling = false
    }

    /// The conversation grew under a page let go with the box part of the way in: the end moved
    /// off, so the box goes down with it rather than standing over the new words.
    func readingPageGrew() {
        guard readingParts.any, readingRoom.stance != .docked, !readerScrolling, !readingHeld else { return }
        drawBox(at: readingPage(), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// The arrow, the keyboard, a leaving: everything home, felt only when the reader's own hand
    /// brought it. On the first row the bar is already home, so only the box rises.
    func bringReadingHome(felt: Bool, animated: Bool = true) {
        guard readingRoom.dock() != nil else { return }
        show(.docked, at: readingPage(), felt: felt, animated: animated)
    }

    /// Puts the bar back as the conversation leaves the stack, with the move that takes it away,
    /// so whatever is shown next finds its bar where it left it.
    func releaseReadingRoom(animated: Bool) {
        guard readingRoom.dock() != nil else { return }
        if let navigationController, navigationController.isNavigationBarHidden {
            navigationController.setNavigationBarHidden(false, animated: animated)
        }
        shadeStatusBar(false, animated: false)
        drawBox(at: readingPage(), animated: false)
    }

    private func show(
        _ stance: ReadingRoom.Stance, at page: ReadingRoom.Page, felt: Bool, animated: Bool = true
    ) {
        let aside = stance == .aside
        let seen = stance != .atTop || readingParts.header
        if felt, seen { aside ? Theme.Haptics.stepAside() : Theme.Haptics.stepBack() }
        MidgarLog.info(
            "reading room \(stance) offset=\(Int(page.offset)) fromEnd=\(Int(page.fromEnd))",
            category: .ui)
        let motion = animated && !UIAccessibility.isReduceMotionEnabled
        if !aside, page.fromTop <= ReadingRoom.arrival, navigationController?.isNavigationBarHidden == true {
            keepsTopThroughDock = true
        }
        moveBar(aside: aside, animated: motion)
        drawBox(at: page, animated: motion, rising: stance == .docked)
    }

    private func moveBar(aside: Bool, animated: Bool) {
        guard let navigationController, navigationController.topViewController === self else { return }
        let hidden = aside && readingParts.header
        guard navigationController.isNavigationBarHidden != hidden else { return }
        navigationController.setNavigationBarHidden(hidden, animated: animated)
        shadeStatusBar(hidden, animated: animated)
    }

    /// iOS 26 draws the transcript's own edge under the status bar once the bar has gone; iOS 18
    /// draws nothing, which would leave the clock standing on the words, so a strip of the bar's
    /// material reaching down to the safe area stands in for the edge there.
    private func placeStatusShade() {
        if #available(iOS 26.0, *) { return }
        statusShade.isUserInteractionEnabled = false
        statusShade.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(statusShade, aboveSubview: collectionView)
        NSLayoutConstraint.activate([
            statusShade.topAnchor.constraint(equalTo: view.topAnchor),
            statusShade.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusShade.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusShade.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
        ])
    }

    private func shadeStatusBar(_ shown: Bool, animated: Bool) {
        guard statusShade.superview != nil else { return }
        let effect = shown ? UIBlurEffect(style: .systemChromeMaterial) : nil
        guard animated else {
            statusShade.effect = effect
            return
        }
        UIView.animate(withDuration: shown ? 0.3 : 0.2) { self.statusShade.effect = effect }
    }

    /// Draws the box where the room says it stands for this page. A step aside falls away
    /// without a bounce; a return settles with a little one, the way a thing put down does.
    private func drawBox(at page: ReadingRoom.Page, animated: Bool, rising: Bool = false) {
        let drop =
            readingParts.box
            ? CGFloat(readingRoom.boxDrop(at: page, depth: Double(boxDepth))) : 0
        guard abs(drop - boxDrop) > 0.5 || (drop == 0 && boxDrop != 0) else { return }
        boxDrop = drop
        let place = {
            let lift = drop < 0.5 ? CGAffineTransform.identity : CGAffineTransform(translationX: 0, y: drop)
            for part in self.boxParts where part.transform != lift { part.transform = lift }
            self.placeFABForBox()
        }
        let away = drop >= boxDepth - 0.5
        for part in boxParts {
            part.isUserInteractionEnabled = !away
            part.accessibilityElementsHidden = away
        }
        guard animated else {
            place()
            return
        }
        UIView.animate(
            springDuration: rising ? 0.46 : 0.36, bounce: rising ? 0.14 : 0, initialSpringVelocity: 0,
            delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: place)
    }

    /// Where the jump arrow stands while the box is lower than its place: it goes down with the
    /// box as far as the bottom edge allows and waits there, still under the thumb.
    var fabDrop: CGFloat {
        guard boxDrop > 0 else { return 0 }
        let floor = view.bounds.maxY - max(view.safeAreaInsets.bottom, Theme.Spacing.m) - Theme.Spacing.s
        return min(boxDrop, max(0, floor - fab.restingFrame.maxY))
    }

    /// The arrow's transform for a scale it is drawn at, with the box's drop under it.
    func fabTransform(scale: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: 0, y: fabDrop).scaledBy(x: scale, y: scale)
    }

    private func placeFABForBox() {
        let scale = fabShown || UIAccessibility.isReduceMotionEnabled ? 1 : 0.6
        let wanted = fabTransform(scale: scale)
        if fab.transform != wanted { fab.transform = wanted }
    }

    /// The bar is back over a page that was resting on its first row: the row goes back under it
    /// rather than staying where the bar now covers it.
    private func keepTopUnderBar() {
        keepsTopThroughDock = false
        let top = -collectionView.adjustedContentInset.top
        guard collectionView.contentOffset.y > top, collectionView.contentOffset.y - top < 160 else {
            return
        }
        collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: top), animated: true)
    }

    @objc private func readingRoomSettingChanged() {
        view.setNeedsLayout()
    }

    @objc private func readingTypingBegan(_ note: Notification) {
        guard let field = note.object as? UIView, field.isDescendant(of: view) else { return }
        bringReadingHome(felt: false)
    }
}

extension UIView {
    /// Where layout put the view, before any transform it is drawn with.
    var restingFrame: CGRect {
        CGRect(
            x: center.x - bounds.width / 2, y: center.y - bounds.height / 2, width: bounds.width,
            height: bounds.height)
    }
}

#if DEBUG
    extension ChatViewController {
        /// `TAILSCODE_READING_DRIVE=<seconds>` reads the page the way a finger would once the chat
        /// stands, because no tool can drag on a device: a drag up the conversation that sends the
        /// bar and the box aside, then after the same wait a drag down that lets go just above the
        /// end, in the box's room, where the page must stay, so both moves can be seen and
        /// photographed on a real screen.
        func driveReadingIfAsked() {
            guard let raw = ProcessInfo.processInfo.environment["TAILSCODE_READING_DRIVE"] else { return }
            let wait = Double(raw) ?? 3
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                await self?.driveReadingDrag { _, _, from in from - 360 }
                try? await Task.sleep(for: .seconds(wait))
                await self?.driveReadingDrag { _, end, _ in end - 60 }
            }
        }

        /// One drag a frame at a time over about half a second to where `place` puts it, given the
        /// page's top, its end and where it starts, told to the room as `UIScrollView` tells its
        /// delegate of a finger, then let go where it stands.
        private func driveReadingDrag(to place: (CGFloat, CGFloat, CGFloat) -> CGFloat) async {
            scrollViewWillBeginDragging(collectionView)
            let inset = collectionView.adjustedContentInset
            let top = -inset.top
            let end = max(top, collectionView.contentSize.height + inset.bottom - collectionView.bounds.height)
            let from = collectionView.contentOffset.y
            let to = min(end, max(top, place(top, end, from)))
            let frames = 28
            for frame in 1...frames {
                let y = from + (to - from) * CGFloat(frame) / CGFloat(frames)
                collectionView.setContentOffset(CGPoint(x: collectionView.contentOffset.x, y: y), animated: false)
                try? await Task.sleep(for: .milliseconds(16))
            }
            var target = collectionView.contentOffset
            readingReleased(toward: &target)
            scrollViewDidEndDragging(collectionView, willDecelerate: false)
            if target != collectionView.contentOffset { collectionView.setContentOffset(target, animated: true) }
            MidgarLog.info(
                "reading drive from=\(Int(from)) to=\(Int(to)) landing=\(Int(target.y)) end=\(Int(end)) following=\(!userScrolledUp) boxDrop=\(Int(boxDrop))",
                category: .ui)
        }
    }
#endif
