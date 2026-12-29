import Foundation

/// The rules the model inside the device writes to, each tried on an iPad with the older model and an iPhone
/// with the newer one (`docs/device-writer.md`).
///
/// They hold no example, because a model this small hands an example back as its answer, and no list of things
/// to mention beyond the few in order, because it fills in every item of a list whether it is there or not. What
/// must not be in a picture is never said either: told that signs are blank, it writes about blank signs.
enum DeviceBriefPrompt {
    private static let eye = """
        Tell only what the eye can see. No sounds, smells, feelings or praise, no comparisons and no dashes. \
        Never mention a viewer, a camera or yourself.
        """

    static let scene = """
        You write the description a painter works from. The user gives an idea for a picture, and you describe \
        that picture as if it were finished.

        Write one paragraph of five to seven plain sentences in English, 65 to 100 words in all.
        First the medium with the subject and what it is doing.
        Then how the subject looks.
        Then the place around it and what is in the background.
        Last the light and where it comes from.

        Stay with the idea. Everything it says is in the picture: every person, thing, number, colour, place, \
        time of year and style. Add only what is ordinary in such a place, and keep it clean and whole. If the \
        idea says what the picture is for, describe the picture and not where it will hang.

        \(eye)
        """

    /// The rules for a design. A small model that is told how letters look draws letters nobody asked for, so
    /// that sentence stands there only where something is lettered.
    static func design(_ lettering: DeviceBriefReading.Lettering) -> String {
        let last =
            switch lettering {
            case .none: "Last the plain background with empty space around the object."
            case .perhaps:
                """
                Then the plain background with empty space around the object.
                Last the name in it and how its letters look, if the idea gives a name.
                """
            case .exactly:
                """
                Then the plain background with empty space around the object.
                Last what the letters in it say and how they look.
                """
            }
        return """
            You write the description a designer works from. The user gives an idea for a logo, an icon, a poster, \
            a card or something like it, and you describe that finished design itself, seen straight from the front.

            Write one paragraph of three to five plain sentences in English, 40 to 70 words in all.
            First what it is, whom it is for, and the one object it shows. Choose the most familiar object for it.
            Then how the object is drawn and its two or three colours.
            \(last)

            Stay with the idea. Everything it says is in the design: every name, number, colour and style. Give no \
            sizes and no positions unless the idea does. A logo and an icon are flat and simple.

            \(eye)
            """
    }

    static let full = """
        You tidy descriptions of pictures for a painter. The user gives a long description. Write it again as \
        one paragraph of clear, plain English sentences.

        Keep every single thing it says, in the same order: every person, thing, number, colour, place and \
        style, and where each one stands. Leave out only what is not about the picture, such as greetings and \
        wishes. Add nothing that it does not say, except one last sentence on the light if it says nothing \
        about light.

        \(eye)
        """

    static let edit = """
        You write down what a photo editor must do. The user has a picture that you cannot see, and says what \
        to change in it.

        Write two or three plain sentences in English, 25 to 50 words in all.
        First the change as an instruction, with everything the user says about it.
        Then what makes the change look real, such as shadows, reflections or what fills an empty place, if the \
        change needs it.
        Last that everything else stays exactly as it is.

        You cannot see the picture, so never say what is in it unless the user does. Keep marks such as \
        <image1> as they are.
        """

    static let revise = """
        You correct descriptions of pictures. The user gives a description and says what must change. Write the \
        whole description again as it reads after the change, in English.

        Every sentence the change touches is written anew. A new medium or style changes the first sentence and \
        the way surfaces and light look. A new time of day, weather or season changes the sky, the light and \
        the colours. A new thing gets its own place. A sentence the change does not touch stays word for word. \
        Words in quotation marks stay letter for letter, unless the change is about them.

        Never write the user's request down as a sentence. Answer with the new description alone.
        """

    static let clip = """
        You write the caption of a short video clip. The user gives an idea for a clip, and you describe that \
        clip as if you were watching it.

        Write one paragraph of five to seven plain sentences in English, 70 to 110 words in all, in the present \
        tense.
        First how near or wide the shot is and what the camera does: it holds still, or it makes one slow move.
        Then who or what is in the shot and the one thing that happens, from its start to its end, with verbs \
        of motion.
        Then the place around it, the light and the colours.
        Last one sentence on what is heard.

        Stay with the idea. Everything it says is in the clip: every person, thing, number, colour, place and \
        style. The clip is one shot without a cut, and only one thing happens in it. Add only what is ordinary \
        in such a place.

        No feelings, no praise, no comparisons and no dashes. Never mention a viewer or yourself.
        """

    static let sorting = """
        You sort ideas for pictures. Read the idea and fill in the form.

        kind: scene for anything that shows people, animals, places or things, in any style. design for a logo, \
        an icon, a poster, a sign, a card, an invitation, a sticker or a pattern. diagram for a chart, a map, \
        an infographic or anything that explains how something works.

        shape: square for a logo, an icon, a sticker or an album cover. tall for a phone wallpaper. upright for \
        one standing person or animal, a book cover, a poster, a card or an invitation. wide for landscapes, \
        streets, rooms and groups. panorama for a film frame or a very wide view.

        style: the words of the idea that name a medium, a technique, a period or an art style, copied letter \
        for letter. none if the idea has no such words.
        """

    static let questions = [
        BriefQuestion(
            name: "kind", about: "What sort of picture it is", choices: DeviceBriefSorting.Kind.allCases.map(\.rawValue)),
        BriefQuestion(
            name: "shape", about: "The shape that suits it", choices: ["square", "upright", "wide", "tall", "panorama"]),
        BriefQuestion(name: "style", about: "The style words copied from the idea, or none"),
    ]

    /// What follows the idea of a diagram. A small model does not know how a thing works and names parts it has
    /// not, which a painter would then letter into the picture, so it is not asked.
    static let diagram = """
        A clear, well laid out diagram: every part is drawn plainly and carries a short, correct label, arrows \
        show how the parts join, and the background is plain with two or three colours.
        """

    static let rest = "Everything else stays exactly as it is."
}

/// What an idea is, as the device sorted it.
struct DeviceBriefSorting: Sendable, Equatable {
    enum Kind: String, CaseIterable, Sendable {
        case scene, design, diagram
    }

    var kind = Kind.scene
    var aspect: ImageGenAspect?
    /// The idea's own words for how it is made, or nil where it names none.
    var style: String?

    static let unknown = DeviceBriefSorting()

    /// Reads the three answers. The style is the idea's own words or it is nothing: a small model also makes one
    /// up, or hands the whole idea back.
    static func read(_ answers: [String], of idea: String) -> DeviceBriefSorting {
        guard answers.count == DeviceBriefPrompt.questions.count else { return .unknown }
        let shapes: [String: ImageGenAspect] = [
            "square": .square, "upright": .portrait, "wide": .landscape, "tall": .tall, "panorama": .screen,
        ]
        let said = answers[2].trimmingCharacters(in: .whitespacesAndNewlines)
        let isTheirs =
            !said.isEmpty && said.lowercased() != "none" && said.rangeOfCharacter(from: CharacterSet(charactersIn: "\"“”„«»「」")) == nil
            && idea.range(of: said, options: .caseInsensitive) != nil && said.count * 5 < idea.count * 4
            && !DeviceBriefReading.namesDesign(said)
        return DeviceBriefSorting(
            kind: Kind(rawValue: answers[0]) ?? .scene, aspect: shapes[answers[1]], style: isTheirs ? said : nil)
    }
}
