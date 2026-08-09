import AppKit
import Foundation

/// Update checks default to **GitHub Releases** for this project.
///
/// Default source:
/// `https://api.github.com/repos/Tim-the-tinkerer/ComicReader/releases/latest`
///
/// Optional override (JSON appcast) via Preferences or Info.plist `ComicReaderUpdateFeedURL`:
/// ```json
/// {
///   "version": "1.0.9",
///   "build": "10",
///   "url": "https://github.com/…/releases/download/…/ComicReader.dmg",
///   "notes": "What’s new"
/// }
/// ```
enum UpdateChecker {
    static let feedURLDefaultsKey = "ComicReader.updateFeedURL"
    static let checkOnLaunchDefaultsKey = "ComicReader.checkUpdatesOnLaunch"
    static let infoPlistFeedKey = "ComicReaderUpdateFeedURL"

    /// Public project page and release home.
    static let githubProjectURL = URL(string: "https://github.com/Tim-the-tinkerer/ComicReader")!
    static let githubReleasesURL = URL(string: "https://github.com/Tim-the-tinkerer/ComicReader/releases")!
    static let githubRepoSlug = "Tim-the-tinkerer/ComicReader"

    /// Default update endpoint (GitHub Releases API).
    static let defaultGitHubReleasesAPI = URL(
        string: "https://api.github.com/repos/Tim-the-tinkerer/ComicReader/releases/latest"
    )!

    struct Feed: Decodable {
        let version: String
        let build: String?
        let url: String
        let notes: String?
    }

    private struct GitHubRelease: Decodable {
        let tagName: String
        let name: String?
        let body: String?
        let htmlURL: String
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case assets
        }

        struct Asset: Decodable {
            let name: String
            let browserDownloadURL: String

            enum CodingKeys: String, CodingKey {
                case name
                case browserDownloadURL = "browser_download_url"
            }
        }
    }

    enum CheckResult {
        case upToDate(current: String)
        case updateAvailable(feed: Feed, current: String)
        case notConfigured
        case failed(String)
    }

    static var checkOnLaunch: Bool {
        get {
            if UserDefaults.standard.object(forKey: checkOnLaunchDefaultsKey) == nil {
                return false
            }
            return UserDefaults.standard.bool(forKey: checkOnLaunchDefaultsKey)
        }
        set { UserDefaults.standard.set(newValue, forKey: checkOnLaunchDefaultsKey) }
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static var currentBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Custom appcast URL if the user/plist overrides the default GitHub source.
    static var customFeedURL: URL? {
        if let custom = UserDefaults.standard.string(forKey: feedURLDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty,
           let url = URL(string: custom) {
            return url
        }
        if let plist = Bundle.main.object(forInfoDictionaryKey: infoPlistFeedKey) as? String,
           !plist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let url = URL(string: plist.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return url
        }
        return nil
    }

    /// Effective check URL: custom appcast, else GitHub Releases API.
    static var feedURL: URL? {
        customFeedURL ?? defaultGitHubReleasesAPI
    }

    static var feedURLDisplayString: String {
        if let custom = customFeedURL {
            return custom.absoluteString
        }
        return "GitHub Releases (\(githubRepoSlug))"
    }

    static var isUsingGitHubDefault: Bool {
        customFeedURL == nil
    }

    static func check(completion: @escaping (CheckResult) -> Void) {
        guard let feedURL else {
            DispatchQueue.main.async { completion(.notConfigured) }
            return
        }

        var request = URLRequest(url: feedURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        // GitHub API prefers an explicit Accept header.
        if isGitHubAPIURL(feedURL) {
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("ComicReader-UpdateCheck", forHTTPHeaderField: "User-Agent")
        }

        URLSession.shared.dataTask(with: request) { data, response, error in
            let finish: (CheckResult) -> Void = { result in
                DispatchQueue.main.async { completion(result) }
            }

            if let error {
                finish(.failed(error.localizedDescription))
                return
            }
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 && isGitHubAPIURL(feedURL) {
                    finish(.failed("No GitHub releases found yet. Publish a release at \(githubReleasesURL.absoluteString)"))
                    return
                }
                if !(200...299).contains(http.statusCode) {
                    finish(.failed("Server returned HTTP \(http.statusCode)."))
                    return
                }
            }
            guard let data else {
                finish(.failed("Empty response from update feed."))
                return
            }

            do {
                let feed: Feed
                if isGitHubAPIURL(feedURL) {
                    feed = try feedFromGitHubRelease(data: data)
                } else {
                    feed = try JSONDecoder().decode(Feed.self, from: data)
                }

                let current = currentVersion
                if isRemoteNewer(remote: feed.version, local: current)
                    || isRemoteBuildNewer(feed: feed) {
                    finish(.updateAvailable(feed: feed, current: current))
                } else {
                    finish(.upToDate(current: current))
                }
            } catch {
                finish(.failed("Could not parse update info: \(error.localizedDescription)"))
            }
        }.resume()
    }

    private static func isGitHubAPIURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "api.github.com" && url.path.contains("/releases")
    }

    private static func feedFromGitHubRelease(data: Data) throws -> Feed {
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        let version = normalizeVersionTag(release.tagName)
        let downloadURL = preferredDMGURL(from: release) ?? release.htmlURL
        let notes: String? = {
            let body = release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !body.isEmpty { return body }
            if let name = release.name, !name.isEmpty { return name }
            return "Release \(release.tagName) — \(githubRepoSlug)"
        }()

        return Feed(
            version: version,
            build: nil,
            url: downloadURL,
            notes: notes
        )
    }

    /// Prefer a DMG matching this Mac’s architecture, else any DMG, else nil.
    private static func preferredDMGURL(from release: GitHubRelease) -> String? {
        let dmgs = release.assets.filter { $0.name.lowercased().hasSuffix(".dmg") }
        guard !dmgs.isEmpty else { return nil }

        #if arch(arm64)
        let archHints = ["arm64", "aarch64", "apple-silicon", "m1", "m2"]
        #else
        let archHints = ["x86_64", "x86", "intel", "amd64"]
        #endif

        if let match = dmgs.first(where: { asset in
            let name = asset.name.lowercased()
            return archHints.contains { name.contains($0) }
        }) {
            return match.browserDownloadURL
        }
        // Prefer names like ComicReader-latest.dmg
        if let latest = dmgs.first(where: { $0.name.lowercased().contains("latest") }) {
            return latest.browserDownloadURL
        }
        return dmgs.first?.browserDownloadURL
    }

    static func normalizeVersionTag(_ tag: String) -> String {
        var t = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.lowercased().hasPrefix("v") {
            t = String(t.dropFirst())
        }
        return t
    }

    /// Compare dotted numeric versions (1.0.9 vs 1.0.10).
    static func isRemoteNewer(remote: String, local: String) -> Bool {
        let r = normalizeVersionTag(remote).split(separator: ".").map(String.init)
        let l = normalizeVersionTag(local).split(separator: ".").map(String.init)
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rs = i < r.count ? r[i] : "0"
            let ls = i < l.count ? l[i] : "0"
            let rn = Int(rs)
            let ln = Int(ls)
            if let rn, let ln {
                if rn != ln { return rn > ln }
            } else if rs != ls {
                return rs > ls
            }
        }
        return false
    }

    private static func isRemoteBuildNewer(feed: Feed) -> Bool {
        let remote = normalizeVersionTag(feed.version)
        let local = normalizeVersionTag(currentVersion)
        guard !isRemoteNewer(remote: remote, local: local),
              remote == local,
              let remoteBuild = feed.build,
              let rb = Int(remoteBuild),
              let lb = Int(currentBuild) else {
            return false
        }
        return rb > lb
    }

    static func present(result: CheckResult, from window: NSWindow? = nil) {
        let alert = NSAlert()
        switch result {
        case .upToDate(let current):
            alert.messageText = "You’re Up to Date"
            var text = "ComicReader \(current) is the latest version."
            if isUsingGitHubDefault {
                text += "\n\nSource: GitHub Releases\n\(githubReleasesURL.absoluteString)"
            }
            alert.informativeText = text
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            if isUsingGitHubDefault {
                alert.addButton(withTitle: "Open GitHub")
            }
            let response = run(alert, on: window)
            if response == .alertSecondButtonReturn {
                NSWorkspace.shared.open(githubReleasesURL)
            }

        case .updateAvailable(let feed, let current):
            alert.messageText = "Update Available"
            var body = "ComicReader \(feed.version) is available (you have \(current))."
            if let notes = feed.notes, !notes.isEmpty {
                let trimmed = notes.count > 500 ? String(notes.prefix(500)) + "…" : notes
                body += "\n\n\(trimmed)"
            }
            body += "\n\nDownloads: \(githubReleasesURL.absoluteString)"
            alert.informativeText = body
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Download")
            alert.addButton(withTitle: "View on GitHub")
            alert.addButton(withTitle: "Later")
            let response = run(alert, on: window)
            if response == .alertFirstButtonReturn, let url = URL(string: feed.url) {
                NSWorkspace.shared.open(url)
            } else if response == .alertSecondButtonReturn {
                NSWorkspace.shared.open(githubReleasesURL)
            }

        case .notConfigured:
            alert.messageText = "Updates Not Configured"
            alert.informativeText = """
            No update source is available.

            By default ComicReader checks GitHub Releases:
            \(githubReleasesURL.absoluteString)

            You can also set a custom JSON appcast URL in Preferences.
            """
            alert.alertStyle = .informational
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Open GitHub")
            let response = run(alert, on: window)
            if response == .alertSecondButtonReturn {
                NSWorkspace.shared.open(githubProjectURL)
            }

        case .failed(let message):
            alert.messageText = "Update Check Failed"
            alert.informativeText = message + "\n\nProject: \(githubProjectURL.absoluteString)"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Open GitHub")
            let response = run(alert, on: window)
            if response == .alertSecondButtonReturn {
                NSWorkspace.shared.open(githubProjectURL)
            }
        }
    }

    @discardableResult
    private static func run(_ alert: NSAlert, on window: NSWindow?) -> NSApplication.ModalResponse {
        _ = window
        return alert.runModal()
    }
}
