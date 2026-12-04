import CodingAgentKit
import Foundation
import TailscodeCore

/// The one door through which this client changes the party. Core owns the six slots and tells
/// every surface when they move; the settings file is this client's own, so each change is handed
/// to it here and nowhere else, off the frame it was made in.
enum PartyEdits {
    static func rename(_ slot: Int, _ name: String?) {
        ModelParty.rename(slot: slot, to: name)
        SettingsFile.capture()
    }

    static func setEffort(_ slot: Int, _ effort: PresetEffort) {
        ModelParty.setEffort(slot: slot, effort)
        SettingsFile.capture()
    }

    static func swap(_ first: Int, _ second: Int) {
        ModelParty.swap(first, second)
        SettingsFile.capture()
    }

    static func release(_ slot: Int) {
        ModelParty.release(slot: slot)
        SettingsFile.capture()
    }

    /// `home` is the server the model was picked on, which is where the slot runs from then on.
    static func replace(_ slot: Int, with preset: ModelPreset, home: String? = nil) {
        ModelParty.replace(slot: slot, with: preset, home: home)
        SettingsFile.capture()
    }

    @discardableResult
    static func place(_ preset: ModelPreset, home: String? = nil) -> PartyPlacement {
        let placement = ModelParty.place(preset, home: home)
        SettingsFile.capture()
        return placement
    }

    /// Files a slot on one server, or with nil lets it follow where the person uses the model.
    static func setHome(_ slot: Int, _ home: String?) {
        ModelParty.setHome(slot: slot, home)
        SettingsFile.capture()
    }

    static func move(_ slot: Int, to place: Int) {
        ModelParty.move(slot, to: place)
        SettingsFile.capture()
    }

    static func nextLevel(after current: PresetEffort, options: [String]) -> PresetEffort? {
        PartyReading.nextLevel(after: current, options: options)
    }

    /// The preset a pick would be kept as: the pair it came from when it came from one, else the
    /// model at the level this chat holds, carried onto the model's own levels like any pick, or
    /// the server's choice where the model has none to carry onto.
    static func preset(for pick: ModelPick, inputs: PartyInputs) -> ModelPreset? {
        inputs.preset(for: pick)
    }

    static func preset(
        for selection: ModelSelection, profileID: String, inputs: PartyInputs
    ) -> ModelPreset {
        inputs.preset(for: selection, profileID: profileID)
    }
}
