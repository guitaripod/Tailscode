import Foundation

/// What is sent to me about a cloud picture, through the board Report a Bug has. The first line is in English
/// whatever the app speaks, because it is what I sort them by.
public enum CloudReport {
    public enum Reason: String, Sendable, CaseIterable {
        case person
        case harmful
        case hateful
        case other

        public var title: String {
            switch self {
            case .person: return Localized.text("It shows someone who never agreed")
            case .harmful: return Localized.text("It is sexual or violent")
            case .hateful: return Localized.text("It is hateful or meant to deceive")
            case .other: return Localized.text("Something else")
            }
        }
    }

    /// A finished picture somebody finds wrong.
    public static func text(_ reason: Reason, of picture: ImageGenPicture) -> String {
        let made = picture.cloud.map { "\($0.maker), \($0.size.rawValue)" } ?? "unknown"
        return lines(
            "Cloud picture report: \(reason.rawValue)",
            ["Picture: \(picture.name)", "Made: \(stamp(picture.madeAt)), \(made)"], words: picture.prompt)
    }

    /// A picture that was turned down and should not have been.
    public static func mistake(_ ask: ImageGenAsk, refusal: CloudRefusal, at moment: Date = Date()) -> String {
        lines(
            "Cloud refused by mistake: \(refusal.reason ?? refusal.kind.rawValue)",
            ["When: \(stamp(moment))", "Pictures attached: \(ask.references.count)"], words: ask.prompt)
    }

    /// The first words of asking for a closing to be looked at, for somebody to go on from.
    public static var look: String { "Cloud is closed for me: please look at it.\n\n" }

    private static func lines(_ head: String, _ facts: [String], words: String) -> String {
        ([head] + facts + ["", words]).joined(separator: "\n")
    }

    private static func stamp(_ moment: Date) -> String { moment.ISO8601Format() }
}

extension CloudWords {
    public static var reportTitle: String { Localized.text("Report This Picture") }

    public static var reportQuestion: String { Localized.text("What is wrong with it?") }

    public static var reportPicture: String { Localized.text("Send the picture too") }

    public static var reportPictureNote: String { Localized.text("Without it I only see your words") }

    public static var reportSend: String { Localized.text("Send") }

    public static var reportNote: String { Localized.text("I read every report and answer it here.") }

    public static var reportSent: String { Localized.text("Sent. I answer it under Report a Bug.") }

    public static var reportFailed: String { Localized.text("It could not be sent. Try again in a moment.") }

    public static var mistakeQuestion: String { Localized.text("Send me these words?") }

    public static var mistakeNote: String {
        Localized.text("I see what you asked for and why it was turned down, and answer under Report a Bug.")
    }
}
