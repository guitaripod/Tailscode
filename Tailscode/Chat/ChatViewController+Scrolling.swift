import MidgarCore
import TailscodeCore
import UIKit

extension ChatViewController {
    /// The transcript fills the screen behind the composer, so it reserves the
    /// composer's on-screen height at the bottom (the automatic inset adjustment
    /// already accounts for the home indicator) and — because a `.plain` list is
    /// top-aligned — pads the top so a short transcript rests just above the
    /// composer instead of stranding it under the navigation bar.
    /// How tall the composer may stand when its box is lifted to the page: from its own bottom
    /// edge up to under the bar, less whatever floats above the box. The chips are counted at
    /// the height they stood at before the box rose, or want now if a chip has landed since,
    /// never the height they have: a box that has already taken too much has squeezed them and
    /// would be told it had room to spare. A list that is up over the box keeps room of its own,
    /// so `@` in a full page still finds a file.
    func composerRoom() -> CGFloat {
        let ceiling = view.safeAreaLayoutGuide.layoutFrame.minY + Self.barEdge
            + (banner.isHidden ? 0 : banner.bounds.height)
        let fitting = composerAccessories.systemLayoutSizeFitting(
            CGSize(width: composerAccessories.bounds.width, height: 0),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        ).height
        let wanted = max(fitting, restingAccessoryHeight)
        let floating = wanted > 0 ? wanted + Theme.Spacing.xs : 0
        let list: CGFloat = paletteWanted ? Self.listRoom : 0
        return max(0, composer.restingFrame.maxY - ceiling - floating - list)
    }

    static let listRoom: CGFloat = 196
    /// How far under the navigation bar its soft edge still dims what passes beneath it. A chip
    /// that stops short of this is read whole; one pushed into it loses its top.
    static let barEdge: CGFloat = 28

    func giveComposerRoom() {
        if composer.liftExtra < 0.5 { restingAccessoryHeight = composerAccessories.bounds.height }
        composer.roomMoved(animated: false)
        let veil = min(1, composer.liftExtra / 96)
        if veil > 0, liftScrim.alpha == 0 { view.insertSubview(liftScrim, belowSubview: composer) }
        if abs(liftScrim.alpha - veil) > 0.01 { liftScrim.alpha = veil }
        liftScrim.isUserInteractionEnabled = composer.lifted
    }

    @objc func letComposerDown() {
        composer.setLifted(false)
    }

    func updateTranscriptInsets() {
        let box = composer.restingFrame
        let chips = composerAccessories.restingFrame
        let composerTop = (composerAccessories.bounds.height > 0
            ? min(box.minY, chips.minY)
            : box.minY) + composer.liftExtra
        let transcriptEnd = collectionView.frame.maxY
        let chromeGap =
            factsRow.isHidden && noticeStack.isHidden ? 0 : CGFloat(ChatChrome.transcriptToChrome)
        let composerInset =
            max(0, transcriptEnd - composerTop - collectionView.safeAreaInsets.bottom) + chromeGap
        emptyStateClearance =
            composerAccessories.bounds.height > 0
            ? max(0, box.minY - chips.minY) + chromeGap : 0
        builtEmptyState?.bottomClearance = emptyStateClearance
        let bannerInset: CGFloat = banner.isHidden ? 0 : banner.bounds.height
        let available =
            min(composerTop, transcriptEnd) - collectionView.safeAreaInsets.top - bannerInset
        canvasPadding = freshCanvasPadding(
            chrome: collectionView.safeAreaInsets.top + bannerInset + composerInset)
        let bottomInset = composerInset + canvasPadding
        if abs(collectionView.contentInset.bottom - bottomInset) > 0.5 {
            let parked = isParkedOnEnd()
            collectionView.contentInset.bottom = bottomInset
            collectionView.verticalScrollIndicatorInsets.bottom = composerInset
            if parked { carryEnd() }
        }

        let contentHeight = collectionView.collectionViewLayout.collectionViewContentSize.height
        let topInset =
            bannerInset + (canvasPromptIDs.isEmpty ? max(0, available - contentHeight) : 0)
        if abs(collectionView.contentInset.top - topInset) > 0.5 {
            collectionView.contentInset.top = topInset
        }
        pinFreshCanvas()
        keepEndClear()
    }

