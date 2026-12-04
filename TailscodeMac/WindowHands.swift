#if DEBUG
    import AppKit
    import TailscodeCore

    /// A person's hands and eyes on whatever window is up, sheets first, so a flow can be walked
    /// over ssh: a Mac grants a process started there neither a picture of the screen nor a
    /// synthetic click, and a window can always press its own buttons and draw itself.
    ///
    /// - `press=<title>` presses the first enabled button with that title (its ellipsis may be left
    ///   off), a radio or a checkbox included
    /// - `field=<n>:<text>` puts text into the n-th editable field and tells the field's delegate,
    ///   as typing would
    /// - `buttons` lists every button the front window shows, `views=<type>` every view whose type
    ///   is named so, and `windows=<folder>` draws every visible window to a PNG there
    @MainActor
    enum WindowHands {
        /// The visible windows, the sheet a person is looking at before the window under it.
        static func windows() -> [NSWindow] {
            let visible = NSApp.orderedWindows.filter { $0.isVisible && $0.contentView != nil }
            return visible.filter(\.isSheet) + visible.filter { !$0.isSheet }
        }

        static func press(_ title: String) -> String {
            let wanted = bare(title)
            for window in windows() {
                guard let content = window.contentView else { continue }
                let found = descendants(of: content).compactMap { $0 as? NSButton }.first {
                    $0.isEnabled && !$0.isHiddenOrHasHiddenAncestor && bare(label(of: $0)) == wanted
                }
                guard let found else { continue }
                found.performClick(nil)
                return "PRESS \(title) in \(window.title.isEmpty ? "untitled" : window.title)"
            }
            return "PRESS \(title) not found; buttons: \(buttons())"
        }

        static func field(_ argument: String) -> String {
            let parts = argument.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let index = Int(parts[0]), let window = windows().first,
                let content = window.contentView
            else { return "FIELD usage field=<n>:<text>" }
            let fields = descendants(of: content).compactMap { $0 as? NSTextField }.filter {
                $0.isEditable && !$0.isHiddenOrHasHiddenAncestor
            }
            guard fields.indices.contains(index) else { return "FIELD \(index) of \(fields.count)" }
            let field = fields[index]
            window.makeFirstResponder(field)
            field.stringValue = parts[1]
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
            field.delegate?.controlTextDidChange?(
                Notification(name: NSControl.textDidChangeNotification, object: field))
            return "FIELD \(index) = \(parts[1])"
        }

        static func buttons() -> String {
            guard let content = windows().first?.contentView else { return "BUTTONS none" }
            let titles = descendants(of: content).compactMap { $0 as? NSButton }
                .filter { !$0.isHiddenOrHasHiddenAncestor }
                .map { label(of: $0) + ($0.isEnabled ? "" : " (off)") + ($0.state == .on ? " *" : "") }
            return "BUTTONS " + titles.joined(separator: " | ")
        }

        /// Every view in the front window whose type's name holds `name`, with where it stands and
        /// whether it shows, for a control that should be on screen and is not.
        static func views(_ name: String) -> String {
            guard let content = windows().first?.contentView else { return "VIEWS none" }
            let found = descendants(of: content).filter { String(describing: type(of: $0)).contains(name) }.map {
                "\(type(of: $0)) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))×\(Int($0.frame.height))"
                    + ($0.isHiddenOrHasHiddenAncestor ? " hidden" : "") + ($0.alphaValue < 1 ? " alpha \($0.alphaValue)" : "")
            }
            return "VIEWS \(name): " + (found.isEmpty ? "none" : found.joined(separator: " | "))
        }

        static func photograph(_ folder: String) -> String {
            let stamp = Int(Date().timeIntervalSince1970 * 1000) % 10_000_000
            var written: [String] = []
            for (index, window) in windows().enumerated() {
                guard let view = window.contentView?.superview ?? window.contentView,
                    let data = MacShot.png(of: view)
                else { continue }
                let path = (folder as NSString).appendingPathComponent("w\(stamp)-\(index).png")
                if (try? data.write(to: URL(fileURLWithPath: path))) != nil {
                    written.append("\(path) \(window.isSheet ? "sheet" : "window") \(Int(view.bounds.width))×\(Int(view.bounds.height))")
                }
            }
            return "WINDOWS " + written.joined(separator: " ; ")
        }

        private static func label(of button: NSButton) -> String {
            let text = button.attributedTitle.string
            return text.isEmpty ? button.title : text
        }

        private static func bare(_ title: String) -> String {
            title.replacingOccurrences(of: "…", with: "").replacingOccurrences(of: "...", with: "")
                .trimmingCharacters(in: .whitespaces).lowercased()
        }

        private static func descendants(of view: NSView) -> [NSView] {
            view.subviews.flatMap { [$0] + descendants(of: $0) }
        }
    }
#endif
