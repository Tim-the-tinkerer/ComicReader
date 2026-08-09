import Foundation

final class CB7Archive: ComicArchive {
    let fileURL: URL
    let format: ComicFormat = .cb7
    let pages: [ComicPage]
    let isPasswordProtected: Bool

    private let sevenZipPath: String
    private let password: String?

    init(url: URL, password: String? = nil) throws {
        fileURL = url.standardizedFileURL
        let usingPassword = password != nil
        self.password = password
        isPasswordProtected = usingPassword && !(password?.isEmpty ?? true)

        guard let binary = Self.findSevenZipBinary() else {
            throw ComicArchiveError.toolNotFound("7z")
        }
        sevenZipPath = binary

        let listed = try Self.listImagePaths(
            archive: fileURL,
            sevenZipPath: sevenZipPath,
            password: password
        )
        // 7z can list encrypted members without -p (Encrypted = +) but cannot extract them.
        if !usingPassword, listed.hasEncryptedMembers, !listed.paths.isEmpty {
            throw ComicArchiveError.passwordRequired
        }
        let paths = listed.paths
        guard !paths.isEmpty else {
            if usingPassword {
                throw ComicArchiveError.incorrectPassword
            }
            throw ComicArchiveError.noPages
        }
        pages = paths.enumerated().map { ComicPage(path: $0.element, index: $0.offset) }

        // Validate the password against the first page (encrypted solid archives).
        if let first = pages.first {
            _ = try extract(path: first.path)
        }
    }

    func data(for page: ComicPage) throws -> Data {
        try extract(path: page.path)
    }

    private func extract(path: String) throws -> Data {
        var args = [
            sevenZipPath,
            "e",
            "-so",
            "-y",
            fileURL.path
        ]
        let usingPassword = password != nil
        if let password {
            args.insert("-p\(password)", at: 3)
        }
        args.append(path)

        let output = try ExternalTool.runArchiveTool(arguments: args, passwordUsed: usingPassword)
        try ArchivePassword.validateExtractedPayload(output, passwordUsed: usingPassword)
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

    private struct ListingResult {
        let paths: [String]
        let hasEncryptedMembers: Bool
    }

    private static func listImagePaths(
        archive: URL,
        sevenZipPath: String,
        password: String?
    ) throws -> ListingResult {
        var args = [sevenZipPath, "l", "-slt", "-y", archive.path]
        let usingPassword = password != nil
        if let password {
            // Insert after subcommand flags; 7z accepts -pPASSWORD.
            args.insert("-p\(password)", at: 3)
        }

        let listing: String
        do {
            listing = try ExternalTool.runArchiveToolText(
                arguments: args,
                passwordUsed: usingPassword
            )
        } catch let error as ComicArchiveError where error.isPasswordError {
            throw error
        } catch {
            if let failed = error as? ComicArchiveError,
               case .extractionFailed(let detail) = failed,
               let classified = ArchivePassword.classifyErrorMessage(detail) {
                throw usingPassword ? ComicArchiveError.incorrectPassword : classified
            }
            throw ComicArchiveError.listingFailed(archive.lastPathComponent)
        }

        var paths: [String] = []
        var currentPath: String?
        var isDirectory = false
        var currentEncrypted = false
        var anyEncrypted = false

        func flushCurrentPath() {
            defer {
                currentPath = nil
                isDirectory = false
                currentEncrypted = false
            }
            guard let currentPath, !isDirectory else { return }
            if currentEncrypted { anyEncrypted = true }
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

            if line.hasPrefix("Encrypted = ") {
                let value = String(line.dropFirst("Encrypted = ".count)).trimmingCharacters(in: .whitespaces)
                currentEncrypted = (value == "+" || value.lowercased() == "true" || value == "1")
            }
        }

        flushCurrentPath()
        return ListingResult(
            paths: ComicPageSorter.sortedImagePaths(paths),
            hasEncryptedMembers: anyEncrypted
        )
    }
}
