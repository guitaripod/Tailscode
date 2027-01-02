import TailscodeCore
import UIKit

/// The chips' menus where more than one can paint.
extension ImageChip {
    /// Everybody there is to paint with, as Core lists them, read afresh each time it is opened.
    ///
    /// - Parameter open: shows the page behind a row that is not a painter, where the Studio is not on the screen.
    @MainActor
    static func painterMenu(for studio: ImageStudio, open: @escaping (PaintMenu.Act) -> Void = { _ in }) -> UIMenu {
        UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak studio] complete in
                complete(studio.map { painterSections(for: $0, open: open) } ?? [])
            }
        ])
    }

    @MainActor
    private static func painterSections(
        for studio: ImageStudio, open: @escaping (PaintMenu.Act) -> Void
    ) -> [UIMenuElement] {
        PaintMenu(studio.hand).sections.map { section in
            UIMenu(
                title: section.title ?? "", options: .displayInline,
                preferredElementSize: section.isPages ? .medium : .large,
                children: section.rows.map { row in
                    UIAction(
                        title: row.title, subtitle: section.isPages ? nil : row.detail,
                        image: row.symbol.flatMap { UIImage(systemName: $0) },
                        attributes: row.isDimmed ? .disabled : [], state: row.isOn ? .on : .off
                    ) { _ in
                        Theme.Haptics.selection()
                        if !studio.take(row.act) { open(row.act) }
                    }
                })
        }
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
