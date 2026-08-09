import AppKit
import UniformTypeIdentifiers

// MARK: - Fit modes

enum PageFitMode: String, CaseIterable {
    case fitPage
    case fitWidth
    case fitHeight
    case original

    static let defaultsKey = "ComicReader.pageFitMode"
    static let `default`: PageFitMode = .fitPage

    var title: String {
        switch self {
        case .fitPage: return "Fit Page"
        case .fitWidth: return "Fit Width"
        case .fitHeight: return "Fit Height"
        case .original: return "Actual Size"
        }
    }

    var statusLabel: String {
        switch self {
        case .fitPage: return "Fit Page"
        case .fitWidth: return "Fit Width"
        case .fitHeight: return "Fit Height"
        case .original: return "Actual Size"
        }
    }

    static func loadSaved() -> PageFitMode {
        guard let raw = UserDefaults.standard.string(forKey: defaultsKey),
              let mode = PageFitMode(rawValue: raw) else {
            return .default
        }
        return mode
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }

    func scale(imageSize: NSSize, containerSize: NSSize) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 1 }
        guard containerSize.width > 0, containerSize.height > 0 else { return 1 }

        switch self {
        case .fitPage:
            return min(
                containerSize.width / imageSize.width,
                containerSize.height / imageSize.height
            )
        case .fitWidth:
            return containerSize.width / imageSize.width
        case .fitHeight:
            return containerSize.height / imageSize.height
        case .original:
            return 1
        }
    }

    static func fillScale(imageSize: NSSize, containerSize: NSSize) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0 else { return 1 }
        guard containerSize.width > 0, containerSize.height > 0 else { return 1 }
        return max(
            containerSize.width / imageSize.width,
            containerSize.height / imageSize.height
        )
    }
}

// MARK: - Zoom limits

enum PageZoom {
    static let minimum: CGFloat = 0.25
    static let maximum: CGFloat = 8.0
    static let step: CGFloat = 1.25

    static func clamp(_ value: CGFloat) -> CGFloat {
        Swift.min(maximum, Swift.max(minimum, value))
    }
}

// MARK: - Spread / two-page layout

enum SpreadLayout {
    static let twoPageKey = "ComicReader.twoPageSpread"
    static let coverSingleKey = "ComicReader.coverIsSinglePage"

    static var twoPageEnabled: Bool {
        get { UserDefaults.standard.object(forKey: twoPageKey) as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: twoPageKey) }
    }

    static var coverIsSinglePage: Bool {
        get { UserDefaults.standard.object(forKey: coverSingleKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: coverSingleKey) }
    }

    /// Resolves which archive indices to show. `primary` is always set; `secondary` is the right page of a spread.
    static func pages(
        at index: Int,
        pageCount: Int,
        twoPage: Bool,
        coverSingle: Bool
    ) -> (primary: Int, secondary: Int?) {
        guard pageCount > 0 else { return (0, nil) }
        let clamped = min(max(0, index), pageCount - 1)

        if !twoPage {
            return (clamped, nil)
        }

        if coverSingle {
            if clamped == 0 {
                return (0, nil)
            }
            // After cover: pairs (1,2), (3,4), …
            var left = clamped
            if left % 2 == 0 {
                left -= 1
            }
            left = max(1, left)
            let right = left + 1 < pageCount ? left + 1 : nil
            return (left, right)
        }

        // Pairs (0,1), (2,3), …
        let left = clamped - (clamped % 2)
        let right = left + 1 < pageCount ? left + 1 : nil
        return (left, right)
    }

    /// Snap any index to the left/primary index of its spread.
    static func snapToPrimary(
        index: Int,
        pageCount: Int,
        twoPage: Bool,
        coverSingle: Bool
    ) -> Int {
        pages(at: index, pageCount: pageCount, twoPage: twoPage, coverSingle: coverSingle).primary
    }

    static func canGoPrevious(primary: Int) -> Bool {
        primary > 0
    }

    static func canGoNext(primary: Int, secondary: Int?, pageCount: Int) -> Bool {
        if let secondary {
            return secondary + 1 < pageCount
        }
        return primary + 1 < pageCount
    }

    static func previousPrimary(
        primary: Int,
        twoPage: Bool,
        coverSingle: Bool
    ) -> Int {
        guard primary > 0 else { return 0 }
        if !twoPage {
            return primary - 1
        }
        if coverSingle {
            if primary == 1 { return 0 }
            return max(1, primary - 2)
        }
        return max(0, primary - 2)
    }

    static func nextPrimary(
        primary: Int,
        secondary: Int?,
        pageCount: Int,
        twoPage: Bool
    ) -> Int? {
        if !twoPage {
            let next = primary + 1
            return next < pageCount ? next : nil
        }
        if let secondary {
            let next = secondary + 1
            return next < pageCount ? next : nil
        }
        let next = primary + 1
        return next < pageCount ? next : nil
    }

    /// Build a single image: one page, or left|right side-by-side at matched height.
    static func compose(left: NSImage, right: NSImage?) -> NSImage {
        guard let right else { return left }

        let leftSize = left.size
        let rightSize = right.size
        guard leftSize.width > 0, leftSize.height > 0,
              rightSize.width > 0, rightSize.height > 0 else {
            return left
        }

        let targetHeight = max(leftSize.height, rightSize.height)
        let leftWidth = leftSize.width * (targetHeight / leftSize.height)
        let rightWidth = rightSize.width * (targetHeight / rightSize.height)
        let gap: CGFloat = 2
        let totalWidth = leftWidth + gap + rightWidth
        let canvasSize = NSSize(width: totalWidth, height: targetHeight)

        // 2× pixel buffer for sharper spreads on Retina displays.
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int((canvasSize.width * scale).rounded(.up))),
            pixelsHigh: max(1, Int((canvasSize.height * scale).rounded(.up))),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return left
        }
        rep.size = canvasSize

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSColor.black.setFill()
        NSRect(origin: .zero, size: canvasSize).fill()

        let leftRect = NSRect(x: 0, y: 0, width: leftWidth, height: targetHeight)
        let rightRect = NSRect(x: leftWidth + gap, y: 0, width: rightWidth, height: targetHeight)
        left.draw(in: leftRect, from: .zero, operation: .copy, fraction: 1.0)
        right.draw(in: rightRect, from: .zero, operation: .copy, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: canvasSize)
        image.addRepresentation(rep)
        return image
    }
}

