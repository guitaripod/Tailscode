import Foundation
import SetupKit

extension FirstPicture {
    /// A face by its name, made by the same readings a real machine goes through, for a screen that is
    /// photographed or checked with no machine to ask: `looking`, `offer`, `choices`, `begun`, `working`,
    /// `starting`, `trouble`, `update`, `room`, `driver`, `impossible`, `nobody` or `ready`.
    public static func staged(_ name: String) -> FirstPicture? {
        switch name {
        case "looking": return .looking
        case "offer": return offer(on: "studio-pc")
        case "choices":
            var face = offer(on: "studio-pc")
            face.choices = [
                Choice(id: "a", name: "studio-pc", card: "RTX 5090", chosen: true),
                Choice(id: "b", name: "attic", card: "RTX 4070", chosen: false)
            ]
            return face
        case "begun": return begun(on: "studio-pc")
        case "driver":
            return FirstPicture(
                phase: .impossible, title: FirstPictureWords.impossibleTitle("driver", "studio-pc"),
                body: FirstPictureWords.impossible("driver", name: "studio-pc", memoryMB: nil, system: "ubuntu", locale: .current),
                button: Button(title: FirstPictureWords.lookAgain, act: .lookAgain))
        case "working": return working(share: 0.46, step: "download", eta: 252)
        case "starting": return working(share: 0.98, step: "start", eta: nil)
        case "trouble":
            var job = SetupJob(id: "staged", fix: PictureOffer.checkID, state: .failed, failure: "network")
            job.fraction = 0.46
            return stopped(job, on: "studio-pc")
        case "update":
            var face = trouble(FirstPictureWords.old("studio-pc"), FirstPictureWords.oldAdvice("studio-pc"))
            face.button = Button(title: Localized.text("Update %@", "studio-pc"), act: .openServer("staged"))
            return face
        case "room":
            return trouble(
                Localized.text("%@ is short of room", "studio-pc"), FirstPictureWords.room(freeMB: 9_000, needMB: 34_000))
        case "impossible":
            var face = FirstPicture(
                phase: .impossible, title: FirstPictureWords.impossibleTitle("system", "macbook"),
                body: FirstPictureWords.impossible("system", name: "macbook", memoryMB: nil, locale: .current))
            face.button = Button(title: FirstPictureWords.lookAgain, act: .lookAgain)
            face.obstacle = FirstPictureWords.obstacle("system", "macbook")
            return face
        case "nobody": return reading(nil, among: [], snapshot: nil)
        case "ready": return FirstPicture(phase: .ready, title: FirstPictureWords.ready, body: FirstPictureWords.readyBody)
        default: return nil
        }
    }

    private static func offer(on name: String) -> FirstPicture {
        FirstPicture(
            phase: .offer, title: FirstPictureWords.title, body: Localized.text("Describe a picture and %@ paints it.", name),
            facts: [
                Fact(symbol: "desktopcomputer", words: "\(name) · RTX 5090"),
                Fact(symbol: "arrow.down.circle", words: FirstPictureWords.download(24_843_091_112)),
                Fact(symbol: "lock", words: FirstPictureWords.network)
            ],
            button: Button(title: Localized.text("Set Up"), act: .setUp), note: FirstPictureWords.contents)
    }

    private static func working(share: Double, step: String, eta: TimeInterval?) -> FirstPicture {
        let whole: Int64 = 24_843_091_112
        var job = SetupJob(id: "staged", fix: PictureOffer.checkID, state: .running, step: step)
        job.bytesTotal = whole
        job.bytesDone = Int64(Double(whole) * share)
        job.fraction = share
        return working(job, on: "studio-pc", eta: eta, locale: .current)
    }
}
