import Foundation

/// Something to ask a new machine for while it is set up. The Studio's own starters show what a model
/// can be trusted with (`ImageGenBrief.examples`); these are for somebody who has never asked for a
/// picture and wants one worth showing.
public struct FirstPictureIdea: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    public let prompt: String
    public let aspect: ImageGenAspect
    /// What to try on it once it is there.
    public let change: FirstPictureChange

    public static var all: [FirstPictureIdea] {
        [
            FirstPictureIdea(
                id: "fox", title: Localized.text("A fox in the snow"), symbol: "pawprint",
                prompt: Localized.text(
                    "A close wildlife photograph of a red fox sitting in fresh snow at the edge of a pine forest, "
                        + "looking straight into the camera. Snowflakes rest on its thick orange fur. Low golden sun from "
                        + "the left lights its face, and the dark trees behind it are softly out of focus."),
                aspect: .square,
                change: FirstPictureChange(
                    title: Localized.text("Make It Night"), symbol: "moon.stars",
                    prompt: Localized.text(
                        "Make it a clear winter night, with moonlight on the snow and stars over the trees. Keep the fox, its pose "
                            + "and everything else as it is."))),
            FirstPictureIdea(
                id: "city", title: Localized.text("A city in the rain"), symbol: "cloud.rain",
                prompt: Localized.text(
                    "A cinematic night photograph of a narrow city street after heavy rain. Red, blue and gold neon signs "
                        + "are mirrored in the wet asphalt. One person with a clear umbrella walks away down the middle of "
                        + "the street, and warm steam rises from a small food stall on the right."),
                aspect: .portrait,
                change: FirstPictureChange(
                    title: Localized.text("Make It Snow"), symbol: "snowflake",
                    prompt: Localized.text(
                        "Make it a heavy snowfall instead of rain, with fresh snow on the street, the signs and the umbrella. "
                            + "Keep the street, the person and everything else as it is."))),
            FirstPictureIdea(
                id: "house", title: Localized.text("A house by the sea"), symbol: "house",
                prompt: Localized.text(
                    "A small white house with a blue door on a grassy cliff above a calm turquoise sea, painted in soft "
                        + "gouache with visible brush strokes. Yellow wild flowers grow in the foreground, a wooden gate "
                        + "stands open, and large summer clouds are lit by late afternoon sun."),
                aspect: .landscape,
                change: FirstPictureChange(
                    title: Localized.text("Make It Stormy"), symbol: "cloud.bolt.rain",
                    prompt: Localized.text(
                        "Make it a storm, with dark clouds, rain and high waves breaking on the cliff, and a warm light in the "
                            + "windows. Keep the house, the gate and the painted look as they are."))),
            FirstPictureIdea(
                id: "astronaut", title: Localized.text("A cat in space"), symbol: "sparkles",
                prompt: Localized.text(
                    "A fluffy grey cat in a white astronaut suit floats inside a space station beside a large round "
                        + "window, its paw on the glass. The blue Earth fills the window and lights the cat's face. "
                        + "Detailed, playful, like a still from an animated film."),
                aspect: .square,
                change: FirstPictureChange(
                    title: Localized.text("Fly to Saturn"), symbol: "globe.europe.africa",
                    prompt: Localized.text(
                        "Replace the Earth in the window with Saturn and its rings, its golden light on the cat's face. Keep the "
                            + "cat, its suit and everything else as it is.")))
        ]
    }

    public var example: ImageGenBrief.Example {
        ImageGenBrief.Example(id: id, title: title, detail: "", prompt: prompt, aspect: aspect)
    }
}

/// One thing to ask of a picture that is there already, whole and ready to send: the quickest way to find out
/// that a picture can be talked to.
public struct FirstPictureChange: Sendable, Equatable {
    public let title: String
    public let symbol: String
    public let prompt: String

    /// For a picture of somebody's own, whatever is in it.
    static var general: FirstPictureChange {
        FirstPictureChange(
            title: Localized.text("Watercolour"), symbol: "paintbrush",
            prompt: Localized.text(
                "Repaint this picture as a soft watercolour on textured paper, with visible washes and brush strokes. Keep "
                    + "what is in it and where everything stands."))
    }

    static func of(_ words: String) -> FirstPictureChange {
        FirstPictureIdea.all.first { $0.prompt == words }?.change ?? general
    }
}

/// What was asked for while the machine was being set up: one of the ideas, or words of the person's own. Either
/// is painted the moment the machine is there. Words that only happen to be in the box wait for their own press.
public enum FirstPictureAsk: Sendable, Equatable {
    case idea(FirstPictureIdea)
    case own(String)

    public var words: String {
        switch self {
        case .idea(let idea): return idea.prompt
        case .own(let words): return words
        }
    }

    public var idea: FirstPictureIdea? {
        if case .idea(let idea) = self { return idea }
        return nil
    }

    /// The person's own words, for the line they were written in.
    public var own: String? {
        if case .own(let words) = self { return words }
        return nil
    }

    /// What stands asked for, `draft` being what is in the box now.
    public static func standing(in draft: String) -> FirstPictureAsk? {
        if let idea = FirstPictureIdea.all.first(where: { $0.prompt == draft }) { return .idea(idea) }
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !words.isEmpty && words == FirstPictureSteps.ownWords ? .own(words) : nil
    }

    /// Reads a line somebody wrote: nil for an empty one, which asks for nothing.
    public static func reading(_ line: String) -> FirstPictureAsk? {
        let words = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : .own(words)
    }
}
