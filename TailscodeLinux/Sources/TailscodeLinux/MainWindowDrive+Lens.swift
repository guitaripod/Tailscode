import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension MainWindow {
    /// The `lens` drive verb: `panel` opens the filter panel, `close` shuts it, `n`, `w`, `u`, `0`
    /// and `1` to `6` are the panel's own keys, `words:…` types into the search entry,
    /// `machine:…` and `project:…` hold the list to a place, and `save:…` keeps the list as a view.
    func driveLens(_ argument: String) {
        let (verb, rest) = argument.split(separator: ":", maxSplits: 1).map(String.init).splitFirst()
        switch verb {
        case "panel":
            if let filterButton { gtk_menu_button_popup(op(filterButton)) }
        case "close":
            closeFilterPanelForDrive()
        case "window":
            let (dialog, content) = Dialogs.window(title: Localized.text("Filter"), parent: window, width: 360)
            gtk_box_append(ptr(content), filterPanelBody(currentFilterPanelReading()))
            gtk_window_present(ptr(dialog))
        case "words":
            gtk_editable_set_text(op(searchEntry), rest)
            applyFilterFromEntry()
        case "model":
            setLens(listLens.toggling(model: rest))
        case "effort":
            setLens(listLens.toggling(effort: rest))
        case "machine":
            setLens(listLens.placed(.machine(profileID: rest)))
        case "project":
            guard let entry = entries.first(where: { $0.session.directory.map { URL(fileURLWithPath: $0).lastPathComponent } == rest })
            else { break }
            setLens(listLens.placed(.project(ProjectScope(of: entry))))
        case "save":
            ChatListSettingsStore.saveView(name: rest, lens: listLens, scopeTitle: listScope.title(serverName: serverName))
            refreshFilterButton()
        default:
            for scalar in verb.unicodeScalars {
                _ = filterPanelKeyForDrive(scalar.value)
            }
        }
        let label = filterButton.flatMap { gtk_menu_button_get_label(op($0)) }.map { String(cString: $0) } ?? ""
        FileHandle.standardOutput.write(
            Data("LENS \(argument) button=\(label) status=\(filterStatusReading ?? "-") visible=\(visible.count)\n".utf8))
    }
}

private extension Array where Element == String {
    func splitFirst() -> (String, String) { (first ?? "", count > 1 ? self[1] : "") }
}
