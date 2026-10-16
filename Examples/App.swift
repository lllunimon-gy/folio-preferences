import SwiftUI
import Folio

private struct V1: Codable { var size: Int }
private struct V2: Codable { var size: Int; var theme: String }
@main struct FolioExample: App {
    var body: some Scene { WindowGroup { ContentView() } }
}
struct ContentView: View {
    @State private var message = "选择一个实验"
    private let defaults = UserDefaults(suiteName: "dev.gy.folio.example")!
    private var store: Preferences { Preferences(defaults: defaults, namespace: "reader") }
    var body: some View {
        NavigationView {
            List {
                Text(message).textSelection(.enabled)
                Button("写入 v1：字号 20") { run {
                    try store.set(V1(size: 20), for: PreferenceKey("settings", default: V1(size: 16)))
                    return "已写入 v1"
                }}
                Button("读取 v2：迁移并增加主题") { run {
                    let key = PreferenceKey("settings", default: V2(size: 16, theme: "light"), version: 2,
                                            migrations: [1: { data in
                        let old = try JSONDecoder().decode(V1.self, from: data)
                        return try JSONEncoder().encode(V2(size: old.size, theme: "light"))
                    }])
                    let value = try store.read(key)
                    return "字号 \(value.value.size)，主题 \(value.value.theme)，来源 \(value.origin)"
                }}
                Button("注入损坏数据") {
                    defaults.set(Data([0xff]), forKey: "folio.swift.6:reader.settings")
                    message = "已注入；现在读取会报告错误"
                }
                Button("重置示例") {
                    defaults.removePersistentDomain(forName: "dev.gy.folio.example")
                    message = "已重置"
                }
            }.navigationTitle("Folio · gy")
        }
    }
    private func run(_ body: () throws -> String) {
        do { message = try body() } catch { message = String(describing: error) }
    }
}
