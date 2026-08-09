import AppKit
import Foundation

/// Per-file reading bookmark keyed by path; invalidated when the archive’s mtime changes.
struct ReadingPosition: Codable, Equatable {
    var path: String
    var modificationTime: TimeInterval
    var pageIndex: Int
    var zoomFactor: Double
    var fitMode: String
    var twoPageSpread: Bool
    var coverIsSinglePage: Bool
    /// `NSStringFromRect` of the reader window frame, if saved.
    var windowFrame: String?

    static func fileModificationTime(for url: URL) -> TimeInterval {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return values?.contentModificationDate?.timeIntervalSince1970 ?? 0
    }
}

enum ReadingPositionStore {
    private static let defaultsKey = "ComicReader.readingPositions"
    private static let maxEntries = 200

    static func load(for url: URL) -> ReadingPosition? {
        let path = url.standardizedFileURL.path
        let mtime = ReadingPosition.fileModificationTime(for: url)
        guard let pos = all()[path] else { return nil }
        // Archive replaced/edited → start fresh.
        guard abs(pos.modificationTime - mtime) < 0.5 else { return nil }
        return pos
    }

    static func save(_ position: ReadingPosition) {
        var map = all()
        map[position.path] = position
        // Evict oldest bookmarks (lowest modificationTime) when over capacity.
        if map.count > maxEntries {
            let overflow = map.count - maxEntries
            let oldestKeys = map
                .sorted { $0.value.modificationTime < $1.value.modificationTime }
                .prefix(overflow)
                .map(\.key)
            for key in oldestKeys {
                map.removeValue(forKey: key)
            }
        }
        persist(map)
    }

    static func save(
        url: URL,
        pageIndex: Int,
        zoomFactor: CGFloat,
        fitMode: PageFitMode,
        twoPageSpread: Bool,
        coverIsSinglePage: Bool,
        windowFrame: NSRect?
    ) {
        let path = url.standardizedFileURL.path
        let frameString: String?
        if let windowFrame, windowFrame.width > 50, windowFrame.height > 50 {
            frameString = NSStringFromRect(windowFrame)
        } else {
            frameString = nil
        }
        let position = ReadingPosition(
            path: path,
            modificationTime: ReadingPosition.fileModificationTime(for: url),
            pageIndex: max(0, pageIndex),
            zoomFactor: Double(PageZoom.clamp(zoomFactor)),
            fitMode: fitMode.rawValue,
            twoPageSpread: twoPageSpread,
            coverIsSinglePage: coverIsSinglePage,
            windowFrame: frameString
        )
        save(position)
    }

    // MARK: - Private

    private static func all() -> [String: ReadingPosition] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey) else { return [:] }
        return (try? JSONDecoder().decode([String: ReadingPosition].self, from: data)) ?? [:]
    }

    private static func persist(_ map: [String: ReadingPosition]) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        UserDefaults.standard.set(data, forKey: defaultsKey)
    }
}
