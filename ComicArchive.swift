import Foundation

enum ComicFormat: String, CaseIterable {
    case cbz
    case cb7
    case pdf

    static func detect(url: URL) -> ComicFormat? {
        let ext = url.pathExtension.lowercased()
        return ComicFormat(rawValue: ext)
    }

    var displayName: String {
        switch self {
        case .cbz: return "CBZ"
        case .cb7: return "CB7"
        case .pdf: return "PDF"
        }
    }
}

struct ComicPage: Equatable {
    let path: String
    let index: Int
}

enum ComicArchiveError: LocalizedError {
    case unsupportedFormat
    case toolNotFound(String)
    case listingFailed(String)
    case extractionFailed(String)
    case noPages
    case invalidImageData
    case passwordRequired
    case incorrectPassword
    case passwordCancelled

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "Unsupported comic format. Open a .cbz, .cb7, or .pdf file."
        case .toolNotFound(let tool):
            return "\(tool) was not found. Install p7zip for .cb7 support: brew install p7zip"
        case .listingFailed(let detail):
            return "Could not read archive contents: \(detail)"
        case .extractionFailed(let detail):
            return "Could not extract page: \(detail)"
        case .noPages:
            return "No image pages were found in this archive."
        case .invalidImageData:
            return "Page data could not be decoded as an image."
        case .passwordRequired:
            return "This archive is password-protected."
        case .incorrectPassword:
            return "The password was incorrect."
        case .passwordCancelled:
            return "Password entry was cancelled."
        }
    }

    var isPasswordError: Bool {
        switch self {
        case .passwordRequired, .incorrectPassword:
            return true
        default:
            return false
        }
    }
}

enum ArchivePassword {
    /// Heuristic for tool stderr / stdout messages that indicate encryption or a bad password.
    static func classifyErrorMessage(_ message: String) -> ComicArchiveError? {
        let m = message.lowercased()
        guard !m.isEmpty else { return nil }

        // Explicit wrong-password phrasing (7z: "Wrong password?", unzip exit paths, etc.)
        let incorrectHints = [
            "incorrect password",
            "wrong password",
            "password is incorrect",
            "bad password",
            "wrong passphrase",
            "data error in encrypted file",
            "crc failed in encrypted",
            "authentication fail"
        ]
        if incorrectHints.contains(where: { m.contains($0) }) {
            return .incorrectPassword
        }

        // unzip: "skipping: … unable to get password" (common when no -P given)
        // 7z / zip: various encrypted / password-required messages
        let requiredHints = [
            "unable to get password",
            "password required",
            "password is required",
            "enter password",
            "need password",
            "requires password",
            "password:",
            "is encrypted",
            "encrypted file",
            "encrypted = +",
            "headers error",
            "can not open encrypted",
            "cannot open encrypted",
            "encrypted file is corrupt"
        ]
        if requiredHints.contains(where: { m.contains($0) }) {
            return .passwordRequired
        }

        // Broad fallback: any remaining "password" / "encrypted" mention.
        if m.contains("password") || m.contains("encrypted") {
            return .passwordRequired
        }
        return nil
    }

    static func mapToolFailure(_ detail: String, hadPassword: Bool) -> ComicArchiveError {
        if let classified = classifyErrorMessage(detail) {
            // Without a password yet, treat "wrong password" style messages as "need password".
            if !hadPassword, case .incorrectPassword = classified {
                return .passwordRequired
            }
            // With a password, treat generic "required" as incorrect attempt.
            if hadPassword, case .passwordRequired = classified {
                return .incorrectPassword
            }
            return classified
        }
        // Empty / generic failure after supplying a password often means wrong password.
        if hadPassword {
            return .incorrectPassword
        }
        return .extractionFailed(detail)
    }

    /// unzip sometimes writes password failures into stdout with a zero-ish payload.
    static func validateExtractedPayload(_ data: Data, passwordUsed: Bool) throws {
        if data.isEmpty {
            throw mapToolFailure("empty extraction output", hadPassword: passwordUsed)
        }
        // Detect unzip's textual skip message if it ever lands in stdout.
        if let prefix = String(data: data.prefix(120), encoding: .utf8)?.lowercased() {
            let looksLikeSkip =
                prefix.contains("unable to get password")
                || (prefix.contains("skipping:") && prefix.contains("password"))
                || prefix.contains("incorrect password")
                || prefix.contains("wrong password")
            if looksLikeSkip {
                throw mapToolFailure(prefix, hadPassword: passwordUsed)
            }
        }
    }
}

