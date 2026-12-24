import ObjectiveC
import Testing
import UIKit

@testable import Tailscode

/// The caret of an empty prompt box, a chat's and Home's, at every size somebody reads at: it stands on the
/// middle the placeholder and the buttons are centred on, and the box is no taller for a smaller line. The boxes
/// stand clear of the screen's edges, whose safe areas would move the words inside them.
@MainActor
@Suite(.serialized)
struct ComposerCaretTests {
    nonisolated private static let sizes: [UIContentSizeCategory] = [
        .extraSmall, .small, .medium, .large, .extraExtraExtraLarge, .accessibilityExtraExtraExtraLarge,
    ]

    @Test(arguments: sizes) func theCaretStandsInTheMiddleOfTheLine(size: UIContentSizeCategory) throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        reading(at: size) {
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = size
            window.frame = CGRect(x: 0, y: 0, width: 420, height: 900)
            window.isHidden = false
            let chat = ComposerView(frame: CGRect(x: 0, y: 300, width: 420, height: 200))
            window.addSubview(chat)
            fit(chat)
            check(chat.textView, placeholder: chat.placeholder, in: chat, box: chat.dictationBox, size: size)
            let home = HomeComposerBar(frame: CGRect(x: 0, y: 300, width: 420, height: 200))
            window.addSubview(home)
            fit(home)
            check(home.dictationTextView, placeholder: home.dictationPlaceholder, in: home, box: home.dictationBox, size: size)
            window.isHidden = true
        }
    }

    private func check(_ words: UITextView, placeholder: UIView, in host: UIView, box: UIView, size: UIContentSizeCategory) {
        let caret = words.convert(words.caretRect(for: words.beginningOfDocument), to: host)
        #expect(abs(caret.midY - placeholder.frame.midY) <= 0.75, "\(size.rawValue) \(type(of: host)) caret \(caret) placeholder \(placeholder.frame)")
        if size <= .large { #expect(abs(box.bounds.height - 52) <= 1, "\(size.rawValue) \(type(of: host)) \(box.bounds.height)") }
    }

    private func fit(_ box: UIView) {
        for _ in 0..<2 {
            box.frame.size.height = box.systemLayoutSizeFitting(
                CGSize(width: box.frame.width, height: 0), withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            ).height
            box.setNeedsLayout()
            box.layoutIfNeeded()
        }
    }

    /// Runs `body` as an app whose reader chose `size`. The size is the system's to say and no test can set it, so
    /// what scales every face answers for this one meanwhile.
    private func reading(at size: UIContentSizeCategory, _ body: () -> Void) {
        let traits = UITraitCollection(preferredContentSizeCategory: size)
        guard let method = class_getInstanceMethod(UIFontMetrics.self, #selector(UIFontMetrics.scaledFont(for:))) else {
            Issue.record("UIFontMetrics no longer scales a font")
            return
        }
        let answer: @convention(block) (UIFontMetrics, UIFont) -> UIFont = { $0.scaledFont(for: $1, compatibleWith: traits) }
        let own = method_setImplementation(method, imp_implementationWithBlock(answer))
        NotificationCenter.default.post(name: UIContentSizeCategory.didChangeNotification, object: nil)
        defer {
            method_setImplementation(method, own)
            NotificationCenter.default.post(name: UIContentSizeCategory.didChangeNotification, object: nil)
        }
        let expected = UIFontMetrics(forTextStyle: .body).scaledValue(for: 17, compatibleWith: traits)
        #expect(abs(Theme.Ramp.font(.answer).pointSize - expected) <= 1, "the ramp did not take \(size.rawValue)")
        body()
    }
}