    /// A row that measured itself, a transcript that grew: a reader who was on the end of the page
    /// is still on it. While a live answer is being written the glide owns the end, and it
    /// follows the written edge rather than the laid-out one, so this leaves that alone.
    func contentHeightMoved(from old: CGFloat) {
        guard isViewLoaded, view.window != nil, hasRevealed else { return }
        defer { readingPageGrew() }
        if let unrevealed = unrevealedHeight(), unrevealed > 0 {
            updateTranscriptInsets()
            return
        }
        let inset = collectionView.adjustedContentInset
        let before = max(-inset.top, old + inset.bottom - collectionView.bounds.height)
        let wasOnEnd = collectionView.contentOffset.y >= before - 24
        let following =
            canvasPromptIDs.isEmpty && !userScrolledUp && !isFingerDown
            && (wasOnEnd || CACurrentMediaTime() < settleUntil)
        updateTranscriptInsets()
        if following { carryEnd() }
    }

    /// How far the page is from the offset at which its end rests against whatever stands in
    /// front of it. Measured against the real inset, which the reading `isNearBottom` takes for
    /// following a live answer deliberately does not: with the keyboard up that reading calls
    /// nearly every offset near the bottom.
    private func distanceFromRestingEnd(unrevealed: CGFloat = 0) -> CGFloat {
        let inset = collectionView.adjustedContentInset
        return FreshCanvas.distanceFromRestingEnd(
            offset: collectionView.contentOffset.y, viewport: collectionView.bounds.height,
            contentHeight: collectionView.contentSize.height, unrevealed: unrevealed,
            topInset: inset.top, bottomInset: inset.bottom)
    }

    /// Whether the reader is on the end of the transcript, so that a change in what stands in
    /// front of it — a chip arriving above the composer, the pill row growing the box, the
    /// keyboard going — has to carry the end along. Without it the room under the transcript
    /// changes and the page stays where it was, which is how the last rows of a chat ended up
    /// behind the chips: the end was scrolled to before the chips had a height.
    func isParkedOnEnd() -> Bool {
        guard canvasPromptIDs.isEmpty, !userScrolledUp, !isFingerDown else { return false }
        return abs(distanceFromRestingEnd()) < 120
    }

    /// The end of the transcript is never left behind the composer: whoever scrolled last — the
    /// keyboard's own animation, a row finishing its measuring — a reader who is on the end is put
    /// back on it once the page has stopped moving.
    func keepEndClear() {
        guard isParkedOnEnd(), distanceFromRestingEnd() > 1 else { return }
        carryEnd()
    }

    /// The written end carried while an answer is being written. A glide already under way takes
    /// the change in its stride: every arrival rebuilds the transcript and asks for the bottom,
    /// and the row re-measures the page each time the answer wraps, and landing on the written
    /// end there cut the glide short, a hop of half a line in one frame on every line.
    private func carryWrittenEnd() {
        guard followClock == nil else {
            followGliding = true
            return
        }
        followVisibleEnd()
    }

    /// Keeps a reader who is on the end there while the page turns or takes another size, which moves the end by
    /// more than a page that only makes room for something ever does.
    func keepEnd(through transition: any UIViewControllerTransitionCoordinator) {
        transition.animate { [weak self] _ in
            guard let self else { return }
            self.view.layoutIfNeeded()
            self.carryEnd()
        } completion: { [weak self] _ in
            guard let self, !self.userScrolledUp, !self.isFingerDown else { return }
            self.carryEnd()
        }
    }

    /// Puts the end of the transcript back against whatever now stands in front of it.
    func carryEnd() {
        if let unrevealed = unrevealedHeight(), unrevealed > 0 {
            carryWrittenEnd()
            return
        }
        let inset = collectionView.adjustedContentInset
        let end = collectionView.contentSize.height + inset.bottom - collectionView.bounds.height
        collectionView.contentOffset.y = max(-inset.top, end)
    }
}