protocol ComicArchive {
    var fileURL: URL { get }
    var format: ComicFormat { get }
    var pages: [ComicPage] { get }
    /// True when a non-empty password was used to open the archive.
    var isPasswordProtected: Bool { get }

    func data(for page: ComicPage) throws -> Data
}

enum ComicArchiveFactory {
    static func open(url: URL, password: String? = nil) throws -> any ComicArchive {
        let fileURL = url.standardizedFileURL
        guard FileManager.default.isReadableFile(atPath: fileURL.path) else {
            throw ComicArchiveError.listingFailed(fileURL.lastPathComponent)
        }
        guard let format = ComicFormat.detect(url: fileURL) else {
            throw ComicArchiveError.unsupportedFormat
        }

        // Keep empty string as a real attempt (user clicked Unlock with blank field)
        // so we surface incorrectPassword instead of looping on passwordRequired.
        switch format {
        case .cbz:
            return try CBZArchive(url: fileURL, password: password)
        case .cb7:
            return try CB7Archive(url: fileURL, password: password)
        case .pdf:
            return try PDFComicArchive(url: fileURL, password: password)
        }
    }
}

enum ComicPageSorter {
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "bmp", "avif", "jxl", "tif", "tiff"
    ]

    /// Filenames (no extension) often used for cover art at the archive root.
    private static let coverBasenames: Set<String> = [
        "cover", "cover1", "cover01", "cover001",
        "front", "frontcover", "front_cover",
        "folder", "poster", "!cover", "00", "000", "0000"
    ]

    static func normalizeArchivePath(_ path: String) -> String {
        var p = path.replacingOccurrences(of: "\\", with: "/")
        // Drop leading "./"
        while p.hasPrefix("./") { p = String(p.dropFirst(2)) }
        // Collapse duplicate slashes
        while p.contains("//") { p = p.replacingOccurrences(of: "//", with: "/") }
        return p
    }

    static func isIgnoredPath(_ path: String) -> Bool {
        let normalized = normalizeArchivePath(path)
        if normalized.hasPrefix("__MACOSX/") || normalized == "__MACOSX" { return true }
        if (normalized as NSString).lastPathComponent.hasPrefix("._") { return true }
        if normalized.hasSuffix("/") { return true }
        return false
    }

    static func isImagePath(_ path: String) -> Bool {
        let ext = (normalizeArchivePath(path) as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    /// Directory portion of an archive path (empty string = root).
    static func directoryPath(_ path: String) -> String {
        let normalized = normalizeArchivePath(path)
        let parent = (normalized as NSString).deletingLastPathComponent
        if parent == "." || parent == "/" { return "" }
        return parent
    }

    static func fileName(_ path: String) -> String {
        (normalizeArchivePath(path) as NSString).lastPathComponent
    }

    /// True for cover-like files, preferred at the start of reading order.
    static func isCoverCandidate(_ path: String) -> Bool {
        let normalized = normalizeArchivePath(path)
        guard isImagePath(normalized) else { return false }
        let name = (fileName(normalized) as NSString).deletingPathExtension.lowercased()
        let base = name.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")

        if coverBasenames.contains(name) || coverBasenames.contains(base) {
            return true
        }
        // "cover", "cover_a", "01_cover", etc.
        if base.hasPrefix("cover") || base.hasSuffix("cover") || base.contains("frontcover") {
            return true
        }
        return false
    }

    /// Root-level cover first, then chapter folders (natural path order), then files.
    static func sortedImagePaths(_ paths: [String]) -> [String] {
        paths
            .map(normalizeArchivePath(_:))
            .filter { !isIgnoredPath($0) }
            .filter(isImagePath(_:))
            .sorted { comicPathOrder($0, $1) }
    }

    /// Sort key: covers at root first → natural full-path order (folders act as chapters).
    static func comicPathOrder(_ lhs: String, _ rhs: String) -> Bool {
        let left = normalizeArchivePath(lhs)
        let right = normalizeArchivePath(rhs)

        let leftDir = directoryPath(left)
        let rightDir = directoryPath(right)
        let leftCover = isCoverCandidate(left) && leftDir.isEmpty
        let rightCover = isCoverCandidate(right) && rightDir.isEmpty
        if leftCover != rightCover {
            return leftCover && !rightCover
        }

        // Compare path components so chapter folders stay contiguous.
        let leftParts = left.split(separator: "/").map(String.init)
        let rightParts = right.split(separator: "/").map(String.init)
        let count = min(leftParts.count, rightParts.count)
        for i in 0..<count {
            if leftParts[i] == rightParts[i] { continue }
            return naturalCompare(leftParts[i], rightParts[i])
        }
        if leftParts.count != rightParts.count {
            // Shorter path first (folder vs file: parent before deep? prefer shallower after same prefix)
            return leftParts.count < rightParts.count
        }
        return left.lowercased() < right.lowercased()
    }

    /// Natural order for a single path component or filename.
    static func naturalCompare(_ lhs: String, _ rhs: String) -> Bool {
        let leftName = lhs.lowercased()
        let rightName = rhs.lowercased()
        let leftChunks = chunks(from: leftName)
        let rightChunks = chunks(from: rightName)

        for index in 0..<min(leftChunks.count, rightChunks.count) {
            let left = leftChunks[index]
            let right = rightChunks[index]

            if left == right { continue }

            switch (left, right) {
            case let (.number(l), .number(r)):
                if l != r { return l < r }
            case (.number, .text):
                return true
            case (.text, .number):
                return false
            case let (.text(l), .text(r)):
                if l != r { return l < r }
            }
        }

        if leftChunks.count != rightChunks.count {
            return leftChunks.count < rightChunks.count
        }

        return leftName < rightName
    }

    private enum Chunk: Equatable {
        case text(String)
        case number(Int)
    }

    private static func chunks(from string: String) -> [Chunk] {
        var chunks: [Chunk] = []
        var current = ""
        var isNumber = false

        func flush() {
            guard !current.isEmpty else { return }
            if isNumber, let value = Int(current) {
                chunks.append(.number(value))
            } else {
                chunks.append(.text(current))
            }
            current = ""
        }

        for character in string {
            let digit = character.isNumber
            if current.isEmpty {
                isNumber = digit
                current.append(character)
            } else if digit == isNumber {
                current.append(character)
            } else {
                flush()
                isNumber = digit
                current.append(character)
            }
        }

        flush()
        return chunks
    }
}

enum ExternalTool {
    static func run(arguments: [String], input: Data? = nil) throws -> Data {
        guard let executable = arguments.first else {
            throw ComicArchiveError.extractionFailed("Missing executable")
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = Array(arguments.dropFirst())

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        var output = Data()
        var errorData = Data()
        let readGroup = DispatchGroup()

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            output = outputPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        if let input {
            let inputPipe = Pipe()
            process.standardInput = inputPipe
            try process.run()
            inputPipe.fileHandleForWriting.write(input)
            try inputPipe.fileHandleForWriting.close()
        } else {
            try process.run()
        }

        process.waitUntilExit()
        readGroup.wait()

        let errorText = String(data: errorData, encoding: .utf8) ?? ""

        guard process.terminationStatus == 0 else {
            // Prefer stderr; fall back to a short stdout sample (unzip sometimes mixes messages).
            var detail = errorText.trimmingCharacters(in: .whitespacesAndNewlines)
            if detail.isEmpty, let outText = String(data: output.prefix(200), encoding: .utf8) {
                detail = outText.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if detail.isEmpty {
                detail = "Exit code \(process.terminationStatus)"
            }
            throw ComicArchiveError.extractionFailed(detail)
        }

        return output
    }

    static func runText(arguments: [String]) throws -> String {
        let data = try run(arguments: arguments)
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Like `run`, but maps tool failures through `ArchivePassword` when `passwordUsed` is set.
    static func runArchiveTool(arguments: [String], passwordUsed: Bool) throws -> Data {
        do {
            return try run(arguments: arguments)
        } catch ComicArchiveError.extractionFailed(let detail) {
            throw ArchivePassword.mapToolFailure(detail, hadPassword: passwordUsed)
        }
    }

    static func runArchiveToolText(arguments: [String], passwordUsed: Bool) throws -> String {
        let data = try runArchiveTool(arguments: arguments, passwordUsed: passwordUsed)
        return String(data: data, encoding: .utf8) ?? ""
    }
}