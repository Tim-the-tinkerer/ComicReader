import AppKit

/// Simple Preferences window: default-handler status + updates.
final class PreferencesWindowController: NSWindowController {
    private let handlerStatusLabel = NSTextField(wrappingLabelWithString: "")
    private let feedURLField = NSTextField(string: "")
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
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 420),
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
        let feedLabel = NSTextField(labelWithString: "Update feed URL")
        feedLabel.font = .systemFont(ofSize: 12, weight: .medium)

        feedURLField.placeholderString = "https://example.com/comicreader/appcast.json"
        feedURLField.lineBreakMode = .byTruncatingMiddle
        feedURLField.target = self
        feedURLField.action = #selector(feedURLEdited)

        checkOnLaunchButton.target = self
        checkOnLaunchButton.action = #selector(checkOnLaunchToggled)
        checkUpdatesButton.bezelStyle = .rounded
        checkUpdatesButton.target = self
        checkUpdatesButton.action = #selector(checkUpdatesClicked)

        let note = NSTextField(wrappingLabelWithString: """
        Default source: GitHub Releases (Tim-the-tinkerer/ComicReader). Leave the URL empty to use that. Optional: paste a custom JSON appcast URL to override.
        """)
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            handlerTitle,
            handlerStatusLabel,
            handlerButtons,
            NSBox.separator(),
            updatesTitle,
            feedLabel,
            feedURLField,
            checkOnLaunchButton,
            checkUpdatesButton,
            note
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Full-width fields
        feedURLField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        handlerStatusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        note.setContentHuggingPriority(.defaultLow, for: .horizontal)

        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
            feedURLField.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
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

        if let url = UserDefaults.standard.string(forKey: UpdateChecker.feedURLDefaultsKey), !url.isEmpty {
            feedURLField.stringValue = url
        } else if let plist = Bundle.main.object(forInfoDictionaryKey: UpdateChecker.infoPlistFeedKey) as? String,
                  !plist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            feedURLField.stringValue = plist
            feedURLField.placeholderString = "Using Info.plist value (edit to override)"
        } else {
            feedURLField.stringValue = ""
            feedURLField.placeholderString = "Default: GitHub Releases (Tim-the-tinkerer/ComicReader)"
        }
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

    @objc private func feedURLEdited() {
        let text = feedURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            UserDefaults.standard.removeObject(forKey: UpdateChecker.feedURLDefaultsKey)
        } else {
            UserDefaults.standard.set(text, forKey: UpdateChecker.feedURLDefaultsKey)
        }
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
