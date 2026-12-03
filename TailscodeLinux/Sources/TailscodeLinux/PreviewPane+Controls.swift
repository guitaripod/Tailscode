import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension PreviewPane {
    func refreshTouch() {
        guard !isParked, !isShutDown else { return }
        let surface = touchSurface
        if keysOn && !surface.keysSurvive { setKeys(false) }
        guard surface != shownSurface else { return }
        shownSurface = surface
        gtk_widget_set_visible(touchGroup, surface.showsChips ? 1 : 0)
        lenses?.setTouchChips(shown: surface.showsChips)
        gtk_widget_set_visible(deviceGroup, surface.showsChips ? 1 : 0)
        gtk_widget_set_visible(extraGroup, surface.showsChips ? 1 : 0)
        let isDuo = slot.state.session?.device.deviceType.localizedCaseInsensitiveContains("duo") == true
        gtk_widget_set_visible(poseRow, surface.showsChips && isDuo ? 1 : 0)
        gtk_widget_set_visible(crease, isDuo && slot.state.phase == .live ? 1 : 0)
        for chip in [
            homeChip, lockChip, rotateChip, switcherChip, volumeUpChip, volumeDownChip, siriChip, sideChip,
            poseChip,
        ] {
            gtk_widget_set_sensitive(chip, surface.homeEnabled ? 1 : 0)
        }
        touchLayer.setOperating(surface.pointerOperates)
        paintTouchChips()
    }

    func letGoOfTouch() {
        touchLayer.suspend()
        shownSurface = nil
        setKeys(false)
    }

    func toggleTouch() {
        touchOn.toggle()
        PreviewTouchPreference.set(touchOn)
        refreshTouch()
        paintTouchChips()
    }

    func pressHome() {
        pressButton("home")
    }

    func pressLock() {
        guard touchSurface.homeEnabled, let runner else { return }
        Task { try? await runner.sendTouch(.button("lock")) }
    }

    func turn() {
        guard touchSurface.homeEnabled, let runner else { return }
        let values = ["portrait", "landscapeLeft", "portraitUpsideDown", "landscapeRight"]
        rotateStep = (rotateStep + 1) % values.count
        runner.setOrientation(values[rotateStep])
    }

    func pressButton(_ button: String) {
        guard touchSurface.homeEnabled, let runner else { return }
        Task { try? await runner.sendTouch(.button(button)) }
    }

    func nextPose() {
        guard touchSurface.homeEnabled, let runner else { return }
        poseAngle = poseAngle >= 180 ? 90 : (poseAngle > 0 ? 0 : 180)
        gtk_range_set_value(UnsafeMutablePointer<GtkRange>(op(poseScale)), poseAngle)
        runner.setHinge(poseAngle)
    }

    func poseChanged() {
        guard touchSurface.homeEnabled, let runner else { return }
        let angle = gtk_range_get_value(UnsafeMutablePointer<GtkRange>(op(poseScale)))
        guard abs(angle - poseAngle) >= 0.5 else { return }
        poseAngle = angle
        runner.setHinge(angle)
    }

    func setKeys(_ on: Bool) {
        guard on != keysOn else { return }
        guard !on || touchSurface.keysSurvive else { return }
        keysOn = on
        if !on { touchLayer.flushTypingNow() }
        paintTouchChips()
    }

    /// Takes a key while Keys is on. False for a chord that belongs to the window.
    func forwardKey(_ chord: KeyChord) -> Bool {
        guard keysOn, let action = PreviewKeyReading.action(for: chord) else { return false }
        switch action {
        case .type(let character): touchLayer.type(character)
        case .key(let name): touchLayer.press(key: name)
        case .stopKeys: setKeys(false)
        case .cannotType: showTouchNote(PreviewKeyReading.cannotTypeWords)
        }
        return true
    }

    func paintTouchChips() {
        Gtk.setTone(touchChip, touchOn ? "preview-chip-on" : nil, from: ["preview-chip-on"])
        Gtk.setTone(keysChip, keysOn ? "preview-chip-on" : nil, from: ["preview-chip-on"])
        tailscode_set_accessible_pressed(touchChip, touchOn ? 1 : 0)
        tailscode_set_accessible_pressed(keysChip, keysOn ? 1 : 0)
        Tip.set(
            touchChip,
            touchOn
                ? Localized.text("The pointer operates the app. Press to only watch.")
                : Localized.text("The pointer only watches. Press to operate the app."))
        Tip.set(homeChip, Localized.text("Send the Home button to the app"))
        Tip.set(lockChip, Localized.text("Press the hardware Lock button"))
        Tip.set(rotateChip, Localized.text("Turn the device to the next orientation"))
        Tip.set(switcherChip, Localized.text("Show the app switcher"))
        Tip.set(volumeUpChip, Localized.text("Press volume up"))
        Tip.set(volumeDownChip, Localized.text("Press volume down"))
        Tip.set(siriChip, Localized.text("Press and hold the side button for Siri"))
        Tip.set(poseChip, Localized.text("Fold the iPhone Duo to the next pose"))
        Tip.set(sideChip, Localized.text("Press the side button"))
        Tip.set(
            keysChip,
            keysOn
                ? Localized.text("Keys are going to the app. Press Esc to stop.")
                : Localized.text("Type into the app with the keyboard. Esc stops."))
    }

    func showTouchNote(_ words: String) {
        gtk_label_set_text(op(touchNote), words)
        gtk_widget_set_visible(touchNote, 1)
        noteTicket += 1
        let ticket = noteTicket
        Gtk.after(4000) { [weak self] in
            guard let self, ticket == self.noteTicket else { return }
            gtk_widget_set_visible(self.touchNote, 0)
        }
    }

    var touchNoteText: String? {
        gtk_widget_get_visible(touchNote) != 0 ? gtk_label_get_text(op(touchNote)).map(String.init(cString:)) : nil
    }

    var touchChipsShown: Bool { gtk_widget_get_visible(touchGroup) != 0 }
    var touchTasks: Int { touchLayer.activeTasks }
    var touchIsOn: Bool { touchOn }
    var touchLayerView: PreviewTouchLayer { touchLayer }
    var touchChipWidgets: (touch: UnsafeMutablePointer<GtkWidget>, home: UnsafeMutablePointer<GtkWidget>, keys: UnsafeMutablePointer<GtkWidget>) {
        (touchChip, homeChip, keysChip)
    }

    func useTouchSink(_ sink: PreviewTouchSink?) {
        touchLayer.setSink(sink)
    }

    func toggleTouchForTest() {
        toggleTouch()
    }

    func pressHomeForTest() {
        pressHome()
    }

    var lens: PreviewLens { lenses.current }
    var lensSummary: String { lenses.summary }
    var lensTasks: Int { lenses.activeTasks + touchLayer.activeTasks }

    func driveLens(_ command: String) -> Bool {
        lenses.drive(command)
    }
}
