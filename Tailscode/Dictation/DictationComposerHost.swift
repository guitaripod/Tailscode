import AVFAudio
import MidgarCore
import TailscodeCore
import UIKit

/// What a composer tells dictation about itself: its text view, the glass box the edge is drawn
/// round, its Send, who presents a sheet, how it reacts when words are written into it, and where
/// the take's status line stands inside the box.
@MainActor
protocol DictationComposerHost: AnyObject {
    var dictationTextView: UITextView { get }
    var dictationPlaceholder: UIView { get }
    var dictationBox: UIView { get }
    var dictationSendControl: UIView { get }
    var dictationPresenter: UIViewController? { get }
    func dictationDidWrite()
    func dictationSend()
    func dictationSetListening(_ listening: Bool)
    /// The take has heard its first words, or no longer holds any: Send answers for them as it does for words
    /// in the box.
    func dictationHeldWordsChanged()
    /// Seats the status line level with the microphone, or lets it go: what else stands there steps
    /// aside while it shows. Where nothing is written that it would cover, it `sharesLine` with the
    /// words and a box of one line stays one; otherwise it has the row under them, which such a box
    /// grows.
    func dictationShowStatus(_ status: DictationHintView, shown: Bool, sharesLine: Bool)
}

/// How Send answers a held take: a faint glow says it is a place to drop onto, and a take armed
/// to send rings it and lifts it.
enum DictationSendInvite: Equatable {
    case none
    case invited
    case armed
}

extension DictationComposerHost {
    /// Lights Send as a drop target while a take is held, and rings it when the take is armed to
    /// send.
    func dictationInvite(_ invite: DictationSendInvite) {
        let send = dictationSendControl
        let accent = Theme.Color.accent.cgColor
        let reduce = UIAccessibility.isReduceMotionEnabled
        let changes = {
            send.transform = invite == .armed && !reduce ? CGAffineTransform(scaleX: 1.15, y: 1.15) : .identity
            send.layer.shadowColor = accent
            send.layer.shadowOffset = .zero
            send.layer.shadowRadius = invite == .armed ? 12 : 8
            send.layer.shadowOpacity = invite == .none ? 0 : (invite == .armed ? 0.95 : 0.45)
        }
        UIView.animate(
            withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.7, initialSpringVelocity: 0.4,
            options: [.allowUserInteraction, .beginFromCurrentState], animations: changes)
    }
}

/// How a composer moves what stands beside its microphone when a take's status line takes or leaves its seat: the same
/// spring the capsule opens with, or a short crossfade under Reduced Motion.
enum DictationSeat {
    @MainActor
    static func move(_ changes: @escaping () -> Void) {
        if UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
        } else {
            UIView.animate(
                withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0.3,
                options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
        }
    }

    /// The paperclip and the line about a take stand in one place, so what leaves is all but gone before what
    /// comes can be read through it.
    static func trade(_ leaving: UIView, for arriving: UIView) {
        let options: UIView.AnimationOptions = [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]
        UIView.animate(withDuration: 0.12, delay: 0, options: options) { leaving.alpha = 0 }
        UIView.animate(withDuration: 0.2, delay: 0.08, options: options) { arriving.alpha = 1 }
    }
}

/// The engine and the microphone this process dictates with: Apple's on-device transcriber from
/// iOS 26, a scripted one in the demo world, nothing below 26 (the keyboard's own microphone is
/// still there). Readiness is asked per language and remembered until something says it moved.
@MainActor
final class DictationEngines {
    static let shared = DictationEngines()
    static let didChange = Notification.Name("tailscode.dictation.engines.didChange")

    let demo = DemoMode.isActive
    private(set) var recognizer: (any DictationRecognizer)?
    private var known: [String: DictationReadiness] = [:]

    init() {
        DictationTrace.sink = { line in MidgarLog.info(line, category: .chat) }
        if demo {
            recognizer = Self.demoRecognizer()
        } else if #available(iOS 26, *) {
            recognizer = AppleDictationRecognizer()
        }
    }

    var isSupported: Bool { recognizer != nil }

    /// The demo’s scripted voice. A debug launch may give it other words, `TAILSCODE_DICTATION_SCRIPT`, and speaks them at
    /// the pace a film is made at.
    private static func demoRecognizer() -> DictationDemoRecognizer {
        #if DEBUG
            guard let words = ProcessInfo.processInfo.environment["TAILSCODE_DICTATION_SCRIPT"] else { return DictationDemoRecognizer() }
            return DictationDemoRecognizer(script: words, wordDelay: MidgarFilmPace.stretched(0.24))
        #else
            return DictationDemoRecognizer()
        #endif
    }

    /// A microphone of its own for each take: the input as it comes, never the call's voice path.
    func capture() -> any VoiceAudioCapture {
        demo ? DictationDemoCapture() : AppleDictationCapture()
    }

    /// The language a take would listen in and whether it can, for the person's choice and the
    /// keyboard's language.
    func readiness(hint: String?) async -> (DictationReadiness, String?) {
        guard let recognizer else { return (.unavailable(.engine("unsupported")), nil) }
        if !demo, AVAudioApplication.shared.recordPermission == .denied {
            return (.unavailable(.microphoneDenied), nil)
        }
        let choice = DictationPreferences.language
        guard let language = await recognizer.language(for: choice, hint: hint) else {
            return (.unavailable(.languageUnsupported(choice ?? hint ?? Locale.current.identifier)), nil)
        }
        let readiness = await recognizer.readiness(language: language)
        known[language] = readiness
        return (readiness, language)
    }

    func languages() async -> [String] {
        await recognizer?.languages() ?? []
    }

    func moved() {
        known = [:]
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
