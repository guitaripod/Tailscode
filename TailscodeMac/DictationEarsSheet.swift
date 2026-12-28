import AppKit
import TailscodeCore

/// The sheet behind Settings ▸ Conversation ▸ Ears: the engine on this Mac, or a transcription
/// server on the person's tailnet. An address is saved only once it has transcribed a spoken clip,
/// so the row behind the sheet can name what hears a take without ever naming a server that cannot.
@MainActor
final class DictationEarsSheet: NSWindowController {
    private static var active: [DictationEarsSheet] = []
    private static let contentWidth: CGFloat = 460

    private let addressField = NSTextField()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let testButton = NSButton(title: "", target: nil, action: nil)
    private let useButton = NSButton(title: "", target: nil, action: nil)
    private let deviceButton = NSButton(title: "", target: nil, action: nil)
    private let savedServer: DictationServer?
    private let onSaved: @MainActor (DictationServer?) -> Void
    private var probe: Task<Void, Never>?
    private var lookTask: Task<Void, Never>?

    /// The sheet is held while it is up, because the window it presents is otherwise released
    /// with the call that made it; the completion hands back what was chosen so the row can say it.
    @discardableResult
    static func present(
        on host: NSWindow, onSaved: @escaping @MainActor (DictationServer?) -> Void
    ) -> DictationEarsSheet {
        let sheet = DictationEarsSheet(saved: DictationPreferences.server, onSaved: onSaved)
        active.append(sheet)
        guard let window = sheet.window else { return sheet }
        host.beginSheet(window) { _ in
            active.removeAll { $0 === sheet }
            sheet.cancelProbe()
        }
        window.makeFirstResponder(sheet.addressField)
        sheet.look()
        return sheet
    }

    /// Fills the address in from the person's own machines, so that the one press left is Use. An
    /// address they began typing, or a press, wins over what the look comes back with.
    private func look() {
        guard savedServer == nil else { return }
        let places = YourModelSurvey.places(
            profiles: ServerDirectory.shared.servers, painting: ImageGenDoor.current().endpoint,
            thisDevice: true)
        show(DictationEarsWords.looking, color: MacTheme.Color.secondaryLabel)
        lookTask = Task { [weak self] in
            let find = await DictationEarsFinder.find(places)
            guard !Task.isCancelled, let self, self.probe == nil else { return }
            guard self.addressField.stringValue.isEmpty else {
                self.status.stringValue = ""
                return
            }
            guard let find else {
                return self.show(DictationEarsWords.nothingFound, color: MacTheme.Color.secondaryLabel)
            }
            self.addressField.stringValue = find.address
            self.show(DictationEarsWords.found(find), color: MacTheme.Color.success)
        }
    }

