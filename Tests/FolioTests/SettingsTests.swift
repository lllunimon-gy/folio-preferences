import XCTest
@testable import Folio

final class SettingsTests: XCTestCase {
    private let suite = "dev.gy.folio.tests.\(UUID())"
    private lazy var defaults = UserDefaults(suiteName: suite)!
    private lazy var store = Preferences(defaults: defaults, namespace: "reader")
    private let old = PreferenceKey("font", default: 16)

    override func tearDown() { defaults.removePersistentDomain(forName: suite) }

    func testPreviewTransformsButDoesNotCommitOrNotify() throws {
        try store.set(18, for: old)
        let v3 = PreferenceKey("font", default: 16, version: 3, migrations: [
            1: { _ in Data("19".utf8) }, 2: { _ in Data("20".utf8) }
        ])
        let queue = DispatchQueue(label: "test")
        var notifications = 0
        let token = store.subscribe(v3, queue: queue) { _ in notifications += 1 }
        let preview = try store.preview(v3)
        XCTAssertEqual(preview.value, 20)
        XCTAssertEqual(preview.storedVersion, 1)
        XCTAssertEqual(preview.targetVersion, 3)
        XCTAssertTrue(preview.needsMigration)
        XCTAssertEqual(try store.read(old).value, 18)
        queue.sync { XCTAssertEqual(notifications, 0) }
        XCTAssertEqual(try store.read(v3).origin, .migrated)
        queue.sync { XCTAssertEqual(notifications, 1) }
        token.cancel()
        XCTAssertEqual(try Preferences(defaults: defaults, namespace: "reader").read(v3).origin, .stored)
    }

    func testReentrantMigrationReadsSiblingAndCannotReplaceNewValue() throws {
        let unit = PreferenceKey("unit", default: 2)
        try store.set(15, for: old)
        let v2 = PreferenceKey("font", default: 16, version: 2)
        let candidate = PreferenceKey("font", default: 16, version: 2, migrations: [1: { [self] _ in
            let scale = try store.read(unit).value
            try store.set(23, for: v2)
            return Data(String(15 * scale).utf8)
        }])
        let done = expectation(description: "read finishes without nested lock")
        DispatchQueue.global().async { [self] in
            defer { done.fulfill() }
            do {
                let result = try store.read(candidate)
                XCTAssertEqual(result.value, 23)
                XCTAssertEqual(result.origin, .stored)
            } catch { XCTFail("\(error)") }
        }
        wait(for: [done], timeout: 3)
    }

    func testConflictsStopRetryingAndPreserveLastWriter() throws {
        try store.set(16, for: old)
        var count = 0
        let v2 = PreferenceKey("font", default: 16, version: 2, migrations: [1: { [self] bytes in
            count += 1
            try store.set(16 + count, for: old)
            return bytes
        }])
        XCTAssertThrowsError(try store.read(v2)) {
            XCTAssertEqual($0 as? PreferenceError, .writeConflict)
        }
        XCTAssertEqual(count, 3)
        XCTAssertEqual(try store.read(old).value, 19)
    }

    func testConditionalEditChecksSameVersionAndMissingValue() throws {
        let missing = try store.preview(old)
        try store.set(17, for: old)
        XCTAssertThrowsError(try store.set(20, for: old, ifUnchanged: missing))
        let original = try store.preview(old)
        try store.set(19, for: old)
        XCTAssertThrowsError(try store.set(21, for: old, ifUnchanged: original))
        let another = PreferenceKey("other", default: 16)
        XCTAssertThrowsError(try store.set(25, for: another, ifUnchanged: original))
        XCTAssertEqual(try store.read(old).value, 19)
        try store.set(18, for: old, ifUnchanged: store.preview(old))
        XCTAssertEqual(try store.read(old).value, 18)
    }

    func testValidationProtectsBothWritesAndMigrations() throws {
        let settings = PreferenceKey("font", default: 16, version: 2,
                                     migrations: [1: { _ in Data("101".utf8) }], validate: { (12...30).contains($0) })
        try store.set(20, for: old)
        XCTAssertThrowsError(try store.read(settings)) { XCTAssertEqual($0 as? PreferenceError, .invalidValue) }
        XCTAssertThrowsError(try store.set(99, for: settings))
        XCTAssertEqual(try store.read(old).value, 20)
        store.remove(old)
        XCTAssertNil(try store.preview(settings).storedVersion)
    }

    func testTypedEventsCanBeCancelledEvenWhenEnqueued() throws {
        let queue = DispatchQueue(label: "serial")
        var changes: [PreferenceChange] = []
        let token = store.subscribe(old, queue: queue) { changes.append($0) }
        try store.set(17, for: old)
        store.remove(old)
        queue.sync { XCTAssertEqual(changes, [.set, .removed]) }
        queue.suspend()
        try store.set(18, for: old)
        token.cancel()
        token.cancel()
        queue.resume()
        queue.sync { XCTAssertEqual(changes, [.set, .removed]) }
        var other: PreferenceSubscription? = store.subscribe(old, queue: queue) { _ in XCTFail("released subscription") }
        XCTAssertNotNil(other)
        other = nil
        store.remove(old)
        queue.sync {}
    }

    func testConcurrentUpdatesDoNotLoseAcknowledgedIncrements() throws {
        let key = PreferenceKey("count", default: 0)
        let preferences = store
        let guardLock = NSLock()
        var completed = 0
        DispatchQueue.concurrentPerform(iterations: 60) { _ in
            do {
                _ = try preferences.update(key) { $0 += 1 }
                guardLock.lock()
                completed += 1
                guardLock.unlock()
            } catch PreferenceError.writeConflict { /* a failed edit was not acknowledged */ }
            catch { XCTFail("\(error)") }
        }
        XCTAssertGreaterThan(completed, 0)
        XCTAssertEqual(try store.read(key).value, completed)
    }
}

extension SettingsTests {
    func testForeignPreviewAndWrongTypeCannotBeMistakenForAbsence() throws {
        let missing = try store.preview(old)
        let other = Preferences(defaults: defaults, namespace: "reader")
        XCTAssertThrowsError(try other.set(18, for: old, ifUnchanged: missing))
        defaults.set("unexpected", forKey: "folio.swift.6:reader.font")
        XCTAssertThrowsError(try store.set(20, for: old, ifUnchanged: missing))
        XCTAssertEqual(defaults.string(forKey: "folio.swift.6:reader.font"), "unexpected")
        try store.set(19, for: old)
        XCTAssertEqual(try store.read(old).value, 19)
    }

    func testObjectiveCImportCopiesOnlyIntoAnEmptyTarget() throws {
        let legacy = FLPreferences(defaults: defaults, namespace: "reader")
        legacy.setNumber(22, forKey: "font")
        let target = try store.preview(old)
        XCTAssertNil(target.storedVersion)
        let size = try XCTUnwrap(legacy.number(forKey: "font")).intValue
        try store.set(size, for: old, ifUnchanged: target)
        XCTAssertEqual(try store.read(old).value, 22)
        XCTAssertThrowsError(try store.set(17, for: old, ifUnchanged: target))
        XCTAssertEqual(legacy.number(forKey: "font")?.intValue, 22)
    }

    func testUpdateTransformErrorIsNeverRetriedAsAnInternalConflict() throws {
        var attempts = 0
        XCTAssertThrowsError(try store.update(old) { _ in
            attempts += 1
            throw PreferenceError.writeConflict
        })
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(try store.read(old).origin, .defaultValue)
    }
}