extension ChatViewController {
    func scrollTo(id: String) {
        guard let index = dataSource.snapshot().indexOfItem(id) else { return }
        let path = IndexPath(item: index, section: 0)
        #if DEBUG
            if TourDriver.isFilming,
                let attributes = collectionView.layoutAttributesForItem(at: path)
            {
                tourGlide(
                    to: attributes.frame.minY - collectionView.adjustedContentInset.top - 10,
                    duration: 1.35)
                Theme.Haptics.selection()
                return
            }
        #endif
        collectionView.scrollToItem(at: path, at: .top, animated: true)
        Theme.Haptics.selection()
    }

    #if DEBUG
        /// UIKit's `scrollToItem(animated:)` covers any distance in the same ~0.3s, so
        /// a long jump lands as a snap and a growing transcript re-snaps on every
        /// render. A take needs the list to move like a camera instead: eased, and
        /// paced by how far it actually has to travel.
        private func tourGlide(to y: CGFloat, duration: Double) {
            let top = -collectionView.adjustedContentInset.top
            let bottom = max(
                top,
                collectionView.contentSize.height + collectionView.adjustedContentInset.bottom
                    - collectionView.bounds.height)
            let target = min(max(y, top), bottom)
            guard abs(target - collectionView.contentOffset.y) > 0.5 else { return }
            UIView.animate(
                withDuration: duration, delay: 0,
                options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                self.collectionView.contentOffset.y = target
            }
        }
    #endif
}

