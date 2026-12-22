import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// Everything about the Studio that takes no machine to be sure of.
    static func studioChecks() -> [String] {
        StudioLayoutCheck.run() + StudioShelfCheck.run() + studioWidgetChecks() + studioRoomChecks()
            + studioPhotoChecks() + studioPasteChecks()
    }

    /// What a paste into the words is taken for. A picture by itself is something to start from, and one
    /// that came along with the words it is a picture of is left to them.
    static func studioPasteChecks() -> [String] {
        var failures: [String] = []
        func expect(_ condition: Bool, _ label: String) {
            if !condition { failures.append(label) }
        }
        guard let drawn = StudioPictures.redrawn(bitmap(width: 24, height: 16)) else {
            return ["there is a picture to copy"]
        }
        drawn.withUnsafeBytes { picture in
            guard let bytes = picture.baseAddress else { return }
            tailscode_clipboard_set_text_and_image_png("one\ttwo", bytes, gsize(picture.count))
            expect(!Gtk.clipboardHoldsPicture, "cells copied with a picture of themselves are words")
            tailscode_clipboard_set_text_and_image_png("", bytes, gsize(picture.count))
            expect(Gtk.clipboardHoldsPicture, "a picture copied by itself is a picture")
        }
        return failures
    }

    /// What gives way when the Studio, or the bar that holds its door, is short of room, and in what
    /// order: a picture is never squeezed out, and the way in to pictures never pushed off the bar.
    static func studioRoomChecks() -> [String] {
        var failures: [String] = []
        func expect(_ condition: Bool, _ label: String) {
            if !condition { failures.append(label) }
        }

        func header(_ width: Int32, unread: Bool = false) -> SidebarHeaderFit {
            SidebarHeaderFit.plan(
                width: width, title: 84, trailing: unread ? 102 : 56, reserved: unread ? 0 : 46,
                pictures: true)
        }
        expect(
            header(416) == SidebarHeaderFit(title: true, video: true, device: true),
            "a wide chat list names the app and offers every door")
        expect(
            header(300) == SidebarHeaderFit(title: false, video: true, device: true),
            "the name is the first to go")
        expect(
            header(200) == SidebarHeaderFit(title: false, video: true, device: false),
            "then the iPhone")
        expect(
            header(190, unread: true) == SidebarHeaderFit(title: false, video: false, device: false),
            "then video, which the gear menu offers as well")
        expect(
            header(416, unread: true).title == header(416).title,
            "and an unread chat never makes the name come and go")

        let helper = gtk_menu_button_new()!
        let frame = StudioFrame(helper: helper, window: false)
        frame.shelf.update(tiles: [StudioTile(id: "a", words: "a")], selection: "a")
        let chips = (0..<6).map { _ in StudioChip.button {} }
        for (index, chip) in chips.enumerated() {
            chip.apply(StudioChipReading(id: .engine, label: "Label \(index)", value: "Value"))
        }
        frame.dock.tray.fill(chips)
        frame.arrange(width: 1200, height: 900)
        expect(
            frame.arrangement == StudioArrangement(shelf: .rail, chips: .row),
            "a roomy pane has a rail and its chips")
        frame.arrange(width: 520, height: 420)
        expect(
            frame.arrangement == StudioArrangement(shelf: .away, chips: .settings),
            "a short one gives the shelf's room to the picture")
        expect(frame.dock.tray.isFolded, "and folds its chips")
        expect(
            frame.dock.tray.isLent && frame.dock.chipHeights.now == 0,
            "into one control beside Enhance, which takes no row of its own")
        frame.arrange(width: 300, height: 420)
        expect(
            frame.dock.tray.isFolded && !frame.dock.tray.isLent && frame.dock.chipHeights.now > 0,
            "and has a row again where the three do not fit in one")
        frame.arrange(width: 1200, height: 300)
        expect(frame.dock.tray.isLent, "a wide one stands it beside the words")
        frame.arrange(width: 700, height: 510)
        expect(
            frame.dock.tray.isFolded && !frame.dock.tray.isLent,
            "and it keeps its row, with what a picture should cost, while the picture has room")
        frame.arrange(width: 1200, height: 900)
        expect(!frame.dock.tray.isFolded, "a roomy one lays them all out again")
        expect(
            frame.arrangement.shelf == .rail && frame.shelf.tileIDs == ["a"],
            "and has both back, with the same tiles, when there is room again")
        frame.shelf.describe(heading: "", count: nil, note: "-", plainlyEmpty: true)
        frame.shelf.update(tiles: [], selection: nil)
        frame.arrange(width: 700, height: 900)
        expect(frame.arrangement.shelf == .away, "a strip with nothing on it leaves its room to the stage")
        frame.shelf.describe(heading: "", count: nil, note: "-", plainlyEmpty: false)
        frame.shelf.update(tiles: [], selection: nil)
        frame.arrange(width: 700, height: 900)
        expect(frame.arrangement.shelf == .strip, "and stays while it has something to say")

        let least = frame.metrics.stageMinimumHeight
        func under() -> Int32 { gtk_widget_get_margin_bottom(frame.shell.content) }
        frame.shell.fit(height: least)
        let roomy = under()
        frame.shell.fit(height: least - 1)
        expect(
            frame.shell.isLow && Double(under()) + frame.metrics.verbsBand < Double(roomy),
            "a stage too low for the verbs under its picture gives the picture their room")
        frame.shell.fit(height: least)
        expect(!frame.shell.isLow && under() == roomy, "and takes it back when there is enough again")
        return failures
    }

    /// What the machine cannot open is drawn again on this desktop before it is sent. A bitmap stands in
    /// for the photo: which other containers can be read is up to what the desktop has installed.
    static func studioPhotoChecks() -> [String] {
        var failures: [String] = []
        func expect(_ condition: Bool, _ label: String) {
            if !condition { failures.append(label) }
        }
        let wide = ImageBytes.redrawnSide + 200
        let again = StudioPictures.redrawn(bitmap(width: wide, height: 16))
        expect(again.flatMap(ImageBytes.sniffedExtension) == "jpg", "a bitmap is sent as a JPEG")
        var width: Int32 = 0
        var height: Int32 = 0
        again?.withUnsafeBytes { buffer in
            let texture = tailscode_texture_scaled(
                buffer.baseAddress, gsize(buffer.count), Int32(wide), &width, &height)
            if let texture { g_object_unref(UnsafeMutableRawPointer(texture)) }
        }
        expect(width == Int32(ImageBytes.redrawnSide), "no larger than a model looks at (\(width))")
        expect(StudioPictures.redrawn(Data("no picture at all".utf8)) == nil, "and what is no picture is left alone")
        return failures
    }

    /// The simplest picture there is that no ComfyUI is promised to open: a grey one, uncompressed.
    private static func bitmap(width: Int, height: Int) -> Data {
        let row = (width * 3 + 3) / 4 * 4
        func number(_ value: Int, bytes: Int) -> [UInt8] {
            (0..<bytes).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        var bytes: [UInt8] = [0x42, 0x4D]
        bytes += number(54 + row * height, bytes: 4) + number(0, bytes: 4) + number(54, bytes: 4)
        bytes += number(40, bytes: 4) + number(width, bytes: 4) + number(height, bytes: 4)
        bytes += number(1, bytes: 2) + number(24, bytes: 2) + number(0, bytes: 4)
        bytes += number(row * height, bytes: 4) + number(2835, bytes: 4) + number(2835, bytes: 4)
        bytes += number(0, bytes: 8)
        bytes += [UInt8](repeating: 0x7F, count: row * height)
        return Data(bytes)
    }
}