// MARK: - Window controller

final class ComicViewerWindowController: NSWindowController, NSWindowDelegate {
    private let scrollView = NSScrollView()
    private let pageView = ComicPageView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let previousButton = NSButton(title: "Previous", target: nil, action: nil)
    private let nextButton = NSButton(title: "Next", target: nil, action: nil)
    private let openButton = NSButton(title: "Open…", target: nil, action: nil)
    private let fitPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let pageSlider = NSSlider()
    private let pageSliderLabel = NSTextField(labelWithString: "")
    private let thumbnailStrip = ThumbnailStripView()
    private let toolbarStack = NSStackView()
    private let sliderRow = NSStackView()

    private var toolbarTopConstraint: NSLayoutConstraint?
    private var dropTopToToolbarConstraint: NSLayoutConstraint?
    private var dropTopToContentConstraint: NSLayoutConstraint?
    private var dropBottomToSliderConstraint: NSLayoutConstraint?
    private var dropBottomToStatusConstraint: NSLayoutConstraint?
    private var sliderBottomToStripConstraint: NSLayoutConstraint?
    private var sliderBottomToStatusConstraint: NSLayoutConstraint?
    private var stripHeightConstraint: NSLayoutConstraint?
    private var stripBottomToStatusConstraint: NSLayoutConstraint?

    private var archive: (any ComicArchive)?
    private var currentFileURL: URL?
    /// Primary (left / single) page index in the archive.
    private var currentPageIndex = 0
    private var isLoadingPage = false
    private var loadGeneration = 0
    private var scrollAccumulator: CGFloat = 0
    private let scrollThreshold: CGFloat = 12
    private var isUpdatingSlider = false
    /// Suppresses fit/spread didSet side effects while restoring a bookmark.
    private var isRestoringSession = false
    private var savePositionWorkItem: DispatchWorkItem?
    private var idleHideWorkItem: DispatchWorkItem?
    private var chromeVisible = true
    private var isInFullScreen = false
    private var trackingArea: NSTrackingArea?
    private var dropBottomToContentConstraint: NSLayoutConstraint?
    private var statusHeightConstraint: NSLayoutConstraint?
    private var toolbarHeightConstraint: NSLayoutConstraint?
    private var sliderHeightConstraint: NSLayoutConstraint?

    private static let thumbnailsVisibleKey = "ComicReader.showThumbnailStrip"
    private static let autoHideChromeKey = "ComicReader.autoHideChromeInFullScreen"

    private var showThumbnailStrip: Bool = {
        UserDefaults.standard.object(forKey: ComicViewerWindowController.thumbnailsVisibleKey) as? Bool ?? true
    }() {
        didSet {
            UserDefaults.standard.set(showThumbnailStrip, forKey: Self.thumbnailsVisibleKey)
            applyChromeLayout()
        }
    }

    private var autoHideChromeInFullScreen: Bool = {
        UserDefaults.standard.object(forKey: ComicViewerWindowController.autoHideChromeKey) as? Bool ?? true
    }() {
        didSet {
            UserDefaults.standard.set(autoHideChromeInFullScreen, forKey: Self.autoHideChromeKey)
            if isInFullScreen {
                if autoHideChromeInFullScreen {
                    scheduleIdleChromeHide()
                } else {
                    setChromeVisible(true, animated: true)
                    cancelIdleChromeHide()
                }
            }
        }
    }

    private var zoomFactor: CGFloat = 1.0 {
        didSet {
            let clamped = PageZoom.clamp(zoomFactor)
            if clamped != zoomFactor {
                zoomFactor = clamped
                return
            }
            guard oldValue != zoomFactor else { return }
            if !isRestoringSession {
                updateStatusText()
            }
        }
    }

    private var pinchBaseZoom: CGFloat?

    private var fitMode: PageFitMode = PageFitMode.loadSaved() {
        didSet {
            guard oldValue != fitMode else { return }
            fitMode.save()
            if isRestoringSession {
                updateFitUI()
                return
            }
            zoomFactor = 1.0
            pinchBaseZoom = nil
            applyLayout(resetScroll: true)
            updateFitUI()
            updateStatusText()
        }
    }

    private var twoPageSpread: Bool = SpreadLayout.twoPageEnabled {
        didSet {
            guard oldValue != twoPageSpread else { return }
            SpreadLayout.twoPageEnabled = twoPageSpread
            if isRestoringSession {
                return
            }
            snapIndexToSpread()
            loadCurrentPage()
            updateStatusText()
        }
    }

    private var coverIsSinglePage: Bool = SpreadLayout.coverIsSinglePage {
        didSet {
            guard oldValue != coverIsSinglePage else { return }
            SpreadLayout.coverIsSinglePage = coverIsSinglePage
            if isRestoringSession {
                return
            }
            if twoPageSpread {
                snapIndexToSpread()
                loadCurrentPage()
            }
            updateStatusText()
        }
    }

    var currentFitMode: PageFitMode { fitMode }
    var currentZoomFactor: CGFloat { zoomFactor }
    var isZoomed: Bool { abs(zoomFactor - 1.0) > 0.02 }
    var isTwoPageSpread: Bool { twoPageSpread }
    var isCoverSinglePage: Bool { coverIsSinglePage }
    var isThumbnailStripVisible: Bool { showThumbnailStrip }
    var isAutoHideChromeEnabled: Bool { autoHideChromeInFullScreen }
    var isChromeVisible: Bool { chromeVisible }
    var hasOpenComic: Bool { archive != nil }

    private var usesScrollForPageTurn: Bool {
        fitMode == .fitPage && !isZoomed
    }

    convenience init() {
        let window = ComicReaderWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 1280),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ComicReader"
        window.minSize = NSSize(width: 480, height: 640)
        window.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        window.isRestorable = false
        window.collectionBehavior.insert(.fullScreenPrimary)

