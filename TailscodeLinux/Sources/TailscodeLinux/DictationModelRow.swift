import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The speech model's row in Settings, for the language chosen above it: what is on disk and the one thing to do about it — download
/// it, follow it while it downloads, or take it off this machine — kept current while the page is
/// open.
final class DictationModelRow: @unchecked Sendable {
    let widget = adw_action_row_new()!
    private let button = gtk_button_new()!
    private var watch: UUID?
    private var languageWatch: (any NSObjectProtocol)?

    init() {
        adw_preferences_row_set_title(ptr(widget), DictationModelReading.modelLabel)
        Gtk.addClass(button, "flat")
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        adw_action_row_add_suffix(ptr(widget), button)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.press() }
        }
        watch = SpeechPackStore.shared.watch { [weak self] _, _ in Gtk.onMain { [weak self] in self?.show() } }
        languageWatch = NotificationCenter.default.addObserver(
            forName: DictationPreferences.didChange, object: nil, queue: nil
        ) { [weak self] _ in Gtk.onMain { [weak self] in self?.show() } }
        show()
    }

    deinit {
        if let watch { SpeechPackStore.shared.unwatch(watch) }
        if let languageWatch { NotificationCenter.default.removeObserver(languageWatch) }
    }

    private var pack: SpeechPack? { SpeechPack.chosen(DictationPreferences.language)?.pack }

    private func show() {
        guard let pack else { return }
        let subtitle: String
        let action: String
        switch SpeechPackStore.shared.state(of: pack) {
        case .installed:
            subtitle = "\(name(of: pack)) · \(DictationModelReading.onDisk) \(DictationReading.bytes(SpeechPackStore.shared.bytesOnDisk(of: pack)))"
            action = DictationModelReading.remove
        case .installing(let download):
            subtitle = DictationModelReading.progress(done: download.done, total: download.total)
            action = DictationModelReading.cancel
        case .absent:
            subtitle = "\(name(of: pack)) · \(DictationReading.bytes(pack.bytes)) · \(SpeechPack.license)"
            action = DictationModelReading.download
        case .failed:
            subtitle = DictationModelReading.failed
            action = DictationReading.tryAgain
        }
        adw_action_row_set_subtitle(ptr(widget), subtitle)
        gtk_button_set_label(ptr(button), action)
    }

    private func press() {
        guard let pack else { return }
        let store = SpeechPackStore.shared
        switch store.state(of: pack) {
        case .installed: store.remove(pack)
        case .installing: store.cancel(pack)
        case .absent, .failed: store.install(pack)
        }
    }

    private func name(of pack: SpeechPack) -> String { "\(SpeechPack.modelName) · \(pack.languageNames)" }
}
