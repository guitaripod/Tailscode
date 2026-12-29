import AppKit
import TailscodeCore

/// Settings' two halves: the list of pages, and the open one beside it. A page is made the first time
/// it is opened and kept for as long as the shell is, so going back to one finds it where it was left.
@MainActor
final class SettingsShell: NSSplitViewController, NSTableViewDataSource, NSTableViewDelegate {
    struct Page {
        let title: String
        let symbol: String
        /// Whether the list leaves a breath above it.
        let startsGroup: Bool
        let controller: NSViewController
    }

    private static let listWidth: ClosedRange<CGFloat> = 188...260
    private static let rowHeight: CGFloat = 28
    private static let breath: CGFloat = 12

    private let pages: [Page]
    /// What each row of the list is: a page's place, or nothing for the breath between two groups.
    private let rows: [Int?]
    private let list = NSTableView()
    private let stage = NSViewController()
    private(set) var selected: Int

    init(pages: [Page], selecting index: Int) {
        self.pages = pages
        rows = pages.indices.flatMap { pages[$0].startsGroup && $0 > 0 ? [nil, $0] : [$0] }
        selected = min(max(0, index), pages.count - 1)
        super.init(nibName: nil, bundle: nil)
        let side = NSViewController()
        side.view = makeList()
        let listItem = NSSplitViewItem(sidebarWithViewController: side)
        listItem.canCollapse = false
        listItem.minimumThickness = Self.listWidth.lowerBound
        listItem.maximumThickness = Self.listWidth.upperBound
        stage.view = NSView()
        let pageItem = NSSplitViewItem(viewController: stage)
        pageItem.minimumThickness = 440
        addSplitViewItem(listItem)
        addSplitViewItem(pageItem)
        list.reloadData()
        select(selected)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The bar over both halves, with nothing in it but the line the list's edge follows.
    static func makeToolbar() -> NSToolbar {
        let toolbar = SettingsToolbar(identifier: "TailscodeSettings")
        toolbar.delegate = toolbar
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        return toolbar
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        guard let window = view.window, window.firstResponder === window else { return }
        window.makeFirstResponder(list)
    }

    /// Opens a page, and marks it in the list.
    func select(_ index: Int) {
        guard pages.indices.contains(index), let row = rows.firstIndex(of: index) else { return }
        if list.selectedRow != row { list.selectRowIndexes([row], byExtendingSelection: false) }
        list.scrollRowToVisible(row)
        show(index)
    }

    private func show(_ index: Int) {
        let next = pages[index].controller
        guard next.parent !== stage else { return }
        selected = index
        for child in stage.children {
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        stage.addChild(next)
        next.view.frame = stage.view.bounds
        next.view.autoresizingMask = [.width, .height]
        stage.view.addSubview(next.view)
        nameWindow()
    }

    /// The window is called what its open page is called.
    func nameWindow() { view.window?.title = pages[selected].title }

    private func makeList() -> NSView {
        list.headerView = nil
        list.style = .sourceList
        list.backgroundColor = .clear
        list.allowsEmptySelection = true
        list.intercellSpacing = .zero
        list.setAccessibilityLabel(Localized.text("Settings"))
        list.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("page")))
        list.dataSource = self
        list.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = list
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        return scroll
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        rows[row] == nil ? Self.breath : Self.rowHeight
    }

    /// A press beside the pages leaves the open one marked. The table is not told that it may never be
    /// empty, because it then marks its first row by itself when the window comes up.
    func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
        proposed.contains { rows[$0] != nil } ? proposed.filteredIndexSet { rows[$0] != nil } : tableView.selectedRowIndexes
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        rows[row].map { pages[$0].title }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let index = rows[row] else { return nil }
        let page = pages[index]
        let cell = NSTableCellView()
        let symbol = NSImageView(image: NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil) ?? NSImage())
        let name = NSTextField(labelWithString: page.title)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.imageView = symbol
        cell.textField = name
        for each in [symbol, name] as [NSView] {
            each.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(each)
        }
        NSLayoutConstraint.activate([
            symbol.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            symbol.widthAnchor.constraint(equalToConstant: 20),
            symbol.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            name.leadingAnchor.constraint(equalTo: symbol.trailingAnchor, constant: 7),
            name.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard rows.indices.contains(list.selectedRow), let index = rows[list.selectedRow] else { return }
        show(index)
    }
}

extension SettingsShell: KeyRows {
    /// A page answers a press, and the breath between two groups does not.
    func answersPress(onRow row: Int, of list: NSView) -> Bool {
        rows.indices.contains(row) && rows[row] != nil
    }
}

/// The bar's one item and its own delegate, since a window holds its toolbar and nothing holds a delegate.
private final class SettingsToolbar: NSToolbar, NSToolbarDelegate {
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator] }
}
