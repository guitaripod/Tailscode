import CAdw
import CGtkShim
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// This computer's own chats where its servers are managed: the switch that shows them, and while they
/// are on show, setting the computer up to answer them and choosing their folder again.
///
/// A computer where Claude Code was never used has no such section, and neither has one whose server
/// lists the same chats already.
final class LocalChatsSection: @unchecked Sendable {
    let group = adw_preferences_group_new()!
    private let reading = LinuxLocalChats.reading
    private var watch: NSObjectProtocol?
    private lazy var toggle = SettingsRows.switchRow(
        title: reading.switchTitle, subtitle: nil, value: LinuxLocalChats.current != nil
    ) { [weak self] isOn in self?.flipped(isOn) }
    private lazy var setUp = SettingsRows.buttonRow(
        reading.answerTitle, label: reading.setUpToAnswer
    ) { [weak self] in LocalAnswerDesk.shared.ask(.nothing, over: self?.window) }
    private lazy var choose = SettingsRows.buttonRow(reading.goneDetail, label: reading.chooseFolder) {
        [weak self] in self?.show()
    }

    init() {
        gtk_widget_set_visible(group, 0)
        for row in [toggle, setUp, choose] { adw_preferences_group_add(ptr(group), ptr(row)) }
        watch = NotificationCenter.default.addObserver(
            forName: LocalChatsStore.didChange, object: nil, queue: nil
        ) { [weak self] _ in Gtk.onMain { [weak self] in self?.refresh() } }
    }

    deinit { watch.map(NotificationCenter.default.removeObserver) }

    private var window: Gtk.WeakWidget? {
        gtk_widget_get_root(group).map { Gtk.WeakWidget(ptr(UnsafeMutableRawPointer($0))) }
    }

    func refresh() {
        Task { [weak self] in
            let servers = await ServerDirectory.shared.servers()
            let isLost = await ServerDirectory.shared.hasLostLocalChats
            let isServed = await LocalChats.isServed(by: servers)
            Gtk.onMain { [weak self] in self?.draw(isServed: isServed, isLost: isLost) }
        }
    }

    private func draw(isServed: Bool, isLost: Bool) {
        let isShown = LinuxLocalChats.current != nil
        gtk_widget_set_visible(group, isShown || LinuxLocalChats.isKept && !isServed ? 1 : 0)
        adw_action_row_set_subtitle(
            ptr(toggle), isShown ? reading.machineDetail : reading.offerDetail(count: nil))
        adw_switch_row_set_active(op(toggle), isShown ? 1 : 0)
        gtk_widget_set_visible(setUp, isShown ? 1 : 0)
        gtk_widget_set_visible(choose, isShown && isLost ? 1 : 0)
    }

    private func flipped(_ isOn: Bool) {
        guard isOn != (LinuxLocalChats.current != nil) else { return }
        guard isOn else {
            LocalAnswerDesk.shared.window?.stopLocalChats()
            return
        }
        show()
    }

    /// A panel put away with nothing chosen leaves the switch where it was.
    private func show() {
        LocalAnswerDesk.shared.window?.showLocalChats(over: window) { [weak self] in self?.refresh() }
    }
}
