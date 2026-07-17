import AppKit
import UniformTypeIdentifiers
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private var viewerController: ComicViewerWindowController?
    private var helpWindow: NSWindow?
    private var pendingOpenURLs: [URL] = []
    private let launchURLs = LaunchPathResolver.comicURLs(
        from: Array(CommandLine.arguments.dropFirst())
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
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
            controller.openComic(at: url)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let comicURLs = urls.filter { ComicFormat.detect(url: $0) != nil }
        guard let url = comicURLs.first else { return }

        if let controller = viewerController {
            controller.openComic(at: url)
            controller.showWindow(nil)
            NSApp.activate(ignoringOtherApps: true)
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
        fileMenu.addItem(NSMenuItem.separator())
        fileMenu.addItem(
            withTitle: "Close Window",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )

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

    @objc func showAbout(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.2"
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "ComicReader",
            .applicationVersion: version,
            .credits: NSAttributedString(
                string: "A lightweight comic book reader for macOS.\nSupports CBZ and CB7 archives."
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