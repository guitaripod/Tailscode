import CGtkShim
import Foundation
import TailscodeCore

extension SelfTest {
    /// A picture brought from anywhere stands on the lane it was brought for and waits there: the image
    /// lane holds it for the next picture, the video lane opens the next clip on it, and neither renders.
    static func checkStudioErrands(
        _ sheet: StudioSheet, expect: (Bool, String) throws -> Void
    ) throws {
        guard let data = StudioPictures.redrawn(bitmap(width: 48, height: 32)) else {
            return try expect(false, "there is a picture to bring")
        }
        let wasStarting = ForgeRunner.shared.board.recipe.frame
        guard let edited = StudioParcel.pack(data, named: "brought.png", for: .image),
            let animated = StudioParcel.pack(data, named: "brought.png", for: .video)
        else { return try expect(false, "a picture's bytes are given a file of the Studio's own") }
        defer {
            ImageStudio.shared.detach(edited.path)
            ForgeRunner.shared.start(from: wasStarting)
        }

        sheet.take(edited)
        try expect(sheet.lane == .image, "a picture to edit comes up on the image lane")
        try expect(
            ImageStudio.shared.slot.references.contains { $0.path == edited.path },
            "and is held for the next picture")
        try expect(!ImageStudio.shared.isPainting, "with nothing sent until Generate is pressed")

        sheet.take(animated)
        try expect(sheet.lane == .video, "a picture to animate comes up on the video lane")
        try expect(
            ForgeRunner.shared.board.recipe.frame == .file(animated.path), "and the next clip opens on it")
        try expect(!ForgeRunner.shared.board.isBusy, "with nothing sent until Render is pressed")
        try expect(
            StudioParcel.pack(Data("no picture".utf8), named: "x.png", for: .image) == nil,
            "bytes that are no picture are refused before anything opens")
    }
}
