import AppKit
import UniformTypeIdentifiers

final class ComicViewerWindowController: NSWindowController {
    private let pageView = ComicPageView()
    private let statusLabel = NSTextField(labelWithString: "")
    private let previousButton = NSButton(title: "Previous", target: nil, action: nil)
    private let nextButton = NSButton(title: "Next", target: nil, action: nil)
    private let openButton = NSButton(title: "Open…", target: nil, action: nil)

    private var archive: (any ComicArchive)?
    private var currentPageIndex = 0
    private var isLoadingPage = false
    private var loadGeneration = 0
    private var scrollAccumulator: CGFloat = 0
    private let scrollThreshold: CGFloat = 12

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

        self.init(window: window)
        setupUI()
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        pageView.translatesAutoresizingMaskIntoConstraints = false

        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.alignment = .center

        for button in [previousButton, nextButton, openButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.bezelStyle = .rounded
            button.target = self
        }
        previousButton.action = #selector(showPreviousPage)
        nextButton.action = #selector(showNextPage)
        openButton.action = #selector(openComicPanel)

        let toolbar = NSStackView(views: [previousButton, nextButton, openButton])
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.orientation = .horizontal
        toolbar.spacing = 12
        toolbar.alignment = .centerY

        let dropView = ComicDropView()
        dropView.translatesAutoresizingMaskIntoConstraints = false
        dropView.onDrop = { [weak self] url in self?.openComic(at: url) }

        contentView.addSubview(toolbar)
        contentView.addSubview(dropView)
        dropView.addSubview(pageView)
        contentView.addSubview(statusLabel)

        let dropBottom = dropView.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -12)
        dropBottom.priority = .defaultHigh

        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 12),
            toolbar.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),

            dropView.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 12),
            dropView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            dropView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            dropBottom,

            pageView.topAnchor.constraint(equalTo: dropView.topAnchor),
            pageView.leadingAnchor.constraint(equalTo: dropView.leadingAnchor),
            pageView.trailingAnchor.constraint(equalTo: dropView.trailingAnchor),
            pageView.bottomAnchor.constraint(equalTo: dropView.bottomAnchor),

            statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            statusLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12)
        ])

        updateNavigationState()
        showPlaceholder(message: "Open a .cbz or .cb7 file to begin reading.")
    }

    func openComic(at url: URL) {
        loadGeneration += 1
        isLoadingPage = false
        scrollAccumulator = 0

        do {
            let opened = try ComicArchiveFactory.open(url: url)
            archive = opened
            currentPageIndex = 0
            window?.title = "\(url.lastPathComponent) — ComicReader"
            updateNavigationState()
            loadCurrentPage()
        } catch {
            archive = nil
            currentPageIndex = 0
            updateNavigationState()
            showPlaceholder(message: "Open a .cbz or .cb7 file to begin reading.")
            showError(error)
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
            panel.allowedFileTypes = ["cbz", "cb7"]
        } else {
            panel.allowedContentTypes = contentTypes
        }
        panel.prompt = "Open"

        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.openComic(at: url)
        }
    }

    @objc private func showPreviousPage() {
        guard archive != nil, currentPageIndex > 0 else { return }
        currentPageIndex -= 1
        loadCurrentPage()
    }

    @objc private func showNextPage() {
        guard let archive, currentPageIndex < archive.pages.count - 1 else { return }
        currentPageIndex += 1
        loadCurrentPage()
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) {
            return false
        }

        switch event.keyCode {
        case 123:
            showPreviousPage()
            return true
        case 124, 49:
            showNextPage()
            return true
        case 53:
            window?.close()
            return true
        default:
            return false
        }
    }

    func handleScrollWheel(_ event: NSEvent) -> Bool {
        guard archive != nil else { return false }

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

    private func loadCurrentPage() {
        guard let archive else { return }
        guard archive.pages.indices.contains(currentPageIndex) else { return }

        loadGeneration += 1
        let generation = loadGeneration
        isLoadingPage = true
        updateNavigationState()

        let page = archive.pages[currentPageIndex]
        let pageNumber = currentPageIndex + 1
        let totalPages = archive.pages.count

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }

            do {
                let data = try archive.data(for: page)
                let image = NSImage(data: data)
                DispatchQueue.main.async {
                    guard generation == self.loadGeneration else { return }
                    self.display(
                        image: image,
                        pageNumber: pageNumber,
                        totalPages: totalPages,
                        pagePath: page.path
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

    private func display(image: NSImage?, pageNumber: Int, totalPages: Int, pagePath: String) {
        guard let image else {
            showError(ComicArchiveError.invalidImageData)
            return
        }

        pageView.pageImage = image
        statusLabel.stringValue = "Page \(pageNumber) of \(totalPages)  •  \(pagePath)"
    }

    private func showPlaceholder(message: String) {
        pageView.pageImage = nil
        statusLabel.stringValue = message
    }

    private func updateNavigationState() {
        let pageCount = archive?.pages.count ?? 0
        previousButton.isEnabled = archive != nil && currentPageIndex > 0
        nextButton.isEnabled = archive != nil && currentPageIndex < pageCount - 1
        openButton.isEnabled = true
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

final class ComicPageView: NSView {
    var pageImage: NSImage? {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()

        guard let pageImage else { return }

        let imageSize = pageImage.size
        guard imageSize.width > 0, imageSize.height > 0 else { return }

        let widthScale = bounds.width / imageSize.width
        let heightScale = bounds.height / imageSize.height
        let scale = min(widthScale, heightScale)
        let drawSize = NSSize(
            width: floor(imageSize.width * scale),
            height: floor(imageSize.height * scale)
        )
        let drawOrigin = NSPoint(
            x: floor(bounds.midX - drawSize.width / 2),
            y: floor(bounds.midY - drawSize.height / 2)
        )

        pageImage.draw(
            in: NSRect(origin: drawOrigin, size: drawSize),
            from: NSRect(origin: .zero, size: imageSize),
            operation: .copy,
            fraction: 1.0,
            respectFlipped: true,
            hints: nil
        )
    }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        needsDisplay = true
    }
}

final class ComicDropView: NSView {
    var onDrop: ((URL) -> Void)?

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

    private func comicURL(from sender: NSDraggingInfo) -> URL? {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL]

        return urls?.first(where: { ComicFormat.detect(url: $0) != nil })
    }
}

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
        if comicController?.handleScrollWheel(event) == true {
            return
        }
        super.scrollWheel(with: event)
    }
}

enum ComicDocumentType {
    static let all: [UTType] = {
        var types: [UTType] = []
        if let cbz = UTType(filenameExtension: "cbz") { types.append(cbz) }
        if let cb7 = UTType(filenameExtension: "cb7") { types.append(cb7) }
        return types
    }()
}