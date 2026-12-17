import UIKit

/// An isolated app, signed for its own Keychain only. Never opens a Telegram account.
@main
final class StorageProbe: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        let path = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let step = CommandLine.arguments.contains("--relaunch") ? "second" : "first"
        let outcome: String
        do {
            try self.probe(first: step == "first")
            outcome = "PASS: \(step) launch, persistent database key, private Keychain and extension isolation"
        } catch {
            outcome = "FAIL: \(step) launch: \(error)"
        }
        try! outcome.write(to: path.appendingPathComponent(step), atomically: true, encoding: .utf8)
        return true
    }

    private func probe(first: Bool) throws {
        let id = Bundle.main.bundleIdentifier!
        let storage = try SGAppStorage.current.get()
        let root = storage.container.appendingPathComponent("telegram-data")
        let attributes = try root.resourceValues(forKeys: [.isExcludedFromBackupKey])
        guard storage.isPrivate, attributes.isExcludedFromBackup == true else { throw PasscodeError.unavailable }
        let env = PasscodeEnvironment.shared
        try env.configure(PasscodeConfiguration(appGroupIdentifier: "group." + id, processRole: .mainApp, privateContainer: true),
                          privateAccessGroup: { BuildConfig.keychainAccessGroup(baseAppBundleId: id) })
        let group = try env.sharedAccessGroup()
        guard group == (try env.privateAccessGroup()), group.hasSuffix("." + id), !group.hasPrefix("group.") else {
            throw PasscodeError.unavailable
        }
        let other = PasscodeEnvironment()
        do {
            try other.configure(PasscodeConfiguration(appGroupIdentifier: "group." + id, processRole: .appExtension, privateContainer: true))
            throw PasscodeError.corrupted
        } catch PasscodeError.unavailable {}
        let crypto = BuildConfig.deviceSpecificEncryptionParameters(root.path, baseAppBundleId: id)
        let token = crypto.key + crypto.salt
        let keychain = PasscodeKeychain()
        if first {
            try keychain.write(token, account: "test.fixture")
        }
        let readBack = try keychain.read("test.fixture")
        guard token.count == 48, readBack == token else { throw PasscodeError.corrupted }
        if !first { try keychain.remove("test.fixture") }
    }
}
