import Foundation
import TailscodeCore

/// The speech model this app used before every client shared one engine: 660 MB, English only. Somebody who fetched
/// it had said yes to a speech model on this computer, so the new pack, a twentieth of the size, is fetched without
/// asking again, and the old folder goes once the new one is here. Only an app that stands does this: the program is
/// also run for an answer such as its version, and leaves at once.
enum FormerSpeechModel {
    private static let folder = "tailscode/dictation/nemotron-0.6b-160ms-int8-sherpa-2.0.1"

    static func retire() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let former = base?.appendingPathComponent(folder, isDirectory: true),
            FileManager.default.fileExists(atPath: former.path),
            let pack = SpeechPack.chosen(DictationPreferences.language)?.pack
        else { return }
        let store = SpeechPackStore.shared
        store.watch { changed, state in
            guard changed == pack.id, state == .installed else { return }
            try? FileManager.default.removeItem(at: former)
        }
        store.install(pack, quietly: true)
    }
}