        self.init(window: window)
        window.delegate = self
        setupUI()
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.allowsMagnification = false
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .black
        scrollView.documentView = pageView
        if #available(macOS 11.0, *) {
            scrollView.scrollerStyle = .overlay
        }

        pageView.controller = self
        pageView.fitMode = fitMode
        pageView.zoomFactor = zoomFactor

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.alignment = .center
        statusLabel.lineBreakMode = .byTruncatingMiddle

        for button in [previousButton, nextButton, openButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.bezelStyle = .rounded
            button.target = self
        }
        previousButton.action = #selector(showPreviousPage)
        nextButton.action = #selector(showNextPage)
        openButton.action = #selector(openComicPanel)

        fitPopup.translatesAutoresizingMaskIntoConstraints = false
        fitPopup.target = self
        fitPopup.action = #selector(fitPopupChanged(_:))
        fitPopup.autoenablesItems = false
        for mode in PageFitMode.allCases {
            fitPopup.addItem(withTitle: mode.title)
            fitPopup.lastItem?.representedObject = mode.rawValue
        }
        fitPopup.setContentHuggingPriority(.defaultHigh, for: .horizontal)

        toolbarStack.translatesAutoresizingMaskIntoConstraints = false
        toolbarStack.orientation = .horizontal
        toolbarStack.spacing = 12
        toolbarStack.alignment = .centerY
        toolbarStack.setViews([previousButton, nextButton, openButton, fitPopup], in: .leading)

        pageSlider.translatesAutoresizingMaskIntoConstraints = false
        pageSlider.minValue = 1
        pageSlider.maxValue = 1
        pageSlider.doubleValue = 1
        pageSlider.isEnabled = false
        pageSlider.target = self
        pageSlider.action = #selector(pageSliderChanged(_:))
        pageSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)

        pageSliderLabel.translatesAutoresizingMaskIntoConstraints = false
        pageSliderLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        pageSliderLabel.textColor = .secondaryLabelColor
        pageSliderLabel.stringValue = "—"
        pageSliderLabel.setContentHuggingPriority(.required, for: .horizontal)

        sliderRow.translatesAutoresizingMaskIntoConstraints = false
        sliderRow.orientation = .horizontal
        sliderRow.spacing = 10
        sliderRow.alignment = .centerY
        sliderRow.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        sliderRow.setViews([pageSliderLabel, pageSlider], in: .leading)

        thumbnailStrip.translatesAutoresizingMaskIntoConstraints = false
        thumbnailStrip.onSelectPage = { [weak self] index in
            self?.jumpToPageIndex(index)
        }

        let dropView = ComicDropView()
        dropView.translatesAutoresizingMaskIntoConstraints = false
        dropView.onDrop = { [weak self] url in
            // Defer so drop tracking ends before a password sheet appears.
            DispatchQueue.main.async {
                self?.openComic(at: url)
            }
        }
        dropView.onMouseActivity = { [weak self] in self?.noteUserActivity() }

        contentView.addSubview(toolbarStack)
        contentView.addSubview(dropView)
        dropView.addSubview(scrollView)
        contentView.addSubview(sliderRow)
        contentView.addSubview(thumbnailStrip)
        contentView.addSubview(statusLabel)

        let toolbarTop = toolbarStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12)
        let dropTopToolbar = dropView.topAnchor.constraint(equalTo: toolbarStack.bottomAnchor, constant: 12)
        let dropTopContent = dropView.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 0)
        dropTopContent.isActive = false
        let dropBottomSlider = dropView.bottomAnchor.constraint(equalTo: sliderRow.topAnchor, constant: -8)
        let dropBottomStatus = dropView.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -12)
        dropBottomStatus.isActive = false
        let dropBottomContent = dropView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: 0)
        dropBottomContent.isActive = false
        let sliderBottomStrip = sliderRow.bottomAnchor.constraint(equalTo: thumbnailStrip.topAnchor, constant: -4)
        let sliderBottomStatus = sliderRow.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -8)
        sliderBottomStatus.isActive = false
        let stripHeight = thumbnailStrip.heightAnchor.constraint(equalToConstant: 80)
        let stripBottom = thumbnailStrip.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -8)
        let toolbarHeight = toolbarStack.heightAnchor.constraint(equalToConstant: 0)
        toolbarHeight.isActive = false
        let sliderHeight = sliderRow.heightAnchor.constraint(equalToConstant: 0)
        sliderHeight.isActive = false
        let statusHeight = statusLabel.heightAnchor.constraint(equalToConstant: 0)
        statusHeight.isActive = false

        toolbarTopConstraint = toolbarTop
        dropTopToToolbarConstraint = dropTopToolbar
        dropTopToContentConstraint = dropTopContent
        dropBottomToSliderConstraint = dropBottomSlider
        dropBottomToStatusConstraint = dropBottomStatus
        dropBottomToContentConstraint = dropBottomContent
        sliderBottomToStripConstraint = sliderBottomStrip
        sliderBottomToStatusConstraint = sliderBottomStatus
        stripHeightConstraint = stripHeight
        stripBottomToStatusConstraint = stripBottom
        toolbarHeightConstraint = toolbarHeight
        sliderHeightConstraint = sliderHeight
        statusHeightConstraint = statusHeight

        NSLayoutConstraint.activate([
            toolbarTop,
            toolbarStack.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),

            dropTopToolbar,
            dropView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            dropView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            dropBottomSlider,

            scrollView.topAnchor.constraint(equalTo: dropView.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: dropView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: dropView.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: dropView.bottomAnchor),

            sliderRow.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            sliderRow.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            sliderBottomStrip,

            thumbnailStrip.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            thumbnailStrip.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            stripHeight,
            stripBottom,

            statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            statusLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollViewFrameDidChange(_:)),
            name: NSView.frameDidChangeNotification,
            object: scrollView
        )
        scrollView.postsFrameChangedNotifications = true

        updateTrackingAreasForChrome()
        updateNavigationState()
        updateFitUI()
        applyChromeLayout()
        applyLayout(resetScroll: true)
        showPlaceholder(message: "Open a .cbz, .cb7, or .pdf file to begin reading.")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        savePositionWorkItem?.cancel()
        idleHideWorkItem?.cancel()
    }

    // MARK: - Open / navigate

    func openComic(at url: URL) {
        // Persist the comic we are leaving (only if one is open).
        persistReadingPositionNow()

        // Open (and password-prompt) off the nested-sheet path so the dialog can take key focus.
        openArchiveAllowingPassword(url: url) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let opened):
                self.finishOpening(opened: opened, displayName: url.lastPathComponent)
            case .failure(ComicArchiveError.passwordCancelled):
                if self.archive == nil {
                    self.showPlaceholder(message: "Open a .cbz, .cb7, or .pdf file to begin reading.")
                }
            case .failure(let error):
                self.archive = nil
                self.currentFileURL = nil
                self.currentPageIndex = 0
                self.loadGeneration += 1
                self.thumbnailStrip.clear()
                self.updateNavigationState()
                self.showPlaceholder(message: "Open a .cbz, .cb7, or .pdf file to begin reading.")
                self.showError(error)
            }
        }
    }

    private func finishOpening(opened: any ComicArchive, displayName: String) {
        loadGeneration += 1
        isLoadingPage = false
        scrollAccumulator = 0
        pinchBaseZoom = nil

        archive = opened
        currentFileURL = opened.fileURL
        let lockMark = opened.isPasswordProtected ? " 🔒" : ""
        window?.title = "\(displayName)\(lockMark) — ComicReader"

        // Restore bookmark when path+mtime match (suppress didSet reloads).
        isRestoringSession = true
        if let saved = ReadingPositionStore.load(for: opened.fileURL) {
            if let mode = PageFitMode(rawValue: saved.fitMode) {
                fitMode = mode
            }
            twoPageSpread = saved.twoPageSpread
            coverIsSinglePage = saved.coverIsSinglePage
            currentPageIndex = min(max(0, saved.pageIndex), max(0, opened.pages.count - 1))
            zoomFactor = PageZoom.clamp(CGFloat(saved.zoomFactor))
            if let frameStr = saved.windowFrame {
                let frame = NSRectFromString(frameStr)
                if frame.width > 50, frame.height > 50, let window, !isInFullScreen {
                    window.setFrame(frame, display: true)
                }
            }
        } else {
            currentPageIndex = 0
            zoomFactor = 1.0
        }
        isRestoringSession = false

        snapIndexToSpread()
        updateFitUI()
        updateNavigationState()
        thumbnailStrip.reload(archive: opened, selectedPage: currentPageIndex)
        applyLayout(resetScroll: true)
        loadCurrentPage()
        noteUserActivity()
    }

    /// Open archive on a background queue; password UI always runs on the main thread
    /// as a window sheet (never nested inside another sheet’s completion).
    private func openArchiveAllowingPassword(
        url: URL,
        password: String? = nil,
        incorrectAttempt: Bool = false,
        completion: @escaping (Result<any ComicArchive, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let archive = try ComicArchiveFactory.open(url: url, password: password)
                DispatchQueue.main.async {
                    completion(.success(archive))
                }
            } catch let error as ComicArchiveError where error.isPasswordError {
                DispatchQueue.main.async {
                    guard let self else {
                        completion(.failure(ComicArchiveError.passwordCancelled))
                        return
                    }
                    let showIncorrect: Bool = {
                        if case .incorrectPassword = error { return true }
                        return password != nil || incorrectAttempt
                    }()
                    self.promptForArchivePassword(
                        fileName: url.lastPathComponent,
                        incorrectAttempt: showIncorrect
                    ) { entered in
                        guard let entered else {
                            completion(.failure(ComicArchiveError.passwordCancelled))
                            return
                        }
                        self.openArchiveAllowingPassword(
                            url: url,
                            password: entered,
                            incorrectAttempt: true,
                            completion: completion
                        )
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    /// Password sheet with a properly focused secure field (avoids broken nested runModal).
    private func promptForArchivePassword(
        fileName: String,
        incorrectAttempt: Bool,
        completion: @escaping (String?) -> Void
    ) {
        let alert = NSAlert()
        if incorrectAttempt {
            alert.messageText = "Incorrect Password"
            alert.informativeText = "The password for “\(fileName)” was not accepted. Try again."
        } else {
            alert.messageText = "Password Required"
            alert.informativeText = "“\(fileName)” is password-protected. Enter the password to open it."
        }
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Unlock")
        alert.addButton(withTitle: "Cancel")

        // Container gives the accessory a stable layout on modern macOS.
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 28))
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 2, width: 280, height: 24))
        field.placeholderString = "Password"
        field.isEditable = true
        field.isSelectable = true
        field.cell?.isScrollable = true
        field.usesSingleLineMode = true
        container.addSubview(field)
        alert.accessoryView = container

        // Ensure accessory is laid out before first-responder assignment.
        alert.layout()
        alert.window.initialFirstResponder = field

        let finish: (NSApplication.ModalResponse) -> Void = { response in
            if response == .alertFirstButtonReturn {
                completion(field.stringValue)
            } else {
                completion(nil)
            }
        }

        if let window, window.isVisible {
            // Sheet on the reader window — works after Open panel has fully dismissed.
            alert.beginSheetModal(for: window, completionHandler: finish)
            // Focus the field after the sheet is on screen.
            DispatchQueue.main.async {
                window.makeFirstResponder(field)
                field.selectText(nil)
            }
        } else {
            let response = alert.runModal()
            finish(response)
        }
    }

    @objc func openComicPanel() {
        guard let window else { return }

        let panel = NSOpenPanel()
        panel.title = "Open Comic"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let contentTypes = ComicDocumentType.all
        if contentTypes.isEmpty {
            panel.allowedFileTypes = ["cbz", "cb7", "pdf"]
        } else {
            panel.allowedContentTypes = contentTypes
        }
        panel.prompt = "Open"

        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            // Wait until the open sheet is fully torn down before any password sheet.
            DispatchQueue.main.async {
                self?.openComic(at: url)
            }
        }
    }

    private func currentSpread() -> (primary: Int, secondary: Int?) {
        let count = archive?.pages.count ?? 0
        return SpreadLayout.pages(
            at: currentPageIndex,
            pageCount: count,
            twoPage: twoPageSpread,
            coverSingle: coverIsSinglePage
        )
    }

    private func snapIndexToSpread() {
        guard let archive else { return }
        currentPageIndex = SpreadLayout.snapToPrimary(
            index: currentPageIndex,
            pageCount: archive.pages.count,
            twoPage: twoPageSpread,
            coverSingle: coverIsSinglePage
        )
    }

    @objc private func showPreviousPage() {
        guard archive != nil else { return }
        let spread = currentSpread()
        guard SpreadLayout.canGoPrevious(primary: spread.primary) else { return }
        currentPageIndex = SpreadLayout.previousPrimary(
            primary: spread.primary,
            twoPage: twoPageSpread,
            coverSingle: coverIsSinglePage
        )
        loadCurrentPage()
        noteUserActivity()
    }

    @objc private func showNextPage() {
        guard let archive else { return }
        let spread = currentSpread()
        guard let next = SpreadLayout.nextPrimary(
            primary: spread.primary,
            secondary: spread.secondary,
            pageCount: archive.pages.count,
            twoPage: twoPageSpread
        ) else { return }
        currentPageIndex = next
        loadCurrentPage()
        noteUserActivity()
    }

    /// Jump to a 0-based page index (snapped to spread primary when needed).
    func jumpToPageIndex(_ index: Int) {
        guard let archive else { return }
        let count = archive.pages.count
        guard count > 0 else { return }
        currentPageIndex = SpreadLayout.snapToPrimary(
            index: min(max(0, index), count - 1),
            pageCount: count,
            twoPage: twoPageSpread,
            coverSingle: coverIsSinglePage
        )
        loadCurrentPage()
        noteUserActivity()
    }

    @objc func goToPage(_ sender: Any?) {
        guard let archive else { return }
        let count = archive.pages.count
        guard count > 0 else { return }

        let alert = NSAlert()
        alert.messageText = "Go to Page"
        alert.informativeText = "Enter a page number (1–\(count))."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Go")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(string: "\(currentPageIndex + 1)")
        field.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
        field.placeholderString = "Page number"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        let response = alert.runModal()
        guard response == .alertFirstButtonReturn else { return }
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = Int(text), number >= 1, number <= count else {
            let err = NSAlert()
            err.messageText = "Invalid Page"
            err.informativeText = "Please enter a number between 1 and \(count)."
            err.runModal()
            return
        }
        jumpToPageIndex(number - 1)
    }

    @objc private func pageSliderChanged(_ sender: NSSlider) {
        guard !isUpdatingSlider, archive != nil else { return }
        let page = Int(sender.doubleValue.rounded()) - 1
        jumpToPageIndex(page)
    }

    // MARK: - Fit mode

    func setFitMode(_ mode: PageFitMode) {
        fitMode = mode
    }

    @objc private func fitPopupChanged(_ sender: NSPopUpButton) {
        guard let raw = sender.selectedItem?.representedObject as? String,
              let mode = PageFitMode(rawValue: raw) else { return }
        fitMode = mode
    }

    @objc func setFitPage(_ sender: Any?) { fitMode = .fitPage }
    @objc func setFitWidth(_ sender: Any?) { fitMode = .fitWidth }
    @objc func setFitHeight(_ sender: Any?) { fitMode = .fitHeight }
    @objc func setFitOriginal(_ sender: Any?) { fitMode = .original }

    // MARK: - Two-page spread

    @objc func toggleTwoPageSpread(_ sender: Any?) {
        twoPageSpread.toggle()
    }

    func setTwoPageSpread(_ enabled: Bool) {
        twoPageSpread = enabled
    }

    @objc func toggleCoverIsSinglePage(_ sender: Any?) {
        coverIsSinglePage.toggle()
    }

    func setCoverIsSinglePage(_ enabled: Bool) {
        coverIsSinglePage = enabled
    }

    // MARK: - Thumbnails / chrome / fullscreen

    @objc func toggleThumbnailStrip(_ sender: Any?) {
        showThumbnailStrip.toggle()
        if showThumbnailStrip, let archive {
            thumbnailStrip.reload(archive: archive, selectedPage: currentPageIndex)
        }
        noteUserActivity()
    }

    @objc func toggleAutoHideChrome(_ sender: Any?) {
        autoHideChromeInFullScreen.toggle()
    }

    @objc func toggleChromeVisible(_ sender: Any?) {
        setChromeVisible(!chromeVisible, animated: true)
        if chromeVisible {
            cancelIdleChromeHide()
        }
    }

    @objc func toggleFullScreenMode(_ sender: Any?) {
        window?.toggleFullScreen(sender)
    }

    func noteUserActivity() {
        guard isInFullScreen, autoHideChromeInFullScreen else { return }
        if !chromeVisible {
            setChromeVisible(true, animated: true)
        }
        scheduleIdleChromeHide()
    }

    private func scheduleIdleChromeHide() {
        cancelIdleChromeHide()
        guard isInFullScreen, autoHideChromeInFullScreen, chromeVisible else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.isInFullScreen, self.autoHideChromeInFullScreen else { return }
            self.setChromeVisible(false, animated: true)
        }
        idleHideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    private func cancelIdleChromeHide() {
        idleHideWorkItem?.cancel()
        idleHideWorkItem = nil
    }

    private func setChromeVisible(_ visible: Bool, animated: Bool) {
        chromeVisible = visible
        let apply = { [weak self] in
            self?.applyChromeLayout()
            self?.window?.contentView?.layoutSubtreeIfNeeded()
            self?.applyLayout(resetScroll: false)
        }
        if animated {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.2
                apply()
            }
        } else {
            apply()
        }
    }

    private func applyChromeLayout() {
        let showChrome = chromeVisible
        let showStrip = showChrome && showThumbnailStrip

        // isHidden alone does not remove views from Auto Layout — collapse chrome when hidden.
        toolbarStack.isHidden = !showChrome
        sliderRow.isHidden = !showChrome
        statusLabel.isHidden = !showChrome
        thumbnailStrip.isHidden = !showStrip

        toolbarHeightConstraint?.isActive = !showChrome
        sliderHeightConstraint?.isActive = !showChrome
        statusHeightConstraint?.isActive = !showChrome
        // Thumbnail strip already has a fixed height constraint; toggle it.
        stripHeightConstraint?.constant = showStrip ? 80 : 0
        stripHeightConstraint?.isActive = true

        dropTopToToolbarConstraint?.isActive = showChrome
        dropTopToContentConstraint?.isActive = !showChrome
        toolbarTopConstraint?.constant = showChrome ? 12 : 0

        if showChrome {
            dropBottomToContentConstraint?.isActive = false
            dropBottomToSliderConstraint?.isActive = true
            dropBottomToStatusConstraint?.isActive = false
            sliderBottomToStripConstraint?.isActive = showStrip
            sliderBottomToStatusConstraint?.isActive = !showStrip
            stripBottomToStatusConstraint?.isActive = showStrip
        } else {
            dropBottomToSliderConstraint?.isActive = false
            dropBottomToStatusConstraint?.isActive = false
            sliderBottomToStripConstraint?.isActive = false
            sliderBottomToStatusConstraint?.isActive = false
            stripBottomToStatusConstraint?.isActive = false
            dropBottomToContentConstraint?.isActive = true
        }
    }

    // MARK: - Window delegate / fullscreen

    func windowWillClose(_ notification: Notification) {
        persistReadingPositionNow()
    }

    func windowDidResize(_ notification: Notification) {
        schedulePersistReadingPosition()
        updateTrackingAreasForChrome()
    }

    func windowDidMove(_ notification: Notification) {
        schedulePersistReadingPosition()
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        isInFullScreen = true
        noteUserActivity()
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        isInFullScreen = false
        cancelIdleChromeHide()
        setChromeVisible(true, animated: true)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        updateTrackingAreasForChrome()
    }

    private func updateTrackingAreasForChrome() {
        guard let contentView = window?.contentView else { return }
        if let trackingArea {
            contentView.removeTrackingArea(trackingArea)
        }
        let options: NSTrackingArea.Options = [
            .activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect
        ]
        let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
        trackingArea = area
        contentView.addTrackingArea(area)
    }

    override func mouseMoved(with event: NSEvent) {
        noteUserActivity()
        super.mouseMoved(with: event)
    }

    override func mouseEntered(with event: NSEvent) {
        noteUserActivity()
        super.mouseEntered(with: event)
    }

    // MARK: - Position persistence

    private func schedulePersistReadingPosition() {
        savePositionWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.persistReadingPositionNow()
        }
        savePositionWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func persistReadingPositionNow() {
        guard let url = currentFileURL, archive != nil else { return }
        ReadingPositionStore.save(
            url: url,
            pageIndex: currentPageIndex,
            zoomFactor: zoomFactor,
            fitMode: fitMode,
            twoPageSpread: twoPageSpread,
            coverIsSinglePage: coverIsSinglePage,
            windowFrame: window?.frame
        )
    }

    // MARK: - Zoom

    @objc func zoomIn(_ sender: Any?) {
        zoom(by: PageZoom.step, anchorInWindow: nil)
    }

    @objc func zoomOut(_ sender: Any?) {
        zoom(by: 1.0 / PageZoom.step, anchorInWindow: nil)
    }

    @objc func resetZoom(_ sender: Any?) {
        setZoomFactor(1.0, anchorInDocument: nil)
    }

    func handleMagnify(_ event: NSEvent) {
        guard pageView.pageImage != nil else { return }

        if event.phase == .began || pinchBaseZoom == nil {
            pinchBaseZoom = zoomFactor
        }

        let base = pinchBaseZoom ?? zoomFactor
        let next = PageZoom.clamp(base * (1.0 + event.magnification))
        let anchor = pageView.convert(event.locationInWindow, from: nil)
        setZoomFactor(next, anchorInDocument: anchor)

        if event.phase == .ended || event.phase == .cancelled {
            pinchBaseZoom = nil
        }
    }

    func toggleFitFill(at documentPoint: NSPoint) {
        guard let image = pageView.pageImage else { return }
        let imageSize = image.size
        let container = visibleContainerSize()
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        let base = fitMode.scale(imageSize: imageSize, containerSize: container)
        guard base > 0 else { return }
        let fill = PageFitMode.fillScale(imageSize: imageSize, containerSize: container)
        let fillZoom = PageZoom.clamp(fill / base)

        if isZoomed {
            setZoomFactor(1.0, anchorInDocument: documentPoint)
        } else {
            let target = fillZoom > 1.05 ? fillZoom : 2.0
            setZoomFactor(target, anchorInDocument: documentPoint)
        }
    }

    private func zoom(by factor: CGFloat, anchorInWindow: NSPoint?) {
        let anchorDoc: NSPoint?
        if let anchorInWindow {
            anchorDoc = pageView.convert(anchorInWindow, from: nil)
        } else {
            let visible = scrollView.contentView.bounds
            anchorDoc = NSPoint(x: visible.midX, y: visible.midY)
        }
        setZoomFactor(PageZoom.clamp(zoomFactor * factor), anchorInDocument: anchorDoc)
    }

    private func setZoomFactor(_ newZoom: CGFloat, anchorInDocument: NSPoint?) {
        let oldZoom = zoomFactor
        let clamped = PageZoom.clamp(newZoom)
        guard abs(clamped - oldZoom) > 0.0001 else { return }

        let clip = scrollView.contentView
        let oldVisible = clip.bounds
        let oldDocSize = pageView.bounds.size

        let anchor: NSPoint = {
            if let anchorInDocument { return anchorInDocument }
            return NSPoint(x: oldVisible.midX, y: oldVisible.midY)
        }()
        let fracX = oldDocSize.width > 0 ? anchor.x / oldDocSize.width : 0.5
        let fracY = oldDocSize.height > 0 ? anchor.y / oldDocSize.height : 0.5
        let offsetInVisible = NSPoint(
            x: anchor.x - oldVisible.origin.x,
            y: anchor.y - oldVisible.origin.y
        )

        zoomFactor = clamped
        applyLayout(resetScroll: false)

        let newDocSize = pageView.bounds.size
        let newAnchor = NSPoint(
            x: fracX * newDocSize.width,
            y: fracY * newDocSize.height
        )
        var newOrigin = NSPoint(
            x: newAnchor.x - offsetInVisible.x,
            y: newAnchor.y - offsetInVisible.y
        )
        let maxX = max(0, newDocSize.width - oldVisible.width)
        let maxY = max(0, newDocSize.height - oldVisible.height)
        newOrigin.x = min(max(0, newOrigin.x), maxX)
        newOrigin.y = min(max(0, newOrigin.y), maxY)

        pageView.scroll(newOrigin)
        scrollView.reflectScrolledClipView(clip)
        pageView.needsDisplay = true
        updateStatusText()
        schedulePersistReadingPosition()
    }

    private func applyLayout(resetScroll: Bool) {
        pageView.fitMode = fitMode
        pageView.zoomFactor = zoomFactor
        pageView.layoutForVisibleSize(visibleContainerSize())
        scrollView.reflectScrolledClipView(scrollView.contentView)

        if resetScroll, let doc = scrollView.documentView {
            let visible = scrollView.contentView.bounds
            let origin = NSPoint(
                x: max(0, (doc.bounds.width - visible.width) / 2),
                y: 0
            )
            doc.scroll(origin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        pageView.needsDisplay = true
    }

    private func visibleContainerSize() -> NSSize {
        let size = scrollView.contentView.bounds.size
        return NSSize(width: max(1, size.width), height: max(1, size.height))
    }

    private func updateFitUI() {
        if let index = PageFitMode.allCases.firstIndex(of: fitMode) {
            fitPopup.selectItem(at: index)
        }
    }

    @objc private func scrollViewFrameDidChange(_ notification: Notification) {
        applyLayout(resetScroll: false)
    }

    // MARK: - Input

    func handleKeyDown(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            return false
        }

        // Esc: show chrome if hidden in fullscreen; otherwise close.
        if event.keyCode == 53 {
            if isInFullScreen && !chromeVisible {
                setChromeVisible(true, animated: true)
                scheduleIdleChromeHide()
                return true
            }
            if isInFullScreen {
                window?.toggleFullScreen(nil)
                return true
            }
            window?.close()
            return true
        }

        switch event.keyCode {
        case 123:
            showPreviousPage()
            return true
        case 124, 49:
            showNextPage()
            return true
        default:
            return false
        }
    }

    func handleScrollWheel(_ event: NSEvent) -> Bool {
        guard archive != nil, pageView.pageImage != nil else { return false }

        if event.modifierFlags.contains(.command) {
            let delta = event.scrollingDeltaY
            guard abs(delta) > 0.1 else { return true }
            let factor: CGFloat = delta > 0 ? PageZoom.step : (1.0 / PageZoom.step)
            let adjusted: CGFloat
            if event.hasPreciseScrollingDeltas {
                let t = min(1.5, abs(delta) / 20.0)
                let s = 1.0 + (PageZoom.step - 1.0) * t
                adjusted = delta > 0 ? s : (1.0 / s)
            } else {
                adjusted = factor
            }
            zoom(by: adjusted, anchorInWindow: event.locationInWindow)
            return true
        }

        if !usesScrollForPageTurn {
            return false
        }

        let delta = event.scrollingDeltaY != 0 ? event.scrollingDeltaY : event.scrollingDeltaX
        guard abs(delta) > 0.01 else { return false }

        scrollAccumulator += delta
        guard abs(scrollAccumulator) >= scrollThreshold else { return true }

        if scrollAccumulator < 0 {
            showNextPage()
        } else {
            showPreviousPage()
        }
        scrollAccumulator = 0
        return true
    }

    // MARK: - Page loading

    private func loadCurrentPage() {
        guard let archive else { return }
        let pageCount = archive.pages.count
        guard pageCount > 0 else { return }

        snapIndexToSpread()
        let spread = currentSpread()
        guard archive.pages.indices.contains(spread.primary) else { return }

        loadGeneration += 1
        let generation = loadGeneration
        isLoadingPage = true
        updateNavigationState()

        let primaryPage = archive.pages[spread.primary]
        let secondaryPage = spread.secondary.flatMap { archive.pages.indices.contains($0) ? archive.pages[$0] : nil }
        let totalPages = pageCount
        let primaryIndex = spread.primary
        let secondaryIndex = spread.secondary

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }

            do {
                let leftData = try archive.data(for: primaryPage)
                guard let leftImage = NSImage(data: leftData) else {
                    throw ComicArchiveError.invalidImageData
                }

                var rightImage: NSImage?
                if let secondaryPage {
                    let rightData = try archive.data(for: secondaryPage)
                    rightImage = NSImage(data: rightData)
                    if rightImage == nil {
                        throw ComicArchiveError.invalidImageData
                    }
                }

                let composed = SpreadLayout.compose(left: leftImage, right: rightImage)
                let pathLabel: String
                if let secondaryPage {
                    pathLabel = "\(primaryPage.path) | \(secondaryPage.path)"
                } else {
                    pathLabel = primaryPage.path
                }

                DispatchQueue.main.async {
                    guard generation == self.loadGeneration else { return }
                    self.display(
                        image: composed,
                        primaryIndex: primaryIndex,
                        secondaryIndex: secondaryIndex,
                        totalPages: totalPages,
                        pagePath: pathLabel
                    )
                    self.isLoadingPage = false
                    self.updateNavigationState()
                }
            } catch {
                DispatchQueue.main.async {
                    guard generation == self.loadGeneration else { return }
                    self.isLoadingPage = false
                    self.updateNavigationState()
                    self.showError(error)
                }
            }
        }
    }

    private var statusPrimaryIndex = 0
    private var statusSecondaryIndex: Int?
    private var statusTotalPages = 0
    private var statusPagePath = ""

    private func display(
        image: NSImage?,
        primaryIndex: Int,
        secondaryIndex: Int?,
        totalPages: Int,
        pagePath: String
    ) {
        guard let image else {
            showError(ComicArchiveError.invalidImageData)
            return
        }

        statusPrimaryIndex = primaryIndex
        statusSecondaryIndex = secondaryIndex
        statusTotalPages = totalPages
        statusPagePath = pagePath

        pageView.pageImage = image
        applyLayout(resetScroll: true)
        updateStatusText()
        updateSliderAndThumbs()
        schedulePersistReadingPosition()
    }

    private func updateStatusText() {
        if pageView.pageImage == nil {
            return
        }
        let zoomPercent = Int((zoomFactor * 100).rounded())
        var modeParts: [String] = []
        if twoPageSpread {
            modeParts.append(coverIsSinglePage ? "Two-Page (cover single)" : "Two-Page")
        }
        let fitPart = zoomPercent == 100 ? fitMode.statusLabel : "\(fitMode.statusLabel) \(zoomPercent)%"
        modeParts.append(fitPart)

        let pagePart: String
        if let secondary = statusSecondaryIndex {
            pagePart = "Pages \(statusPrimaryIndex + 1)–\(secondary + 1) of \(statusTotalPages)"
        } else if twoPageSpread && statusPrimaryIndex == 0 && coverIsSinglePage {
            pagePart = "Page \(statusPrimaryIndex + 1) of \(statusTotalPages) (cover)"
        } else {
            pagePart = "Page \(statusPrimaryIndex + 1) of \(statusTotalPages)"
        }

        statusLabel.stringValue =
            "\(pagePart)  •  \(modeParts.joined(separator: " · "))  •  \(statusPagePath)"
    }

    private func showPlaceholder(message: String) {
        pageView.pageImage = nil
        zoomFactor = 1.0
        pinchBaseZoom = nil
        applyLayout(resetScroll: true)
        statusLabel.stringValue = message
        statusPrimaryIndex = 0
        statusSecondaryIndex = nil
        statusTotalPages = 0
        statusPagePath = ""
        updateSliderAndThumbs()
    }

    private func updateSliderAndThumbs() {
        let pageCount = archive?.pages.count ?? 0
        isUpdatingSlider = true
        defer { isUpdatingSlider = false }

        if pageCount > 0 {
            pageSlider.isEnabled = true
            pageSlider.minValue = 1
            pageSlider.maxValue = Double(pageCount)
            pageSlider.doubleValue = Double(currentPageIndex + 1)
            pageSliderLabel.stringValue = "\(currentPageIndex + 1)/\(pageCount)"
            thumbnailStrip.setSelectedPage(currentPageIndex, scroll: true)
        } else {
            pageSlider.isEnabled = false
            pageSlider.minValue = 1
            pageSlider.maxValue = 1
            pageSlider.doubleValue = 1
            pageSliderLabel.stringValue = "—"
        }
    }

    private func updateNavigationState() {
        let pageCount = archive?.pages.count ?? 0
        if archive == nil || pageCount == 0 {
            previousButton.isEnabled = false
            nextButton.isEnabled = false
        } else {
            let spread = currentSpread()
            previousButton.isEnabled = SpreadLayout.canGoPrevious(primary: spread.primary)
            nextButton.isEnabled = SpreadLayout.canGoNext(
                primary: spread.primary,
                secondary: spread.secondary,
                pageCount: pageCount
            )
        }
        openButton.isEnabled = true
        fitPopup.isEnabled = true
        updateSliderAndThumbs()
    }

    private func showError(_ error: Error) {
        guard let window else {
            let alert = NSAlert(error: error)
            alert.runModal()
            return
        }
        let alert = NSAlert(error: error)
        alert.beginSheetModal(for: window)
    }
}

