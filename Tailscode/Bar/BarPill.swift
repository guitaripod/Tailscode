import TailscodeCore
import UIKit

extension ChatChip {
    /// A pill the person put over a message box, wearing the button's name and mark or their own words.
    static func bar(_ item: BarItem) -> ChatChip {
        let chip = ChatChip.choice(symbol: item.symbol, title: item.title, most: 170)
        chip.isIconOnly = item.isIcon
        chip.accessibilityLabel = item.title
        chip.accessibilityIdentifier = "bar." + item.id
        if item.words != nil {
            chip.accessibilityHint =
                item.sends ? Localized.text("Sends these words to the agent.") : Localized.text("Writes these words in the box.")
        }
        return chip
    }

    /// The way to change a bar, which stands after its last pill as a glyph and no more.
    static func barEdit(_ open: @escaping () -> Void) -> ChatChip {
        let chip = ChatChip(kind: .control)
        chip.setSymbol("slider.horizontal.3")
        chip.isIconOnly = true
        chip.accessibilityLabel = BarPillMenu.editTitle
        chip.accessibilityIdentifier = "bar.edit"
        chip.addAction(UIAction { _ in open() }, for: .touchUpInside)
        return chip
    }
}

/// What a hold on a pill over a message box offers, the same for every one of them.
@MainActor
enum BarPillMenu {
    static var pageTitle: String { Localized.text("Bar over the message box") }
    static var editTitle: String { Localized.text("Edit bar") }

    static func editAction(_ open: @escaping () -> Void) -> UIAction {
        UIAction(title: editTitle, image: UIImage(systemName: "slider.horizontal.3")) { _ in open() }
    }

    /// Read as it opens, because the pill's look may have changed since the pill was made.
    static func menu(for id: String, on surface: BarSurface, edit: @escaping () -> Void) -> UIMenu {
        UIMenu(children: [
            UIDeferredMenuElement.offered { completion in
                guard let item = ComposerBarStore.bar(on: surface).items.first(where: { $0.id == id }) else {
                    return completion([])
                }
                var look: [UIMenuElement] = []
                if item.words == nil {
                    look.append(
                        UIAction(
                            title: Localized.text("Icon only"), image: UIImage(systemName: "circle.dashed"),
                            state: item.isIcon ? .on : .off
                        ) { _ in
                            Theme.Haptics.selection()
                            ComposerBarStore.update(surface) { $0.change(id) { $0.isIcon.toggle() } }
                        })
                }
                look.append(editAction(edit))
                completion([
                    UIMenu(options: .displayInline, children: look),
                    UIAction(
                        title: Localized.text("Take off the bar"), image: UIImage(systemName: "minus.circle"),
                        attributes: .destructive
                    ) { _ in
                        Theme.Haptics.tap()
                        ComposerBarStore.update(surface) { $0.remove(id) }
                    },
                ])
            }
        ])
    }
}
