import Foundation

final class CBZArchive: ComicArchive {
    let fileURL: URL
    let format: ComicFormat = .cbz
    let pages: [ComicPage]
    let isPasswordProtected: Bool

    private let password: String?
    private static let unzipPath = "/usr/bin/unzip"

    init(url: URL, password: String? = nil) throws {
        fileURL = url.standardizedFileURL
        // Treat Optional.some (including "") as a password attempt for tool flags.
        let usingPassword = password != nil
        self.password = password
        isPasswordProtected = usingPassword && !(password?.isEmpty ?? true)

        let paths = try Self.listImagePaths(in: fileURL, password: password)
        guard !paths.isEmpty else {
            // Encrypted zip with wrong password can yield an empty usable list.
            if usingPassword {
                throw ComicArchiveError.incorrectPassword
            }
            throw ComicArchiveError.noPages
        }
        pages = paths.enumerated().map { ComicPage(path: $0.element, index: $0.offset) }

        // Traditional ZipCrypto often allows listing without a password; probe the first page.
        if let first = pages.first {
            _ = try Self.extract(path: first.path, password: password, fileURL: fileURL)
        }
    }

    func data(for page: ComicPage) throws -> Data {
        try Self.extract(path: page.path, password: password, fileURL: fileURL)
    }

    private static func extract(path: String, password: String?, fileURL: URL) throws -> Data {
        var args = [unzipPath]
        // -P is required for encrypted members (pass even empty string after user Unlock).
        let usingPassword = password != nil
        if let password {
            args.append(contentsOf: ["-P", password])
        }
        args.append(contentsOf: ["-p", "-qq", fileURL.path, path])

        let output = try ExternalTool.runArchiveTool(arguments: args, passwordUsed: usingPassword)
        try ArchivePassword.validateExtractedPayload(output, passwordUsed: usingPassword)
        return output
    }

    private static func listImagePaths(in url: URL, password: String?) throws -> [String] {
        var args = [unzipPath]
        let usingPassword = password != nil
        if let password {
            args.append(contentsOf: ["-P", password])
        }
        args.append(contentsOf: ["-l", url.path])

        let listing: String
        do {
            listing = try ExternalTool.runArchiveToolText(arguments: args, passwordUsed: usingPassword)
        } catch let error as ComicArchiveError where error.isPasswordError {
            throw error
        } catch {
            // Re-classify listing failures that look password-related.
            if let failed = error as? ComicArchiveError,
               case .extractionFailed(let detail) = failed,
               let classified = ArchivePassword.classifyErrorMessage(detail) {
                throw usingPassword ? ComicArchiveError.incorrectPassword : classified
            }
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
