import ActivityKit
import AppIntents
import Foundation
#if !CORE_BY_PATH
    import TailscodeCore
#endif

/// The Live Activity of the downloads: one card for all that are on their way, from leaving the app
/// until the last of them is here.
struct DownloadActivityAttributes: ActivityAttributes {
    typealias ContentState = DownloadCard
}

/// Where a press on the card leads.
enum DownloadCardLink {
    static let host = "downloads"
    private static let field = "resume"

    static func url(resuming id: String? = nil) -> URL? {
        var link = URLComponents(string: "tailscode://\(host)")
        if let id { link?.queryItems = [URLQueryItem(name: field, value: id)] }
        return link?.url
    }

    static func resuming(in url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == field }?.value
    }
}

/// Pauses a download from the card that shows it. It runs in the app, which the system starts for it when
/// it has to, and never opens it. Going on again does open it: what is asked for from the background
/// comes when the system finds it convenient.
struct PauseDownloadIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause"
    static let isDiscoverable = false

    /// What pausing is, handed over by the app at launch.
    @MainActor static var pause: (@Sendable (String) async -> Void)?

    @Parameter(title: "Download")
    var download: String

    init() {}

    init(download: String) { self.download = download }

    func perform() async throws -> some IntentResult {
        await Self.pause?(download)
        return .result()
    }
}
