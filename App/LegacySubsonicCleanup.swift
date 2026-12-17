import Foundation
import Security

/// Removes what the retired Subsonic integration left on a device: the server
/// type and username in `UserDefaults`, and the password in the Keychain.
///
/// Runs at every launch, but a flag makes every run after the first a no-op,
/// so the Keychain is touched once per install.
enum LegacySubsonicCleanup {
    static let doneKey = "legacy_subsonic_cleanup_done"
    static let legacyDefaultsKeys = ["backend_server_kind", "subsonic_username"]

    static func run(defaults: UserDefaults = .standard,
                    deleteKeychainPassword: () -> Void = LegacySubsonicCleanup.removeKeychainPassword) {
        guard !defaults.bool(forKey: doneKey) else { return }
        for key in legacyDefaultsKeys {
            defaults.removeObject(forKey: key)
        }
        deleteKeychainPassword()
        defaults.set(true, forKey: doneKey)
    }

    /// The service and account the old `KeychainStore` wrote the password under.
    static func removeKeychainPassword() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.aria.music.credentials",
            kSecAttrAccount as String: "subsonic.password",
        ]
        SecItemDelete(query as CFDictionary)
    }
}
