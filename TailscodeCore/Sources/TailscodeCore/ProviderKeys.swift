import Foundation

/// Whether this copy takes a key bought from an AI provider: a balance to read, an agent to open, a
/// brain to rent. A copy from the App Store never does (App Review 3.1.1, 2026-12-28: a key that
/// unlocks something paid has to be sold through In-App Purchase), so there the computer that runs
/// the agent is where its key is set, and the app only says that the agent needs setup.
public enum ProviderKeys {
    public static let areTaken: Bool = {
        #if os(iOS)
            false
        #elseif os(macOS)
            ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil
        #else
            true
        #endif
    }()
}
