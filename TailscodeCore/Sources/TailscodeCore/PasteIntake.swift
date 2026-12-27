import Foundation

/// A picture on the clipboard, in the format it was copied in, and the name it came with when it
/// came with one.
public struct ClipboardImage: Sendable, Equatable {
    public var data: Data
    public var mime: String
    public var name: String?

    public init(data: Data, mime: String = "image/png", name: String? = nil) {
        self.data = data
        self.mime = mime
        self.name = name
    }

    /// The extension a file of these bytes is written under.
    public var fileExtension: String {
        switch mime {
        case "image/jpeg": return "jpg"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/heic": return "heic"
        case "image/heif": return "heif"
        default: return "png"
        }
    }
}

/// What the clipboard is holding, as the platform found it. Every desktop and the phone report the
/// same three things in the same order of preference, so what a paste *means* is decided once here
/// rather than three times in three toolkits. A phone copies several pictures at once from Photos,
/// so the pictures are a list; a desktop's screenshot is one.
public struct ClipboardOffer: Sendable {
    public var paths: [String]
    public var images: [ClipboardImage]
    public var text: String?

    public init(
        paths: [String] = [], image: Data? = nil, imageMime: String = "image/png",
        text: String? = nil
    ) {
        self.paths = paths
        self.images = image.map { [ClipboardImage(data: $0, mime: imageMime)] } ?? []
        self.text = text
    }

    public init(paths: [String] = [], images: [ClipboardImage], text: String? = nil) {
        self.paths = paths
        self.images = images
        self.text = text
    }

    /// The first picture's bytes; setting it replaces every picture with this one.
    public var image: Data? {
        get { images.first?.data }
        set { images = newValue.map { [ClipboardImage(data: $0, mime: imageMime)] } ?? [] }
    }

    public var imageMime: String {
        get { images.first?.mime ?? "image/png" }
        set {
            guard !images.isEmpty else { return }
            images[0].mime = newValue
        }
    }

    public var isEmpty: Bool {
        paths.isEmpty && images.isEmpty && (text ?? "").isEmpty
    }
}

/// What one paste turns into.
public struct PastePlan: Sendable {
    /// Chips to add, in the order they were on the clipboard.
    public let attachments: [PendingAttachment]
    /// Words to insert at the caret. Nil when the paste was not words.
    public let text: String?
    /// Words too long for the box, kept beside it as one block that opens to be read and rides out
    /// as words. Nil unless the composer asked for folding.
    public let fold: FoldedPaste?
    /// What could not be taken, said out loud. A paste that silently dropped half of what was on
    /// the clipboard is worse than one that refused it.
    public let notices: [String]
    /// How many things this plan named, so the next paste in the same composer does not reuse a
    /// filename.
    public let named: Int

    public init(
        attachments: [PendingAttachment], text: String?, fold: FoldedPaste? = nil,
        notices: [String], named: Int
    ) {
        self.attachments = attachments
        self.text = text
        self.fold = fold
        self.notices = notices
        self.named = named
    }

    public var isEmpty: Bool { attachments.isEmpty && (text ?? "").isEmpty && fold == nil }
}

/// A paste is an attach as much as it is a paste.
///
/// What is on the clipboard is almost never ambiguous — a file manager offers paths, a screenshot
/// tool offers pixels, everything else offers words — so the composer takes whichever it is rather
/// than making a person save a picture to disk and pick it back up through a file chooser. Only
/// words go in as words, and even then a paste the size of a document is the document it already
/// is: it becomes a file, because thousands of lines wedged into a prompt box is a thing nobody can
/// read, edit or take back out. Between the two, a paste longer than a person reads in a prompt box
/// folds (`PasteFold`) where the box can show a fold: it stays words, and the box stays small.
public enum PasteIntake {
    /// Past this a paste has stopped being a sentence. Deliberately far above anything a person
    /// types or quotes by hand — a stack trace, a diff, a page of log all still land as words,
    /// because turning ordinary pasted text into an attachment would be a surprise every time.
    public static let inlineCharacterLimit = 20_000
    public static let inlineLineLimit = 400

    /// - Parameter folding: whether the composer asking keeps a long paste as a fold beside the
    ///   box. One that cannot show a fold gets the words, as it always did.
    public static func plan(
        for offer: ClipboardOffer, abilities: ModelAbilities, alreadyNamed: Int = 0,
        folding: Bool = false
    ) -> PastePlan {
        var attachments: [PendingAttachment] = []
        var notices: [String] = []
        var named = alreadyNamed

        if !offer.paths.isEmpty {
            guard abilities.attachments else {
                return PastePlan(
                    attachments: [], text: nil,
                    notices: [Localized.text("This model can't be handed files.")], named: named)
            }
            for path in offer.paths {
                switch AttachmentIntake.read(path: path, carrying: abilities.uploads) {
                case .success(let attachment):
                    guard abilities.accepts(mime: attachment.mime) else {
                        notices.append(
                            Localized.text("This model can't read %@", attachment.name))
                        continue
                    }
                    attachments.append(attachment)
                case .failure(let refusal):
                    notices.append(refusal.message)
                }
            }
            return PastePlan(
                attachments: attachments, text: nil, notices: notices, named: named)
        }

        if !offer.images.isEmpty {
            guard abilities.vision else {
                return PastePlan(
                    attachments: [], text: nil,
                    notices: [Localized.text("This model can't read pictures.")], named: named)
            }
            for image in offer.images {
                guard image.data.count <= AttachmentIntake.byteCap else {
                    notices.append(
                        Localized.text(
                            "That picture is %@ — the cap is 8 MB",
                            AttachmentIntake.sizeText(image.data.count)))
                    continue
                }
                named += 1
                attachments.append(
                    PendingAttachment(
                        name: pictureName(image, ordinal: named), mime: image.mime,
                        data: image.data))
            }
            return PastePlan(attachments: attachments, text: nil, notices: notices, named: named)
        }

        guard let text = offer.text, !text.isEmpty else {
            return PastePlan(attachments: [], text: nil, notices: [], named: named)
        }
        let lines = PasteFold.lineCount(text)
        let overlong = text.count > inlineCharacterLimit || lines > inlineLineLimit
        guard overlong, abilities.attachments else {
            guard folding, PasteFold.folds(text) else {
                return PastePlan(attachments: [], text: text, notices: [], named: named)
            }
            return PastePlan(
                attachments: [], text: nil, fold: FoldedPaste(text: text), notices: [],
                named: named)
        }
        named += 1
        let name = "pasted-\(named).txt"
        return PastePlan(
            attachments: [
                PendingAttachment(name: name, mime: "text/plain", data: Data(text.utf8))
            ], text: nil,
            notices: [
                Localized.text(
                    "%@ lines came in as %@ rather than into the box", "\(lines)", name)
            ], named: named)
    }

    /// A picture keeps the name it was copied under, given the extension its bytes call for, and
    /// one that came without a name is numbered so two pastes never collide.
    private static func pictureName(_ image: ClipboardImage, ordinal: Int) -> String {
        let ext = image.fileExtension
        guard let given = image.name?.trimmingCharacters(in: .whitespacesAndNewlines),
            !given.isEmpty
        else { return "pasted-\(ordinal).\(ext)" }
        let stem = given.lastIndex(of: ".").map { String(given[..<$0]) } ?? given
        return "\(stem.isEmpty ? "pasted-\(ordinal)" : stem).\(ext)"
    }
}
