import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// A lone wide picture's row is as tall as the picture, with nothing left empty above or below
    /// it, and stays so once its pixels were let go.
    static func checkLonePicture(_ expect: (Bool, String) throws -> Void) throws {
        guard let tiny = PictureDecode.preview(of: Data(base64Encoded: tinyPicture) ?? Data()) else {
            throw SelfTestFailure("the stand-in picture decodes")
        }
        let store = PictureStore(byteCap: 4096, grace: 0)
        store.store(DecodedPreview(bits: tiny.bits, width: 500, height: 100), forKey: "wide")
        let reference = FileReference(path: "/tmp/wide.png", mime: "image/png", filename: "wide.png")
        func height() -> Int32 {
            let widget = PictureGalleryView.make(
                [TranscriptRow.GalleryPicture(key: "wide", reference: reference)],
                context: TranscriptContext(pictures: store))
            g_object_ref_sink(UnsafeMutableRawPointer(widget))
            defer { g_object_unref(UnsafeMutableRawPointer(widget)) }
            var natural: Int32 = 0
            gtk_widget_measure(widget, GTK_ORIENTATION_VERTICAL, -1, nil, &natural, nil, nil)
            return natural
        }
        let wanted = Int32((ImagePreview.deskWidth / 5).rounded())
        try expect(height() == wanted, "a lone 5:1 picture is \(wanted) tall: \(height())")
        store.relieve(.all)
        try expect(
            store.dimensions(forKey: "wide") == nil && height() == wanted,
            "a picture let go of keeps its shape: \(height())")
    }
}
