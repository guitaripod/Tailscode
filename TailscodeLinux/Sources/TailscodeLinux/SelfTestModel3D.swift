import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// A model's card is as wide as its column up to its own width, keeps its frame's shape on the
    /// way down, and never makes a slim pane wider than it is.
    static func checkModel3DCard(_ expect: (Bool, String) throws -> Void) throws {
        let card = Model3DDesk.waiting("a-model-with-a-very-long-name-that-no-card-could-hold-in-full.blend")
        g_object_ref_sink(UnsafeMutableRawPointer(card))
        defer { g_object_unref(UnsafeMutableRawPointer(card)) }
        func size(_ way: GtkOrientation, for other: Int32) -> (least: Int32, natural: Int32) {
            var least: Int32 = 0
            var natural: Int32 = 0
            gtk_widget_measure(card, way, other, &least, &natural, nil, nil)
            return (least, natural)
        }
        let width = size(GTK_ORIENTATION_HORIZONTAL, for: -1)
        try expect(width.least < 200, "a model's card fits a slim pane: at least \(width.least) wide")
        try expect(
            width.natural == Model3DDesk.cardWidth,
            "a model's card is \(Model3DDesk.cardWidth) wide where there is room: \(width.natural)")
        let slim = size(GTK_ORIENTATION_VERTICAL, for: 300).natural
        let full = size(GTK_ORIENTATION_VERTICAL, for: Model3DDesk.cardWidth).natural
        let wanted = Int32((Double(Model3DDesk.cardWidth - 300) / Model3DOrbit.frame).rounded())
        try expect(full - slim == wanted, "a slim card keeps its frame's shape: \(slim) and \(full) tall")
    }
}
