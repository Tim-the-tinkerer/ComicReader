import Foundation

enum ComicFormat: String, CaseIterable {
    case cbz
    case cb7

    static func detect(url: URL) -> ComicFormat? {
        let ext = url.pathExtension.lowercased()
        return ComicFormat(rawValue: ext)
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

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "Unsupported comic format. Open a .cbz or .cb7 file."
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
        }
    }
}

protocol ComicArchive {
    var fileURL: URL { get }
    var format: ComicFormat { get }
    var pages: [ComicPage] { get }

    func data(for page: ComicPage) throws -> Data
}

enum ComicArchiveFactory {
    static func open(url: URL) throws -> any ComicArchive {
        let fileURL = url.standardizedFileURL
        guard FileManager.default.isReadableFile(atPath: fileURL.path) else {
            throw ComicArchiveError.listingFailed(fileURL.lastPathComponent)
        }
        guard let format = ComicFormat.detect(url: fileURL) else {
            throw ComicArchiveError.unsupportedFormat
        }

        switch format {
        case .cbz:
            return try CBZArchive(url: fileURL)
        case .cb7:
            return try CB7Archive(url: fileURL)
        }
    }
}

enum ComicPageSorter {
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "webp", "bmp", "avif", "jxl", "tif", "tiff"
    ]

    static func normalizeArchivePath(_ path: String) -> String {
        path.replacingOccurrences(of: "\\", with: "/")
    }

    static func isIgnoredPath(_ path: String) -> Bool {
        let normalized = normalizeArchivePath(path)
        if normalized.hasPrefix("__MACOSX/") { return true }
        if (normalized as NSString).lastPathComponent.hasPrefix("._") { return true }
        if normalized.hasSuffix("/") { return true }
        return false
    }

    static func isImagePath(_ path: String) -> Bool {
        let ext = (normalizeArchivePath(path) as NSString).pathExtension.lowercased()
        return imageExtensions.contains(ext)
    }

    static func sortedImagePaths(_ paths: [String]) -> [String] {
        paths
            .map(normalizeArchivePath(_:))
            .filter { !isIgnoredPath($0) }
            .filter(isImagePath(_:))
            .sorted { naturalCompare($0, $1) }
    }

    static func naturalCompare(_ lhs: String, _ rhs: String) -> Bool {
        let leftName = (lhs as NSString).lastPathComponent.lowercased()
        let rightName = (rhs as NSString).lastPathComponent.lowercased()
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

        return lhs.lowercased() < rhs.lowercased()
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
            let detail = errorText.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ComicArchiveError.extractionFailed(detail.isEmpty ? "Exit code \(process.terminationStatus)" : detail)
        }

        return output
    }

    static func runText(arguments: [String]) throws -> String {
        let data = try run(arguments: arguments)
        return String(data: data, encoding: .utf8) ?? ""
    }
}