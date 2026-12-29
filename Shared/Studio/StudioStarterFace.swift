import TailscodeCore

extension ImageGenBrief.Example {
    /// The mark a worked example wears on the card that offers it.
    var symbol: String {
        switch id {
        case "menu": return "textformat"
        case "portrait": return "scope"
        case "diagram": return "square.grid.3x3"
        case "cutout": return "scissors"
        default: return FirstPictureIdea.all.first { $0.id == id }?.symbol ?? "photo"
        }
    }
}
