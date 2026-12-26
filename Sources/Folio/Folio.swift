import Foundation
@_exported import FolioObjC

public struct PreferenceKey<Value: Codable> {
    public let name: String
    public let defaultValue: Value
    public let version: Int
    /// Each function advances the payload from its dictionary key to the next version.
    public let migrations: [Int: (Data) throws -> Data]
    private let validate: (Value) -> Bool

    public init(_ name: String, default defaultValue: Value, version: Int = 1,
                migrations: [Int: (Data) throws -> Data] = [:],
                validate: @escaping (Value) -> Bool = { _ in true }) {
        precondition(version >= 1 && !name.isEmpty)
        self.name = name
        self.defaultValue = defaultValue
        self.version = version
        self.migrations = migrations
        self.validate = validate
    }

    fileprivate func check(_ value: Value) throws {
        guard validate(value) else { throw PreferenceError.invalidValue }
    }
}

public enum PreferenceError: Error, Equatable {
    case invalidEnvelope
    case futureVersion(stored: Int, supported: Int)
    case missingMigration(from: Int)
    case decodingFailed
    case invalidValue
    case writeConflict
}

public enum PreferenceOrigin: Equatable { case defaultValue, stored, migrated }
public struct PreferenceRead<Value> {
    public let value: Value
    public let origin: PreferenceOrigin
}

/// A point-in-time read. Keep this only for the duration of an edit.
public struct PreferencePreview<Value> {
    public let value: Value
    public let storedVersion: Int?
    public let targetVersion: Int
    public var needsMigration: Bool { storedVersion.map { $0 < targetVersion } ?? false }

    fileprivate let owner: UUID
    fileprivate let name: String
    fileprivate let expected: Data?
    fileprivate let migratedPayload: Data?
}

/// Use one instance per namespace. The comparison and write are local to that instance.
public final class Preferences {
    private struct Envelope: Codable { let version: Int; let payload: Data }
    private struct Observer {
        let key: String
        let queue: DispatchQueue
        let includeMigration: Bool
        let callback: (PreferenceChange) -> Void
    }

    private let defaults: UserDefaults
    private let prefix: String
    private let id = UUID()
    private let lock = NSRecursiveLock()
    private var observers: [UUID: Observer] = [:]

    public init(defaults: UserDefaults = .standard, namespace: String) {
        self.defaults = defaults
        self.prefix = "folio.swift.\(namespace.utf8.count):\(namespace)."
    }

