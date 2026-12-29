import TailscodeCore
import UIKit

/// Clean in the transcript: the context rows are built with, the pinch that moves one chat a stop
/// shorter or fuller, Show all, and the answers a reply's buttons send.
extension ChatViewController {
    var cleanContext: CleanContext {
        CleanContext(chat: viewModel.session.id, surface: Self.cleanSurface(traitCollection), isOn: true,
            staysHere: DeviceChat.staysHere(profileID: viewModel.contextID))
    }

    static func cleanSurface(_ traits: UITraitCollection) -> CleanSurface {
        traits.userInterfaceIdiom == .phone ? .small : .regular
    }

    func installCleanPinch() {
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(cleanPinched(_:)))
        pinch.cancelsTouchesInView = false
        collectionView.addGestureRecognizer(pinch)
    }

    /// Pinching in reads the chat one stop shorter, out one fuller, once per pinch.
    @objc func cleanPinched(_ pinch: UIPinchGestureRecognizer) {
        guard pinch.state == .ended else { return }
        let steps = pinch.scale < 0.8 ? 1 : pinch.scale > 1.25 ? -1 : 0
        guard steps != 0 else { return }
        let surface = Self.cleanSurface(traitCollection)
        guard let level = CleanChatLevels.nudge(viewModel.session.id, by: steps, surface: surface) else {
            Theme.Haptics.warning()
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        showCleanStop(level)
    }

    /// The stop a pinch landed on, said for a moment over the transcript.
    func showCleanStop(_ level: CleanLevel) {
        let recipe = CleanSetting.current
        let label = CleanStopLabel()
        label.text = "\(recipe.name(of: level)) · \(level.caption)"
        label.font = Theme.Ramp.font(.rowTitleStrong)
        label.textColor = Theme.Color.label
        label.textAlignment = .center
        label.backgroundColor = Theme.Color.secondaryBackground.withAlphaComponent(0.96)
        label.layer.cornerRadius = 18
        label.layer.cornerCurve = .continuous
        label.clipsToBounds = true
        label.alpha = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            label.heightAnchor.constraint(greaterThanOrEqualToConstant: 36),
            label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
        ])
        UIAccessibility.post(notification: .announcement, argument: label.text)
        UIView.animate(withDuration: 0.18) { label.alpha = 1 }
        UIView.animate(withDuration: 0.3, delay: 1.4, options: [.curveEaseIn]) { label.alpha = 0 } completion: { _ in
            label.removeFromSuperview()
        }
    }

    /// Draws a reply opened or tidied by its mark in the same turn as the press, with no animation,
    /// rather than on the change notice a hop later: the reply is under the reader's finger.
    func renderCleanNow() {
        UIView.performWithoutAnimation {
            render(lastRenderedState ?? viewModel.state)
            collectionView.layoutIfNeeded()
        }
    }

    @objc func cleanDidChange(_ note: Notification) {
        if let key = CleanChange.key(note),
            !CleanTranscript.affects(key, messages: viewModel.state.messages)
        {
            return
        }
        guard !cleanRebuildPending else { return }
        cleanRebuildPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.cleanRebuildPending = false
            self.offer(self.viewModel.state)
        }
    }

    /// Opens or tidies what a mark stands for, or moves the whole chat a stop and says where it landed.
    func takeCleanMark(_ act: CleanMark.Choice.Act, at address: URL) {
        let level = CleanMark.take(act, at: address, surface: Self.cleanSurface(traitCollection))
        renderCleanNow()
        if let level { showCleanStop(level) }
    }

    /// What the mark does as actions VoiceOver and Full Keyboard Access can reach, since a glyph
    /// inside the words is not an element of its own.
    func offerCleanToggle(_ bar: CleanBar?, on cell: TextBubbleCell) {
        guard let bar else { return }
        let address = CleanMark.address(bar)
        cell.accessibilityCustomActions = CleanMark.choices(address, surface: Self.cleanSurface(traitCollection)).map {
            choice in
            UIAccessibilityCustomAction(name: choice.act == .toggle ? CleanMark.spoken(bar) : choice.title) {
                [weak self] _ in
                self?.takeCleanMark(choice.act, at: address)
                return true
            }
        }
    }

    func pickClean(_ asking: CleanAsking, question: Int, answer: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        if asking.sendsOnPick {
            sendClean(CleanDecisions.answer([question: answer], to: asking.decisions), key: asking.key)
            return
        }
        CleanPicks.pick(answer, question: question, in: asking.key)
    }

    func sendCleanPicks(_ asking: CleanAsking) {
        guard let answer = asking.answer else { return }
        sendClean(answer, key: asking.key)
    }

    func sendCleanYourCall(_ asking: CleanAsking) {
        sendClean(CleanDecisions.yourCallAnswer, key: asking.key)
    }

    private func sendClean(_ text: String, key: String) {
        viewModel.send(text)
        CleanPicks.clear(key)
    }
}

/// A label with room around its words, for the stop a pinch lands on.
final class CleanStopLabel: UILabel {
    var insets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}
