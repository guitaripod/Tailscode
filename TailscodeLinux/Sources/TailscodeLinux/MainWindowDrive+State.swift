import CGtkShim
import Foundation
import TailscodeCore

extension MainWindow {
    /// The `state` drive verb: where the active pane's transcript stands and how much of it is drawn.
    func reportState() {
        let pane = activePane
        let adjustment = pane.transcriptScroller.flatMap {
            gtk_scrolled_window_get_vadjustment(op($0))
        }
        let value = adjustment.map { gtk_adjustment_get_value($0) } ?? -1
        let upper = adjustment.map {
            gtk_adjustment_get_upper($0) - gtk_adjustment_get_page_size($0)
        } ?? -1
        FileHandle.standardOutput.write(
            Data(
                "STATE follows=\(pane.followsBottom) rows=\(pane.renderedRows.count)/\(pane.lastFullRows.count) value=\(Int(value)) bottom=\(Int(upper))\n"
                .utf8))
    }
}