// MARK: - Page view

final class ComicPageView: NSView {
    weak var controller: ComicViewerWindowController?

    var pageImage: NSImage? {
        didSet { needsDisplay = true }
    }

    var fitMode: PageFitMode = .fitPage {
        didSet { needsDisplay = true }
    }

    var zoomFactor: CGFloat = 1.0 {
        didSet { needsDisplay = true }
    }

    private var visibleSize: NSSize = .zero

    override var isOpaque: Bool { true }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func layoutForVisibleSize(_ size: NSSize) {
        visibleSize = size
        let container = NSSize(width: max(1, size.width), height: max(1, size.height))

        guard let pageImage else {
            setFrameSize(container)
            needsDisplay = true
            return
        }

        let imageSize = pageImage.size
        guard imageSize.width > 0, imageSize.height > 0 else {
            setFrameSize(container)
            needsDisplay = true
            return
        }

        let drawSize = effectiveDrawSize(imageSize: imageSize, container: container)
        let docSize = NSSize(
            width: max(drawSize.width, container.width),
            height: max(drawSize.height, container.height)
        )
        if frame.size != docSize {
            setFrameSize(docSize)
        }
        needsDisplay = true
    }

    private func effectiveDrawSize(imageSize: NSSize, container: NSSize) -> NSSize {
        let base = fitMode.scale(imageSize: imageSize, containerSize: container)
        let scale = base * zoomFactor
        return NSSize(
            width: max(1, floor(imageSize.width * scale)),
            height: max(1, floor(imageSize.height * scale))
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()

        guard let pageImage else { return }

        let imageSize = pageImage.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        let container = NSSize(
            width: max(1, visibleSize.width > 0 ? visibleSize.width : bounds.width),
            height: max(1, visibleSize.height > 0 ? visibleSize.height : bounds.height)
        )
        let drawSize = effectiveDrawSize(imageSize: imageSize, container: container)
        let drawOrigin = NSPoint(
            x: floor((bounds.width - drawSize.width) / 2),
            y: floor((bounds.height - drawSize.height) / 2)
        )

        pageImage.draw(
            in: NSRect(origin: drawOrigin, size: drawSize),
            from: NSRect(origin: .zero, size: imageSize),
            operation: .copy,
            fraction: 1.0,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high]
        )
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            let point = convert(event.locationInWindow, from: nil)
            controller?.toggleFitFill(at: point)
            return
        }
        super.mouseDown(with: event)
    }

    override func magnify(with event: NSEvent) {
        controller?.handleMagnify(event)
    }

    override func scrollWheel(with event: NSEvent) {
        if let controller, controller.handleScrollWheel(event) {
            return
        }
        super.scrollWheel(with: event)
    }
}

