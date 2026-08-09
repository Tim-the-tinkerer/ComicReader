import Foundation

enum LaunchPathResolver {
    /// Rejoins command-line arguments that were split on spaces.
    /// e.g. `/Users/tim/Downloads/images` + `4.cbz` -> `/Users/tim/Downloads/images 4.cbz`
    static func comicURLs(from arguments: [String]) -> [URL] {
        guard !arguments.isEmpty else { return [] }

        var urls: [URL] = []
        var index = 0

        while index < arguments.count {
            var combined = arguments[index]
            var url = URL(fileURLWithPath: combined).standardizedFileURL

            while index + 1 < arguments.count, ComicFormat.detect(url: url) == nil {
                index += 1
                combined += " " + arguments[index]
                url = URL(fileURLWithPath: combined).standardizedFileURL
            }

            if ComicFormat.detect(url: url) != nil,
               FileManager.default.isReadableFile(atPath: url.path) {
                urls.append(url)
            }

            index += 1
        }

        return urls
    }
}