    private func snapshot(_ name: String) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard let object = defaults.object(forKey: prefix + name) else { return nil }
        guard let data = object as? Data else { throw PreferenceError.invalidEnvelope }
        return data
    }

    /// Decode and validate a candidate without writing it. User code runs outside the lock.
    public func preview<T>(_ key: PreferenceKey<T>) throws -> PreferencePreview<T> {
        guard let data = try snapshot(key.name) else {
            try key.check(key.defaultValue)
            return PreferencePreview(value: key.defaultValue, storedVersion: nil, targetVersion: key.version,
                                     owner: id, name: key.name, expected: nil, migratedPayload: nil)
        }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.version >= 1 else { throw PreferenceError.invalidEnvelope }
        guard envelope.version <= key.version else {
            throw PreferenceError.futureVersion(stored: envelope.version, supported: key.version)
        }
        var payload = envelope.payload
        for version in envelope.version..<key.version {
            guard let migrate = key.migrations[version] else {
                throw PreferenceError.missingMigration(from: version)
            }
            payload = try migrate(payload)
        }
        guard let value = try? JSONDecoder().decode(T.self, from: payload) else {
            throw PreferenceError.decodingFailed
        }
        try key.check(value)
        return PreferencePreview(value: value, storedVersion: envelope.version, targetVersion: key.version,
                                 owner: id, name: key.name, expected: data,
                                 migratedPayload: envelope.version == key.version ? nil : payload)
    }

    public func read<T>(_ key: PreferenceKey<T>) throws -> PreferenceRead<T> {
        for _ in 0..<3 {
            let candidate = try preview(key)
            guard let payload = candidate.migratedPayload else {
                return PreferenceRead(value: candidate.value,
                                      origin: candidate.storedVersion == nil ? .defaultValue : .stored)
            }
            do {
                try commit(payload, for: key, checking: candidate, change: .migrated)
                return PreferenceRead(value: candidate.value, origin: .migrated)
            } catch PreferenceError.writeConflict { continue }
        }
        throw PreferenceError.writeConflict
    }

    /// Explicit replacement, including repair of a damaged or newer value.
    public func set<T>(_ value: T, for key: PreferenceKey<T>) throws {
        try key.check(value)
        try commit(JSONEncoder().encode(value), for: key, checking: nil, change: .set)
    }

    /// Fails if the raw value changed, including a write at the same version.
    public func set<T>(_ value: T, for key: PreferenceKey<T>, ifUnchanged preview: PreferencePreview<T>) throws {
        try key.check(value)
        try commit(JSONEncoder().encode(value), for: key, checking: preview, change: .set)
    }

    /// A conflicting write may run the transform again. Keep it free of side effects.
    @discardableResult
    public func update<T>(_ key: PreferenceKey<T>, _ transform: (inout T) throws -> Void) throws -> T {
        for _ in 0..<3 {
            let candidate = try preview(key)
            var next = candidate.value
            try transform(&next)
            try key.check(next)
            let payload = try JSONEncoder().encode(next)
            do {
                try commit(payload, for: key, checking: candidate, change: .set)
                return next
            } catch PreferenceError.writeConflict { continue }
        }
        throw PreferenceError.writeConflict
    }

    private func commit<T>(_ payload: Data, for key: PreferenceKey<T>,
                           checking preview: PreferencePreview<T>?, change: PreferenceChange) throws {
        let data = try JSONEncoder().encode(Envelope(version: key.version, payload: payload))
        lock.lock()
        defer { lock.unlock() }
        let storageKey = prefix + key.name
        if let preview {
            guard preview.owner == id, preview.name == key.name, preview.targetVersion == key.version else {
                throw PreferenceError.writeConflict
            }
            let current = defaults.object(forKey: storageKey)
            guard current == nil || current is Data,
                  current as? Data == preview.expected else { throw PreferenceError.writeConflict }
        }
        defaults.set(data, forKey: storageKey)
        enqueue(change, for: key.name)
    }

    public func remove<T>(_ key: PreferenceKey<T>) {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: prefix + key.name)
        enqueue(.removed, for: key.name)
    }

    // Enqueue in commit order. No observer callback is invoked synchronously.
    private func enqueue(_ change: PreferenceChange, for name: String) {
        for item in observers.values where item.key == name && (change != .migrated || item.includeMigration) {
            item.queue.async { item.callback(change) }
        }
    }

    /// Retain the returned token while observing. Includes successful migrations.
    public func subscribe<T>(_ key: PreferenceKey<T>, queue: DispatchQueue = .main,
                             callback: @escaping (PreferenceChange) -> Void) -> PreferenceSubscription {
        let id = UUID()
        let token = PreferenceSubscription(callback: callback) { [weak self] in self?.removeObserver(id) }
        lock.lock()
        observers[id] = Observer(key: key.name, queue: queue, includeMigration: true) { [weak token] in
            token?.deliver($0)
        }
        lock.unlock()
        return token
    }

    /// Legacy observers see explicit set/remove only.
    @discardableResult
    public func observe<T>(_ key: PreferenceKey<T>, queue: DispatchQueue = .main,
                           callback: @escaping () -> Void) -> UUID {
        lock.lock()
        defer { lock.unlock() }
        let id = UUID()
        observers[id] = Observer(key: key.name, queue: queue, includeMigration: false) { _ in callback() }
        return id
    }

    /// Already-enqueued legacy callbacks may still run.
    public func removeObserver(_ id: UUID) {
        lock.lock()
        let removed = observers.removeValue(forKey: id)
        lock.unlock()
        withExtendedLifetime(removed) {}
    }
}
