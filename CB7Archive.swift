import Foundation

final class CB7Archive: ComicArchive {
    let fileURL: URL
    let format: ComicFormat = .cb7
    let pages: [ComicPage]

    private let sevenZipPath: String

    init(url: URL) throws {
        fileURL = url.standardizedFileURL
        guard let binary = Self.findSevenZipBinary() else {
            throw ComicArchiveError.toolNotFound("7z")
        }
        sevenZipPath = binary

        let paths = try Self.listImagePaths(archive: fileURL, sevenZipPath: sevenZipPath)
        guard !paths.isEmpty else { throw ComicArchiveError.noPages }
        pages = paths.enumerated().map { ComicPage(path: $0.element, index: $0.offset) }
    }

    func data(for page: ComicPage) throws -> Data {
        let output = try ExternalTool.run(arguments: [
            sevenZipPath,
            "e",
            "-so",
            fileURL.path,
            page.path
        ])
        guard !output.isEmpty else { throw ComicArchiveError.extractionFailed(page.path) }
        return output
    }

    static func findSevenZipBinary() -> String? {
        var candidates: [String] = []

        if let bundleBinary = Bundle.main.resourceURL?
            .appendingPathComponent("p7zip/7z")
            .path {
            candidates.append(bundleBinary)
        }

        for cellarRoot in ["/opt/homebrew/Cellar/p7zip", "/usr/local/Cellar/p7zip"] {
            guard let versions = try? FileManager.default.contentsOfDirectory(atPath: cellarRoot) else {
                continue
            }
            for version in versions.sorted().reversed() {
                candidates.append("\(cellarRoot)/\(version)/lib/p7zip/7z")
            }
        }

        candidates.append(contentsOf: [
            "/opt/homebrew/bin/7z",
            "/usr/local/bin/7z"
        ])

        for candidate in candidates where isMachOBinary(at: candidate) {
            return candidate
        }

        return nil
    }

    private static func isMachOBinary(at path: String) -> Bool {
        guard FileManager.default.isExecutableFile(atPath: path),
              let handle = FileHandle(forReadingAtPath: path),
              let header = try? handle.read(upToCount: 4) else {
            return false
        }
        try? handle.close()

        let magicValues: Set<UInt32> = [
            0xfeedfacf, 0xfeedface, 0xcffaedfe, 0xcefaedfe
        ]
        let value = header.withUnsafeBytes { $0.load(as: UInt32.self) }
        return magicValues.contains(value)
    }

    private static func listImagePaths(archive: URL, sevenZipPath: String) throws -> [String] {
        let listing: String
        do {
            listing = try ExternalTool.runText(arguments: [sevenZipPath, "l", "-slt", archive.path])
        } catch {
            throw ComicArchiveError.listingFailed(archive.lastPathComponent)
        }

        var paths: [String] = []
        var currentPath: String?
        var isDirectory = false

        func flushCurrentPath() {
            defer {
                currentPath = nil
                isDirectory = false
            }
            guard let currentPath, !isDirectory else { return }
            paths.append(currentPath)
        }

        for line in listing.split(separator: "\n", omittingEmptySubsequences: false) {
            if line == "----------" {
                flushCurrentPath()
                continue
            }

            if line.hasPrefix("Path = ") {
                flushCurrentPath()
                currentPath = ComicPageSorter.normalizeArchivePath(
                    String(line.dropFirst("Path = ".count))
                )
                continue
            }

            if line.hasPrefix("Attributes = ") {
                let attributes = String(line.dropFirst("Attributes = ".count))
                isDirectory = attributes.contains("D")
            }
        }

        flushCurrentPath()
        return ComicPageSorter.sortedImagePaths(paths)
    }
}