import SwiftUI
import Folio

enum Paper: String, CaseIterable, Codable {
    case light, paper, night
    var title: String {
        switch self {
        case .light: return "白昼"
        case .paper: return "羊皮纸"
        case .night: return "夜读"
        }
    }
    var background: Color {
        switch self {
        case .light: return .white
        case .paper: return Color(red: 0.99, green: 0.95, blue: 0.85)
        case .night: return Color(red: 0.12, green: 0.16, blue: 0.2)
        }
    }
    var ink: Color {
        self == .night ? .white : Color(red: 0.19, green: 0.16, blue: 0.12)
    }
}

struct ReadingStyle: Codable {
    var size: Int
    var theme: Paper
    var spacing: Int

    init(size: Int = 18, theme: Paper = .paper, spacing: Int = 8) {
        self.size = size
        self.theme = theme
        self.spacing = spacing
    }

    // Older 0.1 examples already wrote v2, without spacing.
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        size = try fields.decode(Int.self, forKey: .size)
        theme = try fields.decode(Paper.self, forKey: .theme)
        spacing = try fields.decodeIfPresent(Int.self, forKey: .spacing) ?? 8
    }
}

private struct V1: Codable { let size: Int }

@MainActor
final class Reader: ObservableObject {
    private static let old = PreferenceKey("settings", default: V1(size: 16))
    private static let key = PreferenceKey("settings", default: ReadingStyle(), version: 2, migrations: [
        1: { raw in
            let previous = try JSONDecoder().decode(V1.self, from: raw)
            return try JSONEncoder().encode(ReadingStyle(size: previous.size))
        }
    ], validate: { (14...28).contains($0.size) && (2...14).contains($0.spacing) })

    private let defaults: UserDefaults
    private let store: Preferences
    private let legacy: FLPreferences
    private let namespace: String
    private var token: PreferenceSubscription?
    private var preview: PreferencePreview<ReadingStyle>?
    let laboratory: Bool

    @Published private(set) var value = ReadingStyle()
    @Published private(set) var status = "默认样式"
    @Published private(set) var lastChange = "尚未修改"
    @Published private(set) var issue: String?
    @Published private(set) var legacySize: Int?
    @Published private(set) var pendingMigration = false

    init(laboratory: Bool = false) {
        self.laboratory = laboratory
        let stage = ProcessInfo.processInfo.environment["FOLIO_SMOKE"]
        let name = laboratory ? "laboratory" : (stage == nil ? "reader" : "relaunch")
        let defaults = UserDefaults(suiteName: "dev.gy.folio.example") ?? .standard
        self.defaults = defaults
        namespace = name
        store = Preferences(defaults: defaults, namespace: name)
        legacy = FLPreferences(defaults: defaults, namespace: name)
        token = store.subscribe(Self.key) { [weak self] change in
            switch change {
            case .set: self?.lastChange = "已保存"
            case .removed: self?.lastChange = "已复位"
            case .migrated: self?.lastChange = "已从 v1 升级"
            }
        }
        if !laboratory, let stage { smoke(stage) }
        inspect()
    }

    private func attempt(_ operation: () throws -> Void) {
        do { try operation() }
        catch {
            preview = nil
            pendingMigration = false
            status = "原数据保留"
            switch error as? PreferenceError {
            case .some(.futureVersion): issue = "这份配置来自新版应用。请先升级应用。"
            case .some(.writeConflict): issue = "配置已更改，请重新预览。"
            case .some(.invalidValue): issue = "字号或行距超出范围。"
            default: issue = "无法读取这份配置。可单独复位阅读样式。"
            }
        }
    }

    func inspect() {
        legacySize = legacy.number(forKey: "size")?.intValue
        attempt {
            let result = try store.preview(Self.key)
            preview = result
            value = result.value
            issue = nil
            pendingMigration = result.needsMigration
            status = result.needsMigration ? "v1 → v2 待确认" : result.storedVersion == nil ? "默认样式" : "已存储 · v2"
        }
    }

    func edit<T>(_ path: WritableKeyPath<ReadingStyle, T>, _ next: T) {
        guard let preview, !pendingMigration else { return }
        attempt {
            var style = preview.value
            style[keyPath: path] = next
            try store.set(style, for: Self.key, ifUnchanged: preview)
            inspect()
        }
    }

    func upgrade() {
        guard let preview, pendingMigration else { return }
        attempt {
            try store.set(preview.value, for: Self.key, ifUnchanged: preview)
            inspect()
            lastChange = "已确认升级"
        }
    }

    func reset() {
        store.remove(Self.key)
        inspect()
    }

    func prepareLegacy() {
        guard laboratory else { return }
        legacy.setNumber(22, forKey: "size")
        inspect()
    }

    var canImport: Bool { legacySize != nil && preview != nil && preview?.storedVersion == nil }

    func importSize() {
        guard canImport, let size = legacySize else { return }
        edit(\.size, size)
    }

    func loadSample() {
        guard laboratory else { return }
        attempt {
            try store.set(V1(size: 20), for: Self.old)
            inspect()
        }
    }

    func damageSample() {
        guard laboratory else { return }
        defaults.set(Data([0xff]), forKey: "folio.swift.\(namespace.utf8.count):\(namespace).settings")
        inspect()
    }

    // Both launches use an isolated namespace inside the simulator app's own defaults.
    private func smoke(_ stage: String) {
        #if targetEnvironment(simulator)
        var report: [String: Any] = ["stage": stage]
        do {
            if stage == "seed" {
                try store.set(V1(size: 20), for: Self.old)
                legacy.setNumber(22, forKey: "size")
            }
            let before = try store.preview(Self.key)
            if stage == "seed" { _ = try store.read(Self.old) }
            let saved = try store.read(Self.key)
            report["previewVersion"] = before.storedVersion
            report["origin"] = String(describing: saved.origin)
            report["version"] = try store.preview(Self.key).storedVersion
            report["size"] = saved.value.size
            report["theme"] = saved.value.theme.rawValue
            report["spacing"] = saved.value.spacing
            report["legacy"] = legacy.number(forKey: "size")
        } catch { report["error"] = String(describing: error) }
        let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("folio-\(stage).json")
        try? JSONSerialization.data(withJSONObject: report).write(to: url, options: .atomic)
        #endif
    }
}
