import AppKit

/// Simple Preferences window: default-handler status + updates.
final class PreferencesWindowController: NSWindowController {
    private let handlerStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let checkOnLaunchButton = NSButton(
        checkboxWithTitle: "Check for updates on launch",
        target: nil,
        action: nil
    )
    private let makeDefaultButton = NSButton(title: "Make Default for CBZ & CB7", target: nil, action: nil)
    private let refreshButton = NSButton(title: "Refresh Status", target: nil, action: nil)
    private let checkUpdatesButton = NSButton(title: "Check for Updates…", target: nil, action: nil)

    var onMakeDefault: (() -> Void)?
    var onCheckUpdates: (() -> Void)?

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "ComicReader Preferences"
        window.center()
        window.isReleasedWhenClosed = false
        self.init(window: window)
        setupUI()
        reload()
    }

    private func setupUI() {
        guard let content = window?.contentView else { return }

        let handlerTitle = sectionTitle("Default App for Comic Files")
        handlerStatusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        handlerStatusLabel.textColor = .labelColor
        handlerStatusLabel.stringValue = "Loading…"

        makeDefaultButton.bezelStyle = .rounded
        makeDefaultButton.target = self
        makeDefaultButton.action = #selector(makeDefaultClicked)
        refreshButton.bezelStyle = .rounded
        refreshButton.target = self
        refreshButton.action = #selector(refreshClicked)

        let handlerButtons = NSStackView(views: [makeDefaultButton, refreshButton])
        handlerButtons.orientation = .horizontal
        handlerButtons.spacing = 10

        let updatesTitle = sectionTitle("Updates")
        checkOnLaunchButton.target = self
        checkOnLaunchButton.action = #selector(checkOnLaunchToggled)
        checkUpdatesButton.bezelStyle = .rounded
        checkUpdatesButton.target = self
        checkUpdatesButton.action = #selector(checkUpdatesClicked)

        let note = NSTextField(wrappingLabelWithString: """
        Updates are checked against GitHub Releases (Tim-the-tinkerer/ComicReader).
        """)
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            handlerTitle,
            handlerStatusLabel,
            handlerButtons,
            NSBox.separator(),
            updatesTitle,
            checkOnLaunchButton,
            checkUpdatesButton,
            note
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        handlerStatusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        note.setContentHuggingPriority(.defaultLow, for: .horizontal)

        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
            handlerStatusLabel.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40)
        ])
    }

    private func sectionTitle(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .boldSystemFont(ofSize: 13)
        return label
    }

    func reload() {
        let status = DefaultHandler.currentStatus()
        let header = status.isDefaultForAll
            ? "ComicReader is the default for CBZ and CB7."
            : "ComicReader is not the default for all comic types."
        handlerStatusLabel.stringValue = header + "\n\n" + status.details.joined(separator: "\n")
        makeDefaultButton.isEnabled = DefaultHandler.isRunningAsAppBundle
        checkOnLaunchButton.state = UpdateChecker.checkOnLaunch ? .on : .off
    }

    @objc private func refreshClicked() {
        reload()
    }

    @objc private func makeDefaultClicked() {
        onMakeDefault?()
        // Status often updates async after makeDefault completes — refresh shortly after.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.reload()
        }
    }

    @objc private func checkUpdatesClicked() {
        onCheckUpdates?()
    }

    @objc private func checkOnLaunchToggled() {
        UpdateChecker.checkOnLaunch = checkOnLaunchButton.state == .on
    }
}

private extension NSBox {
    static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        box.heightAnchor.constraint(equalToConstant: 1).isActive = true
        return box
    }
}
