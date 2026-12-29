import AppKit
import TailscodeCore

/// Everything there is to choose about the Colosseum, on the page about how the app looks: Core's own list, the one
/// the Colosseum's Style shows. An open world follows a choice at once.
extension PreferencesWindow {
    func addColosseum(to column: NSStackView) {
        column.addArrangedSubview(MacDialogs.sectionHeader(ColosseumRoom.board.title))
        for setting in ColosseumSetting.allCases { column.addArrangedSubview(colosseumRow(setting)) }
    }

    private func colosseumRow(_ setting: ColosseumSetting) -> NSView {
        let chosen = setting.chosen(in: ColosseumStyleStore.current), control: NSControl
        if setting.choices.isEmpty {
            control = SettingsRow.toggle(setting.title, isOn: chosen == 1, target: self, action: #selector(colosseumChanged))
        } else {
            let popUp = NSPopUpButton()
            popUp.addItems(withTitles: setting.choices)
            popUp.selectItem(at: chosen)
            popUp.target = self
            popUp.action = #selector(colosseumChanged)
            popUp.setAccessibilityLabel(setting.title)
            popUp.widthAnchor.constraint(lessThanOrEqualToConstant: SettingsRow.widestPopUp).isActive = true
            control = popUp
        }
        control.tag = ColosseumSetting.allCases.firstIndex(of: setting) ?? 0
        control.setAccessibilityIdentifier("settings.colosseum." + setting.id)
        return SettingsRow.make(title: setting.title, detail: setting.note, trailing: [control])
    }

    @objc private func colosseumChanged(_ sender: NSControl) {
        guard ColosseumSetting.allCases.indices.contains(sender.tag) else { return }
        let index = (sender as? NSPopUpButton)?.indexOfSelectedItem ?? ((sender as? NSSwitch)?.state == .on ? 1 : 0)
        ColosseumStyleStore.save(ColosseumSetting.allCases[sender.tag].choosing(index, in: ColosseumStyleStore.current))
    }
}
