import Foundation
@_exported import FolioObjC

public struct PreferenceKey<Value: Codable> {
    public let name: String
    public let defaultValue: Value
    public let version: Int
    /// The key is the source version; each function advances exactly one version.
    public let migrations: [Int: (Data) throws -> Data]

    public init(_ name: String, default defaultValue: Value, version: Int = 1,
                migrations: [Int: (Data) throws -> Data] = [:]) {
        precondition(version >= 1 && !name.isEmpty)
        self.name = name
        self.defaultValue = defaultValue
        self.version = version
        self.migrations = migrations
    }
}

public enum PreferenceError: Error, Equatable {
    case invalidEnvelope
    case futureVersion(stored: Int, supported: Int)
    case missingMigration(from: Int)
    case decodingFailed
}

public enum PreferenceOrigin: Equatable { case defaultValue, stored, migrated }
public struct PreferenceRead<Value> {
    public let value: Value
    public let origin: PreferenceOrigin
}

/// One instance serializes its own operations. Use one instance per namespace.
public final class Preferences {
    private struct Envelope: Codable { let version: Int; let payload: Data }
    private struct Observer { let key: String; let queue: DispatchQueue; let callback: () -> Void }
    private let defaults: UserDefaults
    private let prefix: String
    private let lock = NSLock()
    private var observers: [UUID: Observer] = [:]

    public init(defaults: UserDefaults = .standard, namespace: String) {
        self.defaults = defaults
        // Length prefix prevents ambiguous namespace/key concatenation.
        self.prefix = "folio.swift.\(namespace.utf8.count):\(namespace)."
    }

    public func read<T>(_ key: PreferenceKey<T>) throws -> PreferenceRead<T> {
        lock.lock()
        defer { lock.unlock() }
        let storageKey = prefix + key.name
        guard let raw = defaults.object(forKey: storageKey) else {
            return PreferenceRead(value: key.defaultValue, origin: .defaultValue)
        }
        guard let data = raw as? Data,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.version >= 1 else { throw PreferenceError.invalidEnvelope }
        guard envelope.version <= key.version else {
            throw PreferenceError.futureVersion(stored: envelope.version, supported: key.version)
        }
        var payload = envelope.payload
        var version = envelope.version
        // Work on temporary values. A failed migration leaves the original bytes intact.
        while version < key.version {
            guard let migration = key.migrations[version] else {
                throw PreferenceError.missingMigration(from: version)
            }
            payload = try migration(payload)
            version += 1
        }
        guard let value = try? JSONDecoder().decode(T.self, from: payload) else {
            throw PreferenceError.decodingFailed
        }
        if version != envelope.version {
            let updated = try JSONEncoder().encode(Envelope(version: version, payload: payload))
            defaults.set(updated, forKey: storageKey)
        }
        return PreferenceRead(value: value, origin: version == envelope.version ? .stored : .migrated)
    }

    public func set<T>(_ value: T, for key: PreferenceKey<T>) throws {
        // Encoding can execute user code. Do it outside the lock, before touching the store.
        let payload = try JSONEncoder().encode(value)
        let encoded = try JSONEncoder().encode(Envelope(version: key.version, payload: payload))
        lock.lock()
        defaults.set(encoded, forKey: prefix + key.name)
        let callbacks = observers.values.filter { $0.key == key.name }
        lock.unlock()
        callbacks.forEach { item in item.queue.async(execute: item.callback) }
    }

    public func remove<T>(_ key: PreferenceKey<T>) {
        lock.lock()
        defaults.removeObject(forKey: prefix + key.name)
        let callbacks = observers.values.filter { $0.key == key.name }
        lock.unlock()
        callbacks.forEach { item in item.queue.async(execute: item.callback) }
    }

    /// Notifications are per instance, for explicit set/remove only. No cross-process promise.
    @discardableResult
    public func observe<T>(_ key: PreferenceKey<T>, queue: DispatchQueue = .main,
                           callback: @escaping () -> Void) -> UUID {
        lock.lock(); defer { lock.unlock() }
        let id = UUID()
        observers[id] = Observer(key: key.name, queue: queue, callback: callback)
        return id
    }

    /// Already-enqueued callbacks may still execute after removal.
    public func removeObserver(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        observers[id] = nil
    }
}