extension ChatViewController {
    /// A subagent transcript reads as a run of work plus one answer: its thoughts
    /// and tool calls become steps, and its final message is what it reported to
    /// the conversation that spawned it.
    /// Merges any adjacent activity rows into one, so a run of thinking/tool steps (even across
    /// message boundaries) reads as a single collapsible group.
    /// Following the bottom is suspended for as long as a finger is on the transcript.
    ///
    /// A tap is not a drag, so `userScrolledUp` never hears about it: the finger goes down on a
    /// tool row's header, the next arrival of the turn scrolls the transcript out from under it,
    /// the touch leaves the header's bounds and the release arrives as `touchUpOutside` — the row
    /// never opens, and it looks like an expander that does not work while the agent is busy. So a
    /// press is watched for its own sake: it holds the transcript still where it is, and letting go
    /// re-pins it to the bottom if that is still where the reader was. Opening a row is what turns
    /// following off for real, and it does that itself.
    @objc func transcriptTouchChanged(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            isFingerDown = true
        case .ended, .cancelled, .failed:
            isFingerDown = false
            releaseHoldOfStoppedPage()
            guard canvasPromptIDs.isEmpty else { break }
            if !userScrolledUp, isNearBottom() { scrollToBottom(animated: true) }
        default:
            break
        }
    }

    /// A touch that only stops a moving page ends no drag and no slide the list tells of, so what
    /// was held back for the page is let go once the list has seen the finger leave.
    private func releaseHoldOfStoppedPage() {
        guard heldForScroll != nil || !heldRemeasures.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in self?.releaseScrollHold() }
    }

    func isNearBottom() -> Bool {
        distanceFromBottom() < 120
    }

    /// The page is pushed up by the writing, not by the layout. Every frame the reveal advances,
    /// the room under the prompt is measured again against what is now visible — which is what
    /// lets the canvas go exactly when the written words reach the end of the window — and once
    /// it has gone, a reader at the bottom is kept on the last written line rather than on the
    /// end of a paragraph they cannot see yet.
    func followWriting(revealMoved: Bool) {
        if !canvasPromptIDs.isEmpty {
            if revealMoved { updateTranscriptInsets() }
            pinFreshCanvas()
            return
        }
        guard !userScrolledUp, !isFingerDown, isNearBottom() else {
            followClock = nil
            followGliding = false
            return
        }
        guard revealMoved || followGliding else { return }
        followVisibleEnd(gliding: true)
    }

    /// Puts the last written line at the bottom of the viewport. Nothing happens when the live
    /// row is already whole, which is when following the bottom means what it always did.
    ///
    /// Gliding, the offset eases toward the written end on `FreshCanvas.followTime` rather than
    /// landing on it: the end moves a line at a time, and a page that jumped a line every time
    /// the reveal crossed one twitched under the writing. Either way it never moves back — the
    /// writing only grows, and a target behind the offset is a layout that has not caught up
    /// yet, not a place to go.
    private func followVisibleEnd(gliding: Bool = false) {
        guard let end = visibleEnd(), collectionView.contentSize.height - end > 0 else {
            followClock = nil
            followGliding = false
            return
        }
        let inset = collectionView.adjustedContentInset
        let total = inset.top + max(collectionView.contentSize.height, end) + inset.bottom
        let aim = end + (gliding ? writingLead() : 0)
        let target =
            FreshCanvas.followOffset(
                visibleEnd: inset.top + aim + inset.bottom, viewport: collectionView.bounds.height,
                contentHeight: total) - inset.top
        let current = glidePosition()
        let now = MidgarFilmPace.appTime(CACurrentMediaTime())
        let elapsed = gliding ? min(max(now - (followClock ?? now), 0), 0.1) : 0
        followClock = now
        let next = gliding && !UIAccessibility.isReduceMotionEnabled
            ? CGFloat(FreshCanvas.glide(current: current, target: target, elapsed: elapsed))
            : max(current, target)
        followGliding = gliding && abs(target - current) > 0.5
        followPosition = next
        guard landsOnNewPixel(next) else { return }
        collectionView.contentOffset.y = next
    }

    /// Whether an offset puts the page on a pixel other than the one it is on. The scroll view
    /// keeps its offset on whole pixels, so an offset that rounds to the same one would cost a
    /// pass of the list for a picture that does not change.
    private func landsOnNewPixel(_ offset: CGFloat) -> Bool {
        let pixel = 1 / max(collectionView.traitCollection.displayScale, 1)
        return abs((offset / pixel).rounded() * pixel - collectionView.contentOffset.y) > pixel / 2
    }

    /// Where the glide is, to the fraction of a pixel: the scroll view keeps its offset on whole
    /// pixels, and a glide that started each frame from there lost every step shorter than half a
    /// pixel, so on a slow stream or a fast screen it stood still until the gap grew past one and
    /// then moved a pixel or three at once. Anything else that moved the page since puts the
    /// glide back where the page is.
    private func glidePosition() -> CGFloat {
        let current = collectionView.contentOffset.y
        guard let followPosition, abs(followPosition - current) < 1 else { return current }
        return followPosition
    }

    /// Following resumes only from the bottom itself. A finger that lifted a few lines short of
    /// it has still scrolled up, and a render that yanks it the rest of the way is the transcript
    /// overruling the hand that just moved it. Measured against where the end rests above the box:
    /// measured against the bare window it held a whole box's height above the end, and a reader
    /// who stopped there to read or press something was taken to the end by the next words.
    func isAtBottom() -> Bool {
        distanceFromRestingEnd(unrevealed: unrevealedHeight() ?? 0) < 8
    }

    private func distanceFromBottom() -> CGFloat {
        FreshCanvas.distanceFromVisibleEnd(
            offset: collectionView.contentOffset.y, viewport: collectionView.bounds.height,
            contentHeight: collectionView.contentSize.height, unrevealed: unrevealedHeight() ?? 0)
    }

    func scrollToBottom(animated: Bool) {
        // Going to the bottom is a decision, and the canvas is the other one. Every caller here
        // means it — the jump pill, a card that needs the keyboard, a reader letting go — so the
        // room goes rather than the two of them taking turns moving the page.
        releaseCanvas()
        let count = dataSource.snapshot().numberOfItems
        guard count > 0 else { return }
        if let unrevealed = unrevealedHeight(), unrevealed > 0 {
            carryWrittenEnd()
            return
        }
        let indexPath = IndexPath(item: count - 1, section: 0)
        #if DEBUG
            if TourDriver.isFilming, animated,
                let attributes = collectionView.layoutAttributesForItem(at: indexPath)
            {
                tourGlide(
                    to: attributes.frame.maxY + collectionView.adjustedContentInset.bottom
                        - collectionView.bounds.height,
                    duration: 0.6)
                return
            }
        #endif
        collectionView.scrollToItem(at: indexPath, at: .bottom, animated: animated)
    }
}
