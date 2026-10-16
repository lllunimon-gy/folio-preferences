import XCTest
@testable import Folio

final class PreferencesTests: XCTestCase {
    var suite: String!
    var defaults: UserDefaults!
    var store: Preferences!
    override func setUp() {
        suite = "FolioTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
        store = Preferences(defaults: defaults, namespace: "reader")
    }
    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    func testMissingAndStoredHaveDifferentOrigins() throws {
        let key = PreferenceKey("font", default: 16)
        XCTAssertEqual(try store.read(key).origin, .defaultValue)
        try store.set(20, for: key)
        let reopened = Preferences(defaults: defaults, namespace: "reader")
        XCTAssertEqual(try reopened.read(key).value, 20)
        XCTAssertEqual(try reopened.read(key).origin, .stored)
    }
    func testMigrationCommitsOnlyAfterSuccessfulDecode() throws {
        struct V1: Codable { let size: Int }
        struct V2: Codable, Equatable { let size: Int; let theme: String }
        let old = PreferenceKey("reader", default: V1(size: 14))
        try store.set(V1(size: 18), for: old)
        let new = PreferenceKey("reader", default: V2(size: 14, theme: "light"), version: 2,
                                migrations: [1: { bytes in
            let value = try JSONDecoder().decode(V1.self, from: bytes)
            return try JSONEncoder().encode(V2(size: value.size, theme: "light"))
        }])
        XCTAssertEqual(try store.read(new).origin, .migrated)
        XCTAssertEqual(try store.read(new).value, V2(size: 18, theme: "light"))
        XCTAssertEqual(try store.read(new).origin, .stored)
        XCTAssertThrowsError(try store.read(old)) { error in
            XCTAssertEqual(error as? PreferenceError, .futureVersion(stored: 2, supported: 1))
        }
    }
    func testInvalidMigrationPreservesOldValue() throws {
        let old = PreferenceKey("number", default: 0)
        try store.set(42, for: old)
        let new = PreferenceKey("number", default: 0, version: 2,
                                migrations: [1: { _ in Data("invalid".utf8) }])
        XCTAssertThrowsError(try store.read(new))
        XCTAssertEqual(try store.read(old).value, 42)
    }
    func testMissingMigrationAndCorruptionAreErrors() throws {
        let key = PreferenceKey("x", default: 0)
        try store.set(1, for: key)
        XCTAssertThrowsError(try store.read(PreferenceKey("x", default: 0, version: 2)))
        defaults.set(Data([0xff]), forKey: "folio.swift.6:reader.x")
        XCTAssertThrowsError(try store.read(key)) { error in
            XCTAssertEqual(error as? PreferenceError, .invalidEnvelope)
        }
    }
    func testNamespacesDoNotCollideAndRemoveRestoresDefault() throws {
        let other = Preferences(defaults: defaults, namespace: "another")
        let key = PreferenceKey("x", default: 7)
        try store.set(99, for: key)
        XCTAssertEqual(try other.read(key).value, 7)
        store.remove(key)
        XCTAssertEqual(try store.read(key).origin, .defaultValue)
    }
    func testObservationIsAsynchronousAndAllowsReentry() throws {
        let key = PreferenceKey("x", default: 0)
        let exp = expectation(description: "observer")
        let token = store.observe(key, queue: .main) { [self] in
            XCTAssertEqual(try? store.read(key).value, 1)
            exp.fulfill()
        }
        try store.set(1, for: key)
        wait(for: [exp], timeout: 2)
        store.removeObserver(token)
    }
    func testObjectiveCFacadeDoesNotCoerceWrongTypes() {
        let objc = FLPreferences(defaults: defaults, namespace: "legacy")
        objc.setString("hello", forKey: "x")
        XCTAssertNil(objc.number(forKey: "x"))
        XCTAssertEqual(objc.string(forKey: "x"), "hello")
    }
}
