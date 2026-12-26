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

    public static var all: [FirstPictureIdea] {
        [
            FirstPictureIdea(
                id: "fox", title: Localized.text("A fox in the snow"), symbol: "pawprint",
                prompt: Localized.text(
                    "A close wildlife photograph of a red fox sitting in fresh snow at the edge of a pine forest, "
                        + "looking straight into the camera. Snowflakes rest on its thick orange fur. Low golden sun from "
                        + "the left lights its face, and the dark trees behind it are softly out of focus."),
                aspect: .square),
            FirstPictureIdea(
                id: "city", title: Localized.text("A city in the rain"), symbol: "cloud.rain",
                prompt: Localized.text(
                    "A cinematic night photograph of a narrow city street after heavy rain. Red, blue and gold neon signs "
                        + "are mirrored in the wet asphalt. One person with a clear umbrella walks away down the middle of "
                        + "the street, and warm steam rises from a small food stall on the right."),
                aspect: .portrait),
            FirstPictureIdea(
                id: "house", title: Localized.text("A house by the sea"), symbol: "house",
                prompt: Localized.text(
                    "A small white house with a blue door on a grassy cliff above a calm turquoise sea, painted in soft "
                        + "gouache with visible brush strokes. Yellow wild flowers grow in the foreground, a wooden gate "
                        + "stands open, and large summer clouds are lit by late afternoon sun."),
                aspect: .landscape),
            FirstPictureIdea(
                id: "astronaut", title: Localized.text("A cat in space"), symbol: "sparkles",
                prompt: Localized.text(
                    "A fluffy grey cat in a white astronaut suit floats inside a space station beside a large round "
                        + "window, its paw on the glass. The blue Earth fills the window and lights the cat's face. "
                        + "Detailed, playful, like a still from an animated film."),
                aspect: .square)
        ]
    }

    /// The idea waiting in the box just as it was picked. Picking one is asking for it, so it is painted
    /// the moment the machine is there; words somebody wrote or changed wait for their own press.
    public static func asked(in draft: String) -> FirstPictureIdea? { all.first { $0.prompt == draft } }

    public var example: ImageGenBrief.Example {
        ImageGenBrief.Example(id: id, title: title, detail: "", prompt: prompt, aspect: aspect)
    }
}