    private init(
        saved: DictationServer?, onSaved: @escaping @MainActor (DictationServer?) -> Void
    ) {
        savedServer = saved
        self.onSaved = onSaved
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.title = DictationEarsWords.title
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = makeContent()
        window.contentView?.layoutSubtreeIfNeeded()
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
        window.initialFirstResponder = addressField
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func makeContent() -> NSView {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 16, right: 20)
        column.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: DictationEarsWords.serverTitle)
        title.font = MacTheme.Ramp.font(.headline)
        column.addArrangedSubview(title)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: title)

        let footer = MacDialogs.detailLabel(DictationEarsWords.addressFooter, wraps: true)
        column.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -40).isActive = true

        let caption = NSTextField(labelWithString: DictationEarsWords.address.uppercased())
        caption.font = MacTheme.Ramp.font(.metricLabel)
        caption.textColor = MacTheme.Color.tertiaryLabel
        column.addArrangedSubview(caption)
        column.setCustomSpacing(MacTheme.Spacing.xs, after: caption)

        addressField.stringValue = savedServer?.address ?? ""
        addressField.placeholderString = Localized.text("http://arch:8080")
        addressField.font = MacTheme.Ramp.font(.cardBody)
        addressField.setAccessibilityLabel(DictationEarsWords.address)
        column.addArrangedSubview(addressField)
        addressField.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -40).isActive = true

        status.font = MacTheme.Ramp.font(.panelFootnote)
        status.textColor = MacTheme.Color.secondaryLabel
        status.isHidden = true
        column.addArrangedSubview(status)
        status.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -40).isActive = true

        configureTestButton()
        configureUseButton()
        configureDeviceButton()
        let cancel = NSButton(
            title: Localized.text("Cancel"), target: self, action: #selector(cancelTapped))
        cancel.bezelStyle = .rounded
        cancel.keyEquivalent = "\u{1b}"

        let buttons = NSStackView(
            views: [RowKit.spacer(), testButton, deviceButton, cancel, useButton])
        buttons.orientation = .horizontal
        buttons.spacing = MacTheme.Spacing.s
        column.addArrangedSubview(buttons)
        buttons.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -40).isActive = true

        let content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            content.widthAnchor.constraint(equalToConstant: Self.contentWidth),
        ])
        return content
    }

    private func configureTestButton() {
        testButton.title = DictationEarsWords.test
        testButton.bezelStyle = .rounded
        testButton.target = self
        testButton.action = #selector(testTapped)
    }

    private func configureUseButton() {
        useButton.title = DictationEarsWords.use
        useButton.bezelStyle = .rounded
        useButton.target = self
        useButton.action = #selector(useServerTapped)
        useButton.keyEquivalent = "\r"
    }

    /// The way back is offered only when there is something to come back from: a person on the
    /// device already has nothing to clear.
    private func configureDeviceButton() {
        deviceButton.title = DictationEarsWords.useDevice
        deviceButton.bezelStyle = .rounded
        deviceButton.target = self
        deviceButton.action = #selector(useDeviceTapped)
        deviceButton.isHidden = savedServer == nil
    }

    @objc private func testTapped() {
        ask(commit: false)
    }

    @objc private func useServerTapped() {
        ask(commit: true)
    }

    @objc private func useDeviceTapped() {
        cancelProbe()
        DictationPreferences.ears = .device
        end()
        onSaved(nil)
    }

    @objc private func cancelTapped() {
        cancelProbe()
        end()
    }

    /// Both presses ask the same question a take would, from the same spoken clip, off the main
    /// thread: Test reports what came back and Use keeps the server only when something did.
    private func ask(commit: Bool) {
        guard probe == nil else { return }
        lookTask?.cancel()
        let raw = addressField.stringValue
        showTesting()
        probe = Task { [weak self] in
            do {
                let (server, answer) = try await DictationServerProbe.run(raw)
                guard let self else { return }
                self.probe = nil
                guard !Task.isCancelled else { return }
                if commit {
                    DictationPreferences.ears = .server(server)
                    self.end()
                    self.onSaved(server)
                } else {
                    self.render(answer: answer, server: server)
                }
            } catch {
                guard let self else { return }
                self.probe = nil
                guard !Task.isCancelled else { return }
                self.render(failure: error.localizedDescription)
            }
        }
    }

    private func render(answer: DictationServerAnswer, server: DictationServer) {
        let model = server.model.isEmpty ? server.label : server.model
        show(
            DictationEarsWords.answered(model, milliseconds: answer.milliseconds),
            color: MacTheme.Color.success)
    }

    private func render(failure: String) {
        show(DictationEarsWords.failed(failure), color: MacTheme.Color.danger)
    }

    private func showTesting() {
        testButton.isEnabled = false
        useButton.isEnabled = false
        deviceButton.isEnabled = false
        addressField.isEnabled = false
        status.stringValue = DictationEarsWords.testing
        status.textColor = MacTheme.Color.secondaryLabel
        status.isHidden = false
        grow()
    }

    private func show(_ line: String, color: NSColor) {
        testButton.isEnabled = true
        useButton.isEnabled = true
        deviceButton.isEnabled = true
        addressField.isEnabled = true
        status.stringValue = line
        status.textColor = color
        status.isHidden = false
        grow()
    }

    /// A report is a sentence, so the sheet is as tall as its words ask rather than as tall as it
    /// was guessed to be.
    private func grow() {
        guard let window else { return }
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
    }

    private func end() {
        guard let window else { return }
        window.sheetParent?.endSheet(window)
    }

    private func cancelProbe() {
        lookTask?.cancel()
        probe?.cancel()
        probe = nil
    }
}
