import Foundation

@main
struct ArchiveTest {
    static func main() throws {
        let paths = CommandLine.arguments.dropFirst()
        let urls: [URL]
        if paths.isEmpty {
            urls = [
                "/Users/tim/Downloads/images 4.cbz",
                "/Users/tim/Downloads/images 4.cb7",
                "/Users/tim/Downloads/Classic_Maid_Outfits.cbz",
            ].compactMap { path in
                FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
            }
        } else {
            urls = paths.map { URL(fileURLWithPath: String($0)) }
        }

        guard !urls.isEmpty else {
            print("No test archives found")
            return
        }

        for url in urls {
            print("=== \(url.lastPathComponent) ===")
            let archive = try ComicArchiveFactory.open(url: url)
            print("pages: \(archive.pages.count)")
            for page in archive.pages.prefix(2) {
                let data = try archive.data(for: page)
                print("  \(page.path) -> \(data.count) bytes")
            }
            print("OK")
        }
        print("ALL PASSED")
    }
}