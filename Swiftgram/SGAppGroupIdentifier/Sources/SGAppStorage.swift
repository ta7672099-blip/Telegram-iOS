import Foundation

/// One storage choice per installation. Never point group cleanup at Application Support itself.
public struct SGAppStorage {
    public enum Failure: Error {
        case missingGroup
        case unavailable
    }

    public let container: URL
    public let isPrivate: Bool

    public static let current: Result<SGAppStorage, Error> = Result {
        let manager = FileManager.default
        let isExtension = Bundle.main.bundlePath.hasSuffix(".appex")
        var group: URL?
        #if os(iOS)
        group = manager.containerURL(forSecurityApplicationGroupIdentifier: sgAppGroupIdentifier())
        #if targetEnvironment(simulator)
        // Simulators can vend a group URL even when running without entitlements.
        if CommandLine.arguments.contains("--sg-no-app-group") { group = nil }
        #endif
        #endif
        if isExtension {
            guard let group else { throw Failure.missingGroup }
            return SGAppStorage(container: group, isPrivate: false)
        }
        let support = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return try resolve(group: group, support: support, defaults: .standard)
    }

    static func resolve(group: URL?, support: URL, defaults: UserDefaults) throws -> SGAppStorage {
        let manager = FileManager.default
        let preference = "sg.storageMode.v1"
        let previous = defaults.string(forKey: preference)
        let local = support.appendingPathComponent("SwiftgramStandalone", isDirectory: true)
        let useLocal = previous == "private" || (previous == nil && manager.fileExists(atPath: local.path))
        let storage: SGAppStorage
        if let group, !useLocal {
            storage = SGAppStorage(container: group, isPrivate: false)
        } else {
            // A transient failure must never reset a previously shared account or its keys.
            guard previous != "shared" else { throw Failure.missingGroup }
            guard previous != "private" || manager.fileExists(atPath: local.path) else { throw Failure.unavailable }
            storage = SGAppStorage(container: local, isPrivate: true)
        }

        // The upstream upgrader creates this asynchronously. The encryption key needs it now.
        let root = storage.container.appendingPathComponent("telegram-data", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var protectedRoot = root
        try protectedRoot.setResourceValues(values)
        #endif
        defaults.set(storage.isPrivate ? "private" : "shared", forKey: preference)
        return storage
    }
}
