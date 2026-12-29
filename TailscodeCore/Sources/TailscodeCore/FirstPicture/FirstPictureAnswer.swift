import Foundation

/// A question somebody has before letting a phone put twenty gigabytes on their computer, and its answer in words
/// for a person who has never run a model.
public struct FirstPictureAnswer: Sendable, Equatable {
    public let question: String
    public let answer: String

    public static func all(for reader: FirstPicture.Reader) -> [FirstPictureAnswer] {
        [
            FirstPictureAnswer(
                question: Localized.text("What is a model?"),
                answer: Localized.text(
                    "One large file that turns words into a picture. It runs on your own graphics card, so no company "
                        + "sees what you ask for or counts how often.")),
            FirstPictureAnswer(
                question: Localized.text("What is put on the computer?"),
                answer: Localized.text(
                    "ComfyUI, a free program that runs the model, the model itself and a Python for the two. It all goes in "
                        + "one folder and needs no password. A small service starts it with the computer.")),
            FirstPictureAnswer(
                question: Localized.text("Will it slow the computer down?"),
                answer: Localized.text(
                    "Setting up gives way to other programs. While a picture is painted the graphics card is busy, so a "
                        + "game will stutter. Ten minutes after the last one the card's memory is free again.")),
            FirstPictureAnswer(question: Localized.text("What does it cost?"), answer: cost(reader.price)),
            FirstPictureAnswer(
                question: Localized.text("What may I use the pictures for?"),
                answer: Localized.text(
                    "Anything personal, and research. The model's licence does not cover pictures for a product or a business.")),
            FirstPictureAnswer(
                question: Localized.text("How do I take it away again?"),
                answer: Localized.text(
                    "Ask an agent on that computer to remove the tailscode-pictures service and the folder "
                        + "~/.tailscode-server/picture-maker. The pictures are in that folder too, so save the ones you like first."))
        ]
    }

    private static func cost(_ price: FirstPicture.Reader.Price) -> String {
        switch price {
        case .free: return Localized.text("Nothing but the power your computer uses, however many pictures you make.")
        case .week:
            return Localized.text(
                "Setting up is free, and so are pictures during the seven days of your Pro week. After that making "
                    + "them is part of Tailscode Pro. The computer never charges for a picture.")
        case .pro:
            return Localized.text(
                "Setting up is free. Making pictures from this app is part of Tailscode Pro, however many you make.")
        }
    }
}
