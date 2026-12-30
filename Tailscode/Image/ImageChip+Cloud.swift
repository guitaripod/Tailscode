import TailscodeCore
import UIKit

/// The chips' menus where the cloud is one more thing to paint with. Each heading says what is true of
/// everything under it: that it costs nothing, or that it leaves the network.
extension ImageChip {
    /// Everything there is to paint with, the computer's own first.
    ///
    /// - Parameter open: shows the Studio, for somebody who has no computer to paint with and asks for one from
    ///   where the Studio is not on the screen.
    @MainActor
    static func painterMenu(for studio: ImageStudio, open: @escaping () -> Void = {}) -> UIMenu {
        let slot = studio.slot
        let machine: UIMenuElement
        if studio.hasMachine {
            let engines = engineMenu(slot: slot, sighting: studio.sighting) { engine in
                Theme.Haptics.selection()
                studio.choose(engine: engine)
            }
            machine = UIMenu(
                title: CloudWords.onMachine(studio.endpoint.shortName, isAway: studio.isMachineAway), options: .displayInline, children: engines.children)
        } else {
            machine = UIMenu(
                options: .displayInline,
                children: [
                    UIAction(title: CloudWords.useComputer, image: UIImage(systemName: "desktopcomputer")) { _ in
                        if studio.stepHandler?(.computer) != true { open() }
                    }
                ])
        }
        let cloud = UIAction(
            title: CloudWords.name, subtitle: CloudWords.modelLine(CloudDesk.shared.told),
            image: UIImage(systemName: CloudWords.symbol), state: slot.paintsInCloud ? .on : .off
        ) { _ in
            Theme.Haptics.selection()
            studio.choose(cloud: slot.cloud)
        }
        return UIMenu(children: [
            machine, UIMenu(title: CloudWords.leaves, options: .displayInline, children: [cloud]),
        ])
    }

    /// The sizes the cloud paints at, each with what it counts as.
    @MainActor
    static func cloudSizeMenu(for studio: ImageStudio) -> UIMenu {
        let slot = studio.slot
        let sizes = slot.cloudModel?.sizes ?? []
        return UIMenu(
            title: ImageGenField.size.label,
            children: sizes.map { size in
                UIAction(
                    title: size.size.name,
                    subtitle: CloudWords.sizeLine(size, uses: CloudDesk.shared.takes(size.size)),
                    state: size.size == slot.cloud ? .on : .off
                ) { _ in
                    Theme.Haptics.selection()
                    studio.choose(cloud: size.size)
                }
            })
    }
}
