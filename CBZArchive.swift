import Foundation

final class CBZArchive: ComicArchive {
    let fileURL: URL
    let format: ComicFormat = .cbz
    let pages: [ComicPage]

    private static let unzipPath = "/usr/bin/unzip"

    init(url: URL) throws {
        fileURL = url.standardizedFileURL
        let paths = try Self.listImagePaths(in: fileURL)
        guard !paths.isEmpty else { throw ComicArchiveError.noPages }
        pages = paths.enumerated().map { ComicPage(path: $0.element, index: $0.offset) }
    }

    func data(for page: ComicPage) throws -> Data {
        let output = try ExternalTool.run(arguments: [
            Self.unzipPath,
            "-p",
            fileURL.path,
            page.path
        ])
        guard !output.isEmpty else { throw ComicArchiveError.extractionFailed(page.path) }
        return output
    }

    private static func listImagePaths(in url: URL) throws -> [String] {
        let listing: String
        do {
            listing = try ExternalTool.runText(arguments: [unzipPath, "-l", url.path])
        } catch {
            throw ComicArchiveError.listingFailed(url.lastPathComponent)
        }

        var paths: [String] = []
        for line in listing.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            guard !trimmed.hasPrefix("Archive:") else { continue }
            guard !trimmed.hasPrefix("Length") else { continue }
            guard !trimmed.hasPrefix("---") else { continue }
            guard !trimmed.hasPrefix("--------") else { continue }

            let parts = trimmed.split(whereSeparator: \.isWhitespace)
            guard parts.count >= 4 else { continue }

            let path = ComicPageSorter.normalizeArchivePath(
                parts.dropFirst(3).joined(separator: " ")
            )
            guard !ComicPageSorter.isIgnoredPath(path) else { continue }
            paths.append(path)
        }

        return ComicPageSorter.sortedImagePaths(paths)
    }
}