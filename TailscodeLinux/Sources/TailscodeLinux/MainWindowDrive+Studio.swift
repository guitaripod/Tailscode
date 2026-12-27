import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension MainWindow {
    /// The verbs that drive the drawing pane, the image studio and its sheet, kept apart from the dispatcher so
    /// `drive(action:delay:)` stays a list of names rather than a hundred bodies.
    func driveStudio(_ verb: String, _ argument: String) {
        switch verb {
        case "draw":
            let pane = self.activePane
            pane.showDraw(
                argument.isEmpty ? nil : ImageGenEndpoint(address: argument))
            FileHandle.standardOutput.write(
                Data("DRAW \(pane.isDrawing ? pane.drawEndpoint?.address ?? "-" : "-")\n"
                    .utf8))
        case "drawtype":
            self.activePane.draw?.driverType(argument)
            let typed = self.activePane.draw?.promptText ?? ""
            FileHandle.standardOutput.write(
                Data("DRAWTYPE \(typed.isEmpty ? "-" : typed)\n".utf8))
        case "drawenhance":
            self.activePane.draw?.driverEnhance()
            FileHandle.standardOutput.write(
                Data("DRAWENHANCE \(self.activePane.draw?.studio.helper?.chip ?? "-")\n"
                    .utf8))
        case "drawgo":
            self.activePane.draw?.driverSubmit()
            FileHandle.standardOutput.write(
                Data("DRAWGO \(self.activePane.draw?.desk.isWaiting ?? false)\n".utf8))
        case "drawsum":
            let lines = self.activePane.draw?.slot.pictures.map {
                ($0.name, $0.prompt)
            } ?? []
            FileHandle.standardOutput.write(
                Data("DRAWSUM \(lines)\n".utf8))
        case "image":
            let studio = self.presentImageStudio()
            FileHandle.standardOutput.write(
                Data("IMAGE \(studio == nil ? "-" : ImageStudio.shared.endpoint.address)\n"
                    .utf8))
        case "imagetype":
            StudioSheet.current?.driverType(argument)
            FileHandle.standardOutput.write(
                Data("IMAGETYPE \(argument.isEmpty ? "-" : argument)\n".utf8))
        case "imageengine":
            if let engine = ImageGenEngine(rawValue: argument) {
                ImageStudio.shared.choose(engine: engine)
            }
            FileHandle.standardOutput.write(
                Data("IMAGEENGINE \(ImageStudio.shared.slot.engine.rawValue)\n".utf8))
        case "imageaspect":
            if let aspect = ImageGenAspect(rawValue: argument) {
                ImageStudio.shared.choose(aspect: aspect)
            }
            FileHandle.standardOutput.write(
                Data("IMAGEASPECT \(ImageStudio.shared.slot.aspect.rawValue)\n".utf8))
        case "imageattach":
            if let window = StudioSheet.current {
                window.driverAttach(argument)
            } else {
                self.activePane.draw?.attachFiles([argument])
            }
            FileHandle.standardOutput.write(Data("IMAGEATTACH \(argument)\n".utf8))
        case "imagego":
            StudioSheet.current?.driverSubmit()
            FileHandle.standardOutput.write(
                Data("IMAGEGO \(ImageStudio.shared.isPainting)\n".utf8))
        case "imageenhance":
            StudioSheet.current?.driverEnhance()
            FileHandle.standardOutput.write(
                Data("IMAGEENHANCE \(ImageStudio.shared.helper?.chip ?? "-")\n".utf8))
        case "imageuse":
            StudioSheet.current?.driverUseRewrite()
            FileHandle.standardOutput.write(Data("IMAGEUSE\n".utf8))
        case "imagerewrite":
            FileHandle.standardOutput.write(
                Data("IMAGEREWRITE \(StudioSheet.current?.rewriteSummary ?? "-") sketch=\(ImageStudio.shared.isSketching) anim=\(RepeatingMotion.allowed) arrival=\(StudioSheet.current?.arrivalSummary ?? "-")\n".utf8))
        case "imageact":
            StudioSheet.current?.imagePane?.driverAct(argument)
            FileHandle.standardOutput.write(
                Data("IMAGEACT \(argument) \(ImageStudio.shared.summary)\n".utf8))
        case "studio":
            let line = StudioSheet.current?.studioSummary
                ?? self.activePane.draw?.studioSummary ?? "-"
            FileHandle.standardOutput.write(Data("STUDIO \(line)\n".utf8))
        case "first":
            StudioSheet.stagedFirst = FirstPicture.staged(argument)
            self.studioSheet?.show(.image)
            FileHandle.standardOutput.write(Data("FIRST \(self.studioSheet?.firstSummary ?? "-")\n".utf8))
        case "imagesum":
            FileHandle.standardOutput.write(
                Data(
                    "IMAGESUM \(ImageStudio.shared.summary) \(StudioNotices.shared.summary)\n".utf8))
        case "sheet":
            let sheet = self.studioSheet
            switch argument {
            case "image": sheet?.show(.image)
            case "video": sheet?.show(.video)
            case "close": sheet?.dismiss()
            case "release": sheet?.release()
            default:
                if let presence = Double(argument.replacingOccurrences(of: "hold", with: "")) {
                    sheet?.hold(at: presence)
                }
            }
            FileHandle.standardOutput.write(
                Data("SHEET \(sheet?.summary ?? "-")\n".utf8))
        default:
            break
        }
    }

    /// Brings a file on disk to the Studio the way a menu does (`bring=edit:/path`), for a clip its last
    /// frame, and says what the Studio then holds.
    func driveBring(_ argument: String) {
        let fields = argument.split(separator: ":", maxSplits: 1).map(String.init)
        guard fields.count == 2, let errand = StudioErrand(rawValue: fields[0]) else { return }
        let name = (fields[1] as NSString).lastPathComponent
        let done: StudioCourier.Done = { refusal in
            let sheet = StudioSheet.current
            let frame = ForgeRunner.shared.board.recipe.frame.map { "\($0)" } ?? "-"
            FileHandle.standardOutput.write(
                Data(
                    "BRING \(errand.rawValue) \(refusal ?? "held") lane=\(sheet?.lane.rawValue ?? "-") references=\(ImageStudio.shared.slot.references.count) frame=\(frame)\n"
                        .utf8))
        }
        if StudioErrand.clip.contains(errand) {
            StudioCourier.carry(clip: fields[1], named: name, for: errand, done: done)
        } else if let data = FileManager.default.contents(atPath: fields[1]) {
            StudioCourier.carry(data, named: name, for: errand, done: done)
        }
    }
}
