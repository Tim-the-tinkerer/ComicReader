import AppKit
import UniformTypeIdentifiers
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var viewerController: ComicViewerWindowController?
    private var helpWindow: NSWindow?
    private var preferencesController: PreferencesWindowController?
    private var pendingOpenURLs: [URL] = []
    private let launchURLs = LaunchPathResolver.comicURLs(
        from: Array(CommandLine.arguments.dropFirst())
    )

    private static let didPromptMakeDefaultKey = "ComicReader.didPromptMakeDefault"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        // Register document types + AppIcon so Finder can show our icon for .cbz / .cb7.
        DefaultHandler.registerWithLaunchServices()
        setupMenus()

        let controller = ComicViewerWindowController()
        if let window = controller.window as? ComicReaderWindow {
            window.comicController = controller
        }
        viewerController = controller
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)

        let urlsToOpen = launchURLs + pendingOpenURLs
        pendingOpenURLs.removeAll()
        if let url = urlsToOpen.first {
            // Defer open until after launch finishes so password sheets can key properly.
            DispatchQueue.main.async {
                controller.openComic(at: url)
            }
        }

        // First-run + optional silent update check after the main window is up.
        // Run after any launch-file password prompt would have been scheduled.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            self?.maybeShowFirstRunDefaultPrompt()
            self?.maybeCheckForUpdatesOnLaunch()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let comicURLs = urls.filter { ComicFormat.detect(url: $0) != nil }
        guard let url = comicURLs.first else { return }

        if let controller = viewerController {
            controller.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async {
                controller.openComic(at: url)
            }
        } else {
            pendingOpenURLs.append(url)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let action = menuItem.action else { return true }

        switch action {
        case #selector(openComic(_:)):
            return viewerController != nil
        case #selector(makeDefaultHandler(_:)):
            // Keep enabled so the user can re-apply after moving the app, or inspect status.
            menuItem.state = DefaultHandler.currentStatus().isDefaultForAll ? .on : .off
            return DefaultHandler.isRunningAsAppBundle
        case #selector(setFitPage(_:)),
             #selector(setFitWidth(_:)),
             #selector(setFitHeight(_:)),
             #selector(setFitOriginal(_:)):
            guard let viewer = viewerController else { return false }
            let selected: PageFitMode
            switch action {
            case #selector(setFitPage(_:)): selected = .fitPage
            case #selector(setFitWidth(_:)): selected = .fitWidth
            case #selector(setFitHeight(_:)): selected = .fitHeight
            default: selected = .original
            }
            menuItem.state = viewer.currentFitMode == selected ? .on : .off
            return true
        case #selector(zoomIn(_:)),
             #selector(zoomOut(_:)),
             #selector(resetZoom(_:)):
            return viewerController != nil
        case #selector(toggleTwoPageSpread(_:)):
            guard let viewer = viewerController else { return false }
            menuItem.state = viewer.isTwoPageSpread ? .on : .off
            return true
        case #selector(toggleCoverIsSinglePage(_:)):
            guard let viewer = viewerController else { return false }
            menuItem.state = viewer.isCoverSinglePage ? .on : .off
            // Cover option only applies in two-page mode.
            return viewer.isTwoPageSpread
        case #selector(goToPage(_:)):
            return viewerController?.hasOpenComic == true
        case #selector(toggleThumbnailStrip(_:)):
            guard let viewer = viewerController else { return false }
            menuItem.state = viewer.isThumbnailStripVisible ? .on : .off
            return true
        case #selector(toggleChromeVisible(_:)):
            guard let viewer = viewerController else { return false }
            menuItem.title = viewer.isChromeVisible ? "Hide Controls" : "Show Controls"
            return true
        case #selector(toggleAutoHideChrome(_:)):
            guard let viewer = viewerController else { return false }
            menuItem.state = viewer.isAutoHideChromeEnabled ? .on : .off
            return true
        case #selector(toggleFullScreenMode(_:)):
            return viewerController != nil
        case #selector(showPreferences(_:)),
             #selector(checkForUpdates(_:)):
            return true
        default:
            return true
        }
    }

    private func setupMenus() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenuItem.submenu = appMenu
        appMenu.addItem(delegateMenuItem(
            title: "About ComicReader",
            action: #selector(showAbout(_:))
        ))
        appMenu.addItem(delegateMenuItem(
            title: "Preferences…",
            action: #selector(showPreferences(_:)),
            keyEquivalent: ","
        ))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(delegateMenuItem(
            title: "Check for Updates…",
            action: #selector(checkForUpdates(_:))
        ))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(
            withTitle: "Hide ComicReader",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        appMenu.addItem(
            withTitle: "Hide Others",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        ).keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(
            withTitle: "Quit ComicReader",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )

        let fileMenuItem = NSMenuItem()
        fileMenuItem.title = "File"
        mainMenu.addItem(fileMenuItem)

        let fileMenu = NSMenu(title: "File")
        fileMenuItem.submenu = fileMenu
        fileMenu.addItem(delegateMenuItem(
            title: "Open…",
            action: #selector(openComic(_:)),
            keyEquivalent: "o"
        ))
        fileMenu.addItem(delegateMenuItem(
            title: "Make Default for Comic Files",
            action: #selector(makeDefaultHandler(_:))
        ))
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(
            withTitle: "Close Window",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )

        let viewMenuItem = NSMenuItem()
        viewMenuItem.title = "View"
        mainMenu.addItem(viewMenuItem)

        let viewMenu = NSMenu(title: "View")
        viewMenuItem.submenu = viewMenu
        viewMenu.addItem(delegateMenuItem(
            title: "Fit Page",
            action: #selector(setFitPage(_:)),
            keyEquivalent: "0"
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Fit Width",
            action: #selector(setFitWidth(_:)),
            keyEquivalent: "1"
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Fit Height",
            action: #selector(setFitHeight(_:)),
            keyEquivalent: "2"
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Actual Size",
            action: #selector(setFitOriginal(_:)),
            keyEquivalent: "3"
        ))
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(delegateMenuItem(
            title: "Zoom In",
            action: #selector(zoomIn(_:)),
            keyEquivalent: "+"
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Zoom Out",
            action: #selector(zoomOut(_:)),
            keyEquivalent: "-"
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Reset Zoom",
            action: #selector(resetZoom(_:)),
            keyEquivalent: "*"
        ))
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(delegateMenuItem(
            title: "Two-Page Spread",
            action: #selector(toggleTwoPageSpread(_:)),
            keyEquivalent: "t"
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Cover is Single Page",
            action: #selector(toggleCoverIsSinglePage(_:))
        ))
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(delegateMenuItem(
            title: "Thumbnail Strip",
            action: #selector(toggleThumbnailStrip(_:))
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Hide Controls",
            action: #selector(toggleChromeVisible(_:)),
            keyEquivalent: "."
        ))
        viewMenu.addItem(delegateMenuItem(
            title: "Auto-Hide Controls in Full Screen",
            action: #selector(toggleAutoHideChrome(_:))
        ))
        viewMenu.addItem(NSMenuItem.separator())
        let fullScreenItem = delegateMenuItem(
            title: "Enter Full Screen",
            action: #selector(toggleFullScreenMode(_:)),
            keyEquivalent: "f"
        )
        fullScreenItem.keyEquivalentModifierMask = [.command, .control]
        viewMenu.addItem(fullScreenItem)

        let goMenuItem = NSMenuItem()
        goMenuItem.title = "Go"
        mainMenu.addItem(goMenuItem)

        let goMenu = NSMenu(title: "Go")
        goMenuItem.submenu = goMenu
        goMenu.addItem(delegateMenuItem(
            title: "Go to Page…",
            action: #selector(goToPage(_:)),
            keyEquivalent: "g"
        ))

        let helpMenuItem = NSMenuItem()
        helpMenuItem.title = "Help"
        mainMenu.addItem(helpMenuItem)

        let helpMenu = NSMenu(title: "Help")
        helpMenuItem.submenu = helpMenu
        let helpItem = delegateMenuItem(
            title: "ComicReader Help",
            action: #selector(showHelp(_:))
        )
        helpItem.keyEquivalent = "/"
        helpItem.keyEquivalentModifierMask = [.command, .shift]
        helpMenu.addItem(helpItem)

        NSApp.helpMenu = helpMenu
        NSApp.mainMenu = mainMenu
    }

    private func delegateMenuItem(
        title: String,
        action: Selector,
        keyEquivalent: String = ""
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    @objc func openComic(_ sender: Any?) {
        viewerController?.openComicPanel()
    }

    @objc func setFitPage(_ sender: Any?) {
        viewerController?.setFitMode(.fitPage)
    }

    @objc func setFitWidth(_ sender: Any?) {
        viewerController?.setFitMode(.fitWidth)
    }

    @objc func setFitHeight(_ sender: Any?) {
        viewerController?.setFitMode(.fitHeight)
    }

    @objc func setFitOriginal(_ sender: Any?) {
        viewerController?.setFitMode(.original)
    }

    @objc func zoomIn(_ sender: Any?) {
        viewerController?.zoomIn(sender)
    }

    @objc func zoomOut(_ sender: Any?) {
        viewerController?.zoomOut(sender)
    }

    @objc func resetZoom(_ sender: Any?) {
        viewerController?.resetZoom(sender)
    }

    @objc func toggleTwoPageSpread(_ sender: Any?) {
        viewerController?.toggleTwoPageSpread(sender)
    }

    @objc func toggleCoverIsSinglePage(_ sender: Any?) {
        viewerController?.toggleCoverIsSinglePage(sender)
    }

    @objc func goToPage(_ sender: Any?) {
        viewerController?.goToPage(sender)
    }

    @objc func toggleThumbnailStrip(_ sender: Any?) {
        viewerController?.toggleThumbnailStrip(sender)
    }

    @objc func toggleChromeVisible(_ sender: Any?) {
        viewerController?.toggleChromeVisible(sender)
    }

    @objc func toggleAutoHideChrome(_ sender: Any?) {
        viewerController?.toggleAutoHideChrome(sender)
    }

    @objc func toggleFullScreenMode(_ sender: Any?) {
        viewerController?.toggleFullScreenMode(sender)
    }

    // MARK: - First run / defaults / preferences / updates

    private func maybeShowFirstRunDefaultPrompt() {
        guard DefaultHandler.isRunningAsAppBundle else { return }
        guard !UserDefaults.standard.bool(forKey: Self.didPromptMakeDefaultKey) else { return }

        // Don't ask again even if the user declines.
        UserDefaults.standard.set(true, forKey: Self.didPromptMakeDefaultKey)

        let status = DefaultHandler.currentStatus()
        if status.isDefaultForAll { return }

        let alert = NSAlert()
        alert.messageText = "Make ComicReader Default for CBZ/CB7?"
        alert.informativeText = """
        Use ComicReader when you double-click .cbz and .cb7 files in Finder?

        Current handlers:
        \(status.details.joined(separator: "\n"))

        You can change this later in Preferences or File → Make Default for Comic Files.
        """
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Make Default")
        alert.addButton(withTitle: "Not Now")

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        applyMakeDefault(showAlreadyDefaultAlert: false)
    }

    private func maybeCheckForUpdatesOnLaunch() {
        guard UpdateChecker.checkOnLaunch, UpdateChecker.feedURL != nil else { return }
        UpdateChecker.check { result in
            // Only interrupt the user when something is actually available.
            if case .updateAvailable = result {
                UpdateChecker.present(result: result)
            }
        }
    }

    @objc func showPreferences(_ sender: Any?) {
        if preferencesController == nil {
            let prefs = PreferencesWindowController()
            prefs.onMakeDefault = { [weak self] in
                self?.applyMakeDefault(showAlreadyDefaultAlert: true)
            }
            prefs.onCheckUpdates = { [weak self] in
                self?.checkForUpdates(nil)
            }
            preferencesController = prefs
        }
        preferencesController?.reload()
        preferencesController?.showWindow(nil)
        preferencesController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func checkForUpdates(_ sender: Any?) {
        UpdateChecker.check { [weak self] result in
            UpdateChecker.present(result: result)
            self?.preferencesController?.reload()
        }
    }

    @objc func makeDefaultHandler(_ sender: Any?) {
        applyMakeDefault(showAlreadyDefaultAlert: true)
    }

    private func applyMakeDefault(showAlreadyDefaultAlert: Bool) {
        let status = DefaultHandler.currentStatus()

        if status.isDefaultForAll {
            guard showAlreadyDefaultAlert else { return }
            let alert = NSAlert()
            alert.messageText = "Already the Default"
            alert.informativeText = """
            ComicReader is already the default app for CBZ and CB7 files, and supplies the document icon for those archives.

            \(status.details.joined(separator: "\n"))

            Double-click a .cbz or .cb7 file in Finder to open it here. If icons look stale, reopen the Finder window or log out and back in.
            """
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            alert.runModal()
            preferencesController?.reload()
            return
        }

        if showAlreadyDefaultAlert {
            let confirm = NSAlert()
            confirm.messageText = "Make ComicReader the Default?"
            confirm.informativeText = """
            ComicReader will open .cbz and .cb7 files when you double-click them in Finder, and Finder will use the ComicReader icon for those archives.

            Current handlers:
            \(status.details.joined(separator: "\n"))
            """
            confirm.alertStyle = .informational
            confirm.addButton(withTitle: "Make Default")
            confirm.addButton(withTitle: "Cancel")
            guard confirm.runModal() == .alertFirstButtonReturn else { return }
        }

        DefaultHandler.makeDefault { [weak self] result in
            let alert = NSAlert()
            switch result {
            case .success:
                let updated = DefaultHandler.currentStatus()
                if updated.isDefaultForAll {
                    alert.messageText = "Default Updated"
                    alert.informativeText = """
                    ComicReader is now the default app for CBZ and CB7 files.

                    Finder will show the ComicReader icon for those archives (you may need to reopen the folder if icons don’t refresh immediately).

                    \(updated.details.joined(separator: "\n"))
                    """
                    alert.alertStyle = .informational
                } else {
                    alert.messageText = "Partially Updated"
                    alert.informativeText = """
                    macOS accepted the request, but some types still use another app.

                    \(updated.details.joined(separator: "\n"))

                    You can also right-click a file → Get Info → Open with → Change All…
                    """
                    alert.alertStyle = .warning
                }
            case .failure(let error):
                alert.messageText = "Could Not Set Default"
                alert.informativeText = """
                \(error.localizedDescription)

                You can set the default (and icon association) manually:
                1. Select a .cbz or .cb7 file in Finder
                2. File → Get Info
                3. Open with → ComicReader → Change All…
                """
                alert.alertStyle = .warning
            }
            alert.addButton(withTitle: "OK")
            alert.runModal()
            self?.preferencesController?.reload()
        }
    }

    @objc func showAbout(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let status = DefaultHandler.currentStatus()
        let handlerBlock = status.details.joined(separator: "\n")
        let defaultLine = status.isDefaultForAll
            ? "Default app: ComicReader for CBZ & CB7"
            : "Default app: not fully set (see Preferences)"

        let credits = """
        A lightweight comic book reader for macOS.
        Supports CBZ, CB7, and PDF comics.

        \(defaultLine)
        \(handlerBlock)

        Preferences… for handler status and updates.
        """

        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "ComicReader",
            .applicationVersion: version,
            .version: build,
            .credits: NSAttributedString(
                string: credits,
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11),
                    .foregroundColor: NSColor.labelColor
                ]
            )
        ])
    }

    @objc func showHelp(_ sender: Any?) {
        if let existing = helpWindow, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        guard let helpURL = Bundle.main.url(forResource: "Help", withExtension: "html") else {
            let alert = NSAlert()
            alert.messageText = "Help Unavailable"
            alert.informativeText = "The help file could not be found in the app bundle."
            alert.runModal()
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 620),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ComicReader Help"
        window.center()
        window.setFrameAutosaveName("ComicReaderHelpWindow")
        window.animationBehavior = .none
        window.isReleasedWhenClosed = false
        window.delegate = self

        let webView = WKWebView(frame: window.contentView!.bounds)
        webView.autoresizingMask = [.width, .height]

        if let html = try? String(contentsOf: helpURL, encoding: .utf8) {
            webView.loadHTMLString(html, baseURL: helpURL.deletingLastPathComponent())
        } else {
            webView.loadFileURL(helpURL, allowingReadAccessTo: helpURL.deletingLastPathComponent())
        }

        window.contentView?.addSubview(webView)

        if let closeButton = window.standardWindowButton(.closeButton) {
            closeButton.target = self
            closeButton.action = #selector(closeHelpWindow(_:))
        }

        helpWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func closeHelpWindow(_ sender: Any?) {
        helpWindow?.orderOut(nil)
        helpWindow?.close()
        helpWindow = nil
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === helpWindow else { return }
        helpWindow = nil
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()