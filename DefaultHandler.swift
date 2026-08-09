import AppKit
import CoreServices
import UniformTypeIdentifiers

/// Registers ComicReader as the default opener for comic archive types,
/// and ensures Launch Services picks up our document icons for those files.
enum DefaultHandler {
    static let comicExtensions = ["cbz", "cb7"]

    /// UTIs we export in Info.plist (own the extension tags + document icons).
    static let exportedTypeIdentifiers = [
        "cbz": "com.comicreader.cbz",
        "cb7": "com.comicreader.cb7"
    ]

    struct Status {
        let isDefaultForAll: Bool
        let missingExtensions: [String]
        let details: [String]
    }

    /// Whether we are running from a real `.app` bundle (required for default-app registration).
    static var isRunningAsAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension.lowercased() == "app"
    }

    static var applicationURL: URL {
        Bundle.main.bundleURL
    }

    static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.comicreader.app"
    }

    /// Tell Launch Services about this app so document types and icons are available.
    @discardableResult
    static func registerWithLaunchServices() -> Bool {
        guard isRunningAsAppBundle else { return false }
        let status = LSRegisterURL(applicationURL as CFURL, true)
        return status == noErr
    }

    /// Content types to claim as default: our exported UTIs plus any system/dynamic types for the extension.
    static func contentTypes() -> [(extension: String, type: UTType)] {
        var result: [(extension: String, type: UTType)] = []
        var seen = Set<String>()

        for ext in comicExtensions {
            var candidates: [UTType] = []
            if let exportedID = exportedTypeIdentifiers[ext],
               let exported = UTType(exportedID) {
                candidates.append(exported)
            }
            if let byExtension = UTType(filenameExtension: ext) {
                candidates.append(byExtension)
            }
            for type in candidates where seen.insert(type.identifier).inserted {
                result.append((ext, type))
            }
        }
        return result
    }

    static func currentStatus() -> Status {
        // Report one line per extension (prefer exported UTI, else extension-based).
        var missing: [String] = []
        var details: [String] = []
        let ourID = bundleIdentifier

        for ext in comicExtensions {
            let typesForExt = contentTypes().filter { $0.extension == ext }.map(\.type)
            guard let primary = typesForExt.first else {
                missing.append(ext)
                details.append(".\(ext) → (unknown type)")
                continue
            }

            // Consider us default if any registered type for this extension points at us,
            // or if the extension's default opener is our app.
            let handlerIDs = typesForExt.compactMap { defaultHandlerIdentifier(for: $0) }
            let isOurs = handlerIDs.contains(ourID)
                || defaultApplicationOpensExtension(ext)

            if isOurs {
                details.append(".\(ext) → ComicReader (icon: AppIcon)")
            } else if let handlerID = defaultHandlerIdentifier(for: primary) {
                let name = defaultHandlerDisplayName(for: primary) ?? handlerID
                missing.append(ext)
                details.append(".\(ext) → \(name)")
            } else {
                missing.append(ext)
                details.append(".\(ext) → (none)")
            }
        }

        return Status(
            isDefaultForAll: missing.isEmpty,
            missingExtensions: missing,
            details: details
        )
    }

    static func makeDefault(completion: @escaping (Result<Void, Error>) -> Void) {
        guard isRunningAsAppBundle else {
            completion(.failure(DefaultHandlerError.notAppBundle))
            return
        }

        let appURL = applicationURL
        let types = contentTypes()
        guard !types.isEmpty else {
            completion(.failure(DefaultHandlerError.noContentTypes))
            return
        }

        // Register document types + icons, then claim default role for each type.
        registerWithLaunchServices()

        if #available(macOS 12.0, *) {
            setDefaultModern(appURL: appURL, types: types) { result in
                registerWithLaunchServices()
                notifyFinderIconsMayHaveChanged()
                completion(result)
            }
        } else {
            setDefaultLegacy(types: types) { result in
                registerWithLaunchServices()
                notifyFinderIconsMayHaveChanged()
                completion(result)
            }
        }
    }

    // MARK: - Private

    private static func defaultHandlerIdentifier(for type: UTType) -> String? {
        if #available(macOS 12.0, *) {
            guard let url = NSWorkspace.shared.urlForApplication(toOpen: type) else { return nil }
            return Bundle(url: url)?.bundleIdentifier
        }
        return LSCopyDefaultRoleHandlerForContentType(
            type.identifier as CFString,
            LSRolesMask.all
        )?.takeRetainedValue() as String?
    }

    private static func defaultHandlerDisplayName(for type: UTType) -> String? {
        if #available(macOS 12.0, *) {
            guard let url = NSWorkspace.shared.urlForApplication(toOpen: type) else { return nil }
            return FileManager.default.displayName(atPath: url.path)
        }
        guard let id = defaultHandlerIdentifier(for: type),
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else {
            return nil
        }
        return FileManager.default.displayName(atPath: url.path)
    }

    private static func defaultApplicationOpensExtension(_ ext: String) -> Bool {
        // Probe with a temporary path so Launch Services resolves by extension.
        let probe = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("comicreader-probe.\(ext)")
        if #available(macOS 12.0, *) {
            guard let appURL = NSWorkspace.shared.urlForApplication(toOpen: probe) else { return false }
            return Bundle(url: appURL)?.bundleIdentifier == bundleIdentifier
        }
        guard let appURL = LSCopyDefaultApplicationURLForURL(
            probe as CFURL,
            LSRolesMask.all,
            nil
        )?.takeRetainedValue() as URL? else {
            return false
        }
        return Bundle(url: appURL)?.bundleIdentifier == bundleIdentifier
    }

    private static func notifyFinderIconsMayHaveChanged() {
        // Nudge the workspace; Finder may still need a moment (or relaunch) for icon cache.
        NSWorkspace.shared.noteFileSystemChanged(applicationURL.path)
    }

    @available(macOS 12.0, *)
    private static func setDefaultModern(
        appURL: URL,
        types: [(extension: String, type: UTType)],
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        let group = DispatchGroup()
        let lock = NSLock()
        var firstError: Error?

        for (_, type) in types {
            group.enter()
            NSWorkspace.shared.setDefaultApplication(at: appURL, toOpen: type) { error in
                if let error {
                    lock.lock()
                    if firstError == nil {
                        firstError = error
                    }
                    lock.unlock()
                }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            if let firstError {
                completion(.failure(firstError))
            } else {
                completion(.success(()))
            }
        }
    }

    private static func setDefaultLegacy(
        types: [(extension: String, type: UTType)],
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        let ourID = bundleIdentifier as CFString
        for (_, type) in types {
            let status = LSSetDefaultRoleHandlerForContentType(
                type.identifier as CFString,
                LSRolesMask.all,
                ourID
            )
            if status != noErr {
                DispatchQueue.main.async {
                    completion(.failure(DefaultHandlerError.launchServicesFailed(status)))
                }
                return
            }
        }
        DispatchQueue.main.async {
            completion(.success(()))
        }
    }
}

enum DefaultHandlerError: LocalizedError {
    case notAppBundle
    case noContentTypes
    case launchServicesFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .notAppBundle:
            return "ComicReader must be run as ComicReader.app to become the default handler."
        case .noContentTypes:
            return "Could not resolve CBZ/CB7 content types on this system."
        case .launchServicesFailed(let status):
            return "Launch Services could not update the default app (error \(status))."
        }
    }
}
