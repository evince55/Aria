import XCTest
@testable import Aria___Music_Browser

@MainActor
final class LegacySubsonicCleanupTests: XCTestCase {
    private let suiteName = "LegacySubsonicCleanupTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func test_run_removesLegacyKeysAndPasswordOnce() {
        defaults.set("subsonic", forKey: "backend_server_kind")
        defaults.set("alice", forKey: "subsonic_username")
        var deletes = 0

        LegacySubsonicCleanup.run(defaults: defaults, deleteKeychainPassword: { deletes += 1 })

        XCTAssertNil(defaults.object(forKey: "backend_server_kind"))
        XCTAssertNil(defaults.object(forKey: "subsonic_username"))
        XCTAssertEqual(deletes, 1)

        LegacySubsonicCleanup.run(defaults: defaults, deleteKeychainPassword: { deletes += 1 })
        XCTAssertEqual(deletes, 1, "a later launch must not touch the Keychain again")
    }

    func test_run_leavesServerSettingsAlone() {
        defaults.set("https://music.example", forKey: "backend_url_override")
        defaults.set("key", forKey: "backend_api_key_override")

        LegacySubsonicCleanup.run(defaults: defaults, deleteKeychainPassword: {})

        XCTAssertEqual(defaults.string(forKey: "backend_url_override"), "https://music.example")
        XCTAssertEqual(defaults.string(forKey: "backend_api_key_override"), "key")
    }
}
