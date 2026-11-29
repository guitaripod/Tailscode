import AppIntents
import Foundation
import UniformTypeIdentifiers

/// Files handed to Tailscode by a Shortcut — a screenshot, a recording, whatever a Shortcut
/// gathered — with words to go beside them. The app opens on the sheet that asks where they go,
/// and nothing is sent until the person sends it.
struct StartChatWithFilesIntent: AppIntent {
    static let title: LocalizedStringResource = "Send Files to Tailscode"
    static let description = IntentDescription(
        "Hand files to Tailscode and choose the chat, folder or machine they go to.")
    static let openAppWhenRun = true

    @Parameter(title: "Files", supportedContentTypes: [.data])
    var files: [IntentFile]

    @Parameter(title: "Words")
    var words: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Send \(\.$files) to Tailscode") {
            \.$words
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let handed = files.map { file in
            (name: file.filename, data: file.data)
        }
        guard let handoff = HandoffIntake.take(files: handed, words: words) else {
            throw $files.needsValueError(IntentDialog("Which files should Tailscode take?"))
        }
        PendingRoute.deliver(handoff: handoff)
        return .result()
    }
}
