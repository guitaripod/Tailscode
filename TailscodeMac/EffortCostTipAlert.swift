import AppKit
import TailscodeCore

/// The one-time word that a level just chosen costs clearly more, as a sheet on the window that
/// holds the control, with the system's own "don't show again" box.
@MainActor
enum EffortCostTipAlert {
    static func offer(model: String?, from old: String?, to new: String?, in window: NSWindow?) {
        guard let window, window.attachedSheet == nil,
            let notice = EffortCostTip.notice(model: model, from: old, to: new)
        else { return }
        let alert = NSAlert()
        alert.messageText = notice.title
        alert.informativeText = notice.message
        alert.addButton(withTitle: EffortCostTip.Notice.keep)
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = EffortCostTip.Notice.silence
        alert.beginSheetModal(for: window) { _ in
            if alert.suppressionButton?.state == .on { EffortCostTip.silence() }
        }
    }
}
