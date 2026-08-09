import AppKit

/// Horizontal strip of page thumbnails for quick jumping.
final class ThumbnailStripView: NSView {
    var onSelectPage: ((Int) -> Void)?

    private let scrollView = NSScrollView()
    private let stack = NSStackView()
    private var buttons: [NSButton] = []
    private var selectedIndex: Int = 0
    private var loadToken = 0
    private let thumbSize = NSSize(width: 48, height: 64)
    private let workQueue = DispatchQueue(label: "com.comicreader.thumbnails", qos: .utility)
    private let loadSemaphore = DispatchSemaphore(value: 2)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.1, alpha: 1).cgColor

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.horizontalScrollElasticity = .allowed
        if #available(macOS 11.0, *) {
            scrollView.scrollerStyle = .overlay
        }

        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        stack.alignment = .centerY
        stack.translatesAutoresizingMaskIntoConstraints = true
        stack.frame = NSRect(x: 0, y: 0, width: 1, height: thumbSize.height + 12)
        scrollView.documentView = stack

        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            heightAnchor.constraint(equalToConstant: thumbSize.height + 16)
        ])
    }

    func clear() {
        loadToken += 1
        buttons.forEach { $0.removeFromSuperview() }
        buttons.removeAll()
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        selectedIndex = 0
    }

    /// Rebuild strip placeholders and kick off async thumbnail loads.
    func reload(archive: (any ComicArchive)?, selectedPage: Int) {
        clear()
        guard let archive else { return }
        let count = archive.pages.count
        guard count > 0 else { return }

        selectedIndex = min(max(0, selectedPage), count - 1)
        let token = loadToken

        for index in 0..<count {
            let button = makeThumbButton(index: index)
            buttons.append(button)
            stack.addArrangedSubview(button)
        }
        stack.layoutSubtreeIfNeeded()
        let fitting = stack.fittingSize
        stack.setFrameSize(NSSize(
            width: max(fitting.width, 1),
            height: thumbSize.height + 12
        ))
        updateSelectionAppearance()
        scrollSelectedIntoView(animated: false)

        // Progressive thumbnail extraction
        for index in 0..<count {
            let page = archive.pages[index]
            workQueue.async { [weak self] in
                guard let self else { return }
                self.loadSemaphore.wait()
                defer { self.loadSemaphore.signal() }
                guard token == self.loadToken else { return }

                let image: NSImage?
                do {
                    let data = try archive.data(for: page)
                    image = Self.makeThumbnail(from: data, maxSize: self.thumbSize)
                } catch {
                    image = nil
                }

                DispatchQueue.main.async {
                    guard token == self.loadToken, index < self.buttons.count else { return }
                    if let image {
                        self.buttons[index].image = image
                        self.buttons[index].title = ""
                        self.buttons[index].imagePosition = .imageOnly
                    }
                }
            }
        }
    }

    func setSelectedPage(_ index: Int, scroll: Bool) {
        guard !buttons.isEmpty else { return }
        selectedIndex = min(max(0, index), buttons.count - 1)
        updateSelectionAppearance()
        if scroll {
            scrollSelectedIntoView(animated: true)
        }
    }

    private func makeThumbButton(index: Int) -> NSButton {
        let button = NSButton(frame: NSRect(origin: .zero, size: thumbSize))
        button.bezelStyle = .shadowlessSquare
        button.isBordered = true
        button.title = "\(index + 1)"
        button.font = .systemFont(ofSize: 10)
        // Show page number until the async thumbnail arrives.
        button.imagePosition = .imageAbove
        button.imageScaling = .scaleProportionallyUpOrDown
        button.tag = index
        button.target = self
        button.action = #selector(thumbClicked(_:))
        button.toolTip = "Page \(index + 1)"
        button.wantsLayer = true
        button.layer?.cornerRadius = 3
        button.layer?.masksToBounds = true
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: thumbSize.width).isActive = true
        button.heightAnchor.constraint(equalToConstant: thumbSize.height).isActive = true
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    @objc private func thumbClicked(_ sender: NSButton) {
        let index = sender.tag
        selectedIndex = index
        updateSelectionAppearance()
        onSelectPage?(index)
    }

    private func updateSelectionAppearance() {
        for (i, button) in buttons.enumerated() {
            let selected = i == selectedIndex
            button.layer?.borderWidth = selected ? 2 : 1
            button.layer?.borderColor = selected
                ? NSColor.controlAccentColor.cgColor
                : NSColor(calibratedWhite: 0.35, alpha: 1).cgColor
            button.alphaValue = selected ? 1.0 : 0.85
        }
    }

    private func scrollSelectedIntoView(animated: Bool) {
        guard selectedIndex >= 0, selectedIndex < buttons.count else { return }
        let button = buttons[selectedIndex]
        let rect = button.convert(button.bounds, to: scrollView.contentView)
        let visible = scrollView.contentView.bounds
        if !visible.contains(rect.insetBy(dx: -8, dy: 0)) {
            button.scrollToVisible(button.bounds.insetBy(dx: -20, dy: 0))
        }
    }

    private static func makeThumbnail(from data: Data, maxSize: NSSize) -> NSImage? {
        guard let source = NSImage(data: data) else { return nil }
        let srcSize = source.size
        guard srcSize.width > 0, srcSize.height > 0 else { return nil }

        let scale = min(maxSize.width / srcSize.width, maxSize.height / srcSize.height)
        let drawSize = NSSize(
            width: max(1, floor(srcSize.width * scale)),
            height: max(1, floor(srcSize.height * scale))
        )

        let thumb = NSImage(size: maxSize)
        thumb.lockFocus()
        NSColor(calibratedWhite: 0.15, alpha: 1).setFill()
        NSRect(origin: .zero, size: maxSize).fill()
        let origin = NSPoint(
            x: (maxSize.width - drawSize.width) / 2,
            y: (maxSize.height - drawSize.height) / 2
        )
        source.draw(
            in: NSRect(origin: origin, size: drawSize),
            from: .zero,
            operation: .copy,
            fraction: 1.0
        )
        thumb.unlockFocus()
        return thumb
    }
}
