import Foundation

/// Why a render broke, in words somebody can act on.
///
/// ComfyUI hands over the exception as it was raised, with tips about its own editor hung under it, and
/// neither names anything the person who asked has in front of them. The three endings that are about the
/// machine rather than about the picture are said plainly. Anything else keeps the machine's own words, cut
/// to their first line, because only the machine knows what happened.
enum RenderTrouble {
    /// `failure` is the body of an `execution_error`, live or read back from the history.
    static func words(_ failure: [String: Any]) -> String {
        let message = failure["exception_message"] as? String
        let kind = failure["exception_type"] as? String
        let raised = [message, kind].compactMap { $0?.lowercased() }.joined(separator: " ")
        if raised.contains("out of memory") || raised.contains("outofmemory") {
            return Localized.text(
                "The graphics card ran out of memory. Close what else is using it, or pick a smaller size.")
        }
        if raised.contains("no space left on device") {
            return Localized.text("The machine's disk is full. Make room on it, then try again.")
        }
        if raised.contains("safetensorerror") {
            return Localized.text(
                "A model file on the machine is damaged or only partly downloaded. Download it again.")
        }
        guard let line = firstLine(of: message) ?? firstLine(of: kind) else {
            return Localized.text("The render failed and said nothing about why")
        }
        let node = failure["node_type"] as? String ?? failure["node_id"] as? String ?? ""
        return node.isEmpty ? line : Localized.text("%@ failed: %@", node, line)
    }

    private static func firstLine(of text: String?) -> String? {
        text?.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
    }
}
