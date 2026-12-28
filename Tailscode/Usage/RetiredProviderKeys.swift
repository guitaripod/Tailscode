import CodingAgentKitApple
import Foundation
import MidgarCore

/// The DeepSeek and Ollama Cloud keys earlier versions kept in the Keychain. The app takes no
/// provider's key any more (`ProviderKeys`), so a key left behind is a secret nobody can see or
/// remove: it goes once, with the readings it fetched.
enum RetiredProviderKeys {
    private static let doneKey = "providerKeys.retired"
    private static let accounts = ["deepseek.apiKey", "ollamaCloud.apiKey"]
    private static let providers = ["DeepSeek", "Ollama Cloud"]

    static func clearOnce() {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return }
        #if targetEnvironment(simulator)
            let keychain = KeychainSecretStore()
        #else
            let keychain = KeychainSecretStore(accessGroup: SharedConnectionStore.appGroup)
        #endif
        do {
            for account in accounts { try keychain.removeValue(for: account) }
        } catch {
            MidgarLog.notice("usage: a retired provider key stayed: \(error)", category: .persistence)
            return
        }
        for provider in providers { UsageWidgetStore.removeProvider(named: provider) }
        UserDefaults.standard.set(true, forKey: doneKey)
    }
}
