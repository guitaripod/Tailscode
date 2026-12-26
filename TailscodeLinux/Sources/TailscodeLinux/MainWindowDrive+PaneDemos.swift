import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension MainWindow {
    /// The verbs that stage a pane's own demo face, kept apart from the dispatcher so the switch in
    /// `drive(action:delay:)` stays a list of names rather than a hundred bodies.
    func drivePaneDemo(_ verb: String, _ argument: String) {
        switch verb {
        case "workflowdemo":
            self.activePane.driverWorkflowDemo(argument)
        case "workflowmark":
            self.activePane.reportWorkflowMark()
        case "resumedemo":
            self.activePane.driverResumeDemo(argument.isEmpty ? "waiting" : argument)
        case "resumestate":
            self.activePane.reportResumeState()
        case "tablestream":
            self.activePane.driverTableStreamDemo()
        case "tabledemo":
            self.activePane.driverTableDemo()
        case "codedemo":
            self.activePane.driverCodeDemo()
        case "furnituredemo":
            self.activePane.driverFurnitureDemo(argument)
        case "picturesdemo":
            self.activePane.driverPicturesDemo(argument)
        case "landingchat":
            self.activePane.driverFurnitureDemo(argument, landing: true)
        case "cutoffdemo":
            self.activePane.driverInterruptedDemo(
                argument.isEmpty ? "busy" : argument)
        case "carrydemo":
            self.activePane.driverCarryDemo()
        case "pastedemo":
            self.activePane.driverPasteDemo()
        case "chaptersdemo":
            self.activePane.driverChaptersDemo(argument)
        case "chapters":
            self.activePane.openChapters(at: argument.isEmpty ? nil : argument)
        case "chapterjump":
            self.activePane.scrollToChapter(argument)
        case "questiondemo":
            self.activePane.driverQuestionDemo(argument)
        case "retrydemo":
            self.activePane.driverRetryDemo(argument)
        case "undodemo":
            self.activePane.driverUndoDemo(argument)
        case "restoredemo":
            self.activePane.driverRestoreDemo()
        case "designui":
            self.presentDesignPreflight(for: self.activePane, argument: argument)
        case "designdemo":
            DesignBoardWindow.present(
                board: DesignDemo.board, pages: DesignDemo.pages, parent: self.window,
                send: { [weak self] prompt in
                    Gtk.onMain { [weak self] in self?.activePane.sendComposed(prompt) }
                },
                notice: { _ in })
        case "compactdemo":
            self.activePane.driverCompactionDemo(argument.isEmpty ? "done" : argument)
        case "compact":
            self.activePane.requestCompaction(instruction: argument)
        case "compactui":
            Dialogs.compactPreflight(
                parent: self.window,
                facts: CompactPreflight.make(
                    state: self.activePane.lastState,
                    showsInstruction: argument != "noinstruction"),
                draft: nil
            ) { _ in
                FileHandle.standardOutput.write(Data("COMPACT confirmed\n".utf8))
            }
        case "orb":
            FileHandle.standardOutput.write(Data("ORB \(self.orb.stateLine)\n".utf8))
        default:
            break
        }
    }
}