// MARK: - Drop target

final class ComicDropView: NSView {
    var onDrop: ((URL) -> Void)?
    var onMouseActivity: (() -> Void)?

    override func awakeFromNib() {
        super.awakeFromNib()
        registerForDraggedTypes([.fileURL])
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerForDraggedTypes([.fileURL])
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerForDraggedTypes([.fileURL])
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        comicURL(from: sender) == nil ? [] : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = comicURL(from: sender) else { return false }
        onDrop?(url)
        return true
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseActivity?()
        super.mouseMoved(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        onMouseActivity?()
        super.mouseDown(with: event)
    }

    private func comicURL(from sender: NSDraggingInfo) -> URL? {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL]

        return urls?.first(where: { ComicFormat.detect(url: $0) != nil })
    }
}

// MARK: - Window

final class ComicReaderWindow: NSWindow {
    weak var comicController: ComicViewerWindowController?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) {
            return true
        }
        return false
    }

    override func keyDown(with event: NSEvent) {
        if comicController?.handleKeyDown(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        comicController?.noteUserActivity()
        if comicController?.handleScrollWheel(event) == true {
            return
        }
        super.scrollWheel(with: event)
    }

    override func magnify(with event: NSEvent) {
        comicController?.noteUserActivity()
        if comicController != nil {
            comicController?.handleMagnify(event)
            return
        }
        super.magnify(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        comicController?.noteUserActivity()
        super.mouseMoved(with: event)
    }
}

enum ComicDocumentType {
    static let all: [UTType] = {
        var types: [UTType] = []
        if let cbz = UTType(filenameExtension: "cbz") { types.append(cbz) }
        if let cb7 = UTType(filenameExtension: "cb7") { types.append(cb7) }
        if let pdf = UTType(filenameExtension: "pdf") { types.append(pdf) }
        // System PDF type (broader matching in open panel).
        types.append(.pdf)
        // Dedupe by identifier
        var seen = Set<String>()
        return types.filter { seen.insert($0.identifier).inserted }
    }()
}
