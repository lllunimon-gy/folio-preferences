import SwiftUI
import Folio

@main struct FolioExample: App {
    var body: some Scene {
        WindowGroup {
            NavigationView { ReaderView() }
                .navigationViewStyle(.stack)
                .tint(accent)
        }
    }
}

private let accent = Color(red: 0.10, green: 0.43, blue: 0.40)

private struct Page: View {
    let style: ReadingStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Label("山间来信", systemImage: "book.closed")
                Spacer()
                Text("03   /   12").monospacedDigit()
            }
            .font(.caption.weight(.medium))
            .opacity(0.70)
            Divider().overlay(style.theme.ink.opacity(0.17))
            Text("雾散以后")
                .font(.system(size: 25, weight: .semibold, design: .serif))
            Text("清早，山路还留着昨夜的雨。我沿着溪水往上走，拐过一片竹林，远处的屋顶才慢慢露出来。")
                .font(.system(size: CGFloat(style.size), design: .serif))
                .lineSpacing(CGFloat(style.spacing))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundColor(style.theme.ink)
        .padding(23)
        .background(style.theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 6, y: 3)
    }
}

@MainActor private struct ReaderView: View {
    @StateObject private var model: Reader
    @State private var confirmReset = false
    @State private var confirmImport = false

    init(laboratory: Bool = false) {
        _model = StateObject(wrappedValue: Reader(laboratory: laboratory))
    }

    var body: some View {
        List {
            Section {
                Page(style: model.value)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } footer: {
                HStack {
                    Label(model.status, systemImage: model.issue == nil ? "bookmark" : "exclamationmark.triangle")
                    Spacer()
                    Text(model.lastChange)
                }
            }
            if let issue = model.issue {
                Section {
                    Text(issue).foregroundColor(.secondary)
                    Button("重新预览", action: model.inspect)
                }
            } else if model.pendingMigration {
                Section {
                    Text("已预览新版样式。确认后才会写入主题和行距。")
                    Button("确认升级到 v2", action: model.upgrade)
                }
            }
            Section {
                Picker("纸张", selection: binding(\.theme)) {
                    ForEach(Paper.allCases, id: \.self) { paper in Text(paper.title).tag(paper) }
                }
                .pickerStyle(.segmented)
                Stepper(value: binding(\.size), in: 14...28) {
                    Label("字号   \(model.value.size) pt", systemImage: "textformat.size")
                }
                Stepper(value: binding(\.spacing), in: 2...14) {
                    Label("行距   \(model.value.spacing) pt", systemImage: "arrow.up.and.down.text.horizontal")
                }
            }
            .disabled(model.issue != nil || model.pendingMigration)
            if model.laboratory {
                Section {
                    Button("写入 v1 并预览", action: model.loadSample)
                    Button("注入损坏数据", role: .destructive, action: model.damageSample)
                } header: {
                    Text("配置升级")
                } footer: {
                    Text("本页使用独立的实验空间，不会影响阅读页。")
                }
                Section {
                    Button("准备旧字号 22 pt", action: model.prepareLegacy)
                    if let size = model.legacySize {
                        Button("导入 \(size) pt") { confirmImport = true }
                            .disabled(!model.canImport)
                    }
                } header: { Text("Objective-C 旧设置") }
                footer: { Text("只允许导入到空配置。复位样式后，旧字号仍然可用。") }
            } else {
                Section {
                    NavigationLink(destination: ReaderView(laboratory: true)) {
                        Label("迁移与恢复实验", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }
            Button("复位当前样式", role: .destructive) { confirmReset = true }
        }
        .navigationTitle(model.laboratory ? "配置实验" : "阅读偏好")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Text(model.laboratory ? "LAB" : "Folio").font(.headline).foregroundColor(accent)
            }
        }
        .confirmationDialog("移除当前空间的阅读样式？", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("复位样式", role: .destructive, action: model.reset)
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("保留旧值，复制字号到新配置？", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("确认导入", action: model.importSize)
            Button("取消", role: .cancel) {}
        }
    }

    private func binding<T>(_ path: WritableKeyPath<ReadingStyle, T>) -> Binding<T> {
        Binding(get: { model.value[keyPath: path] }, set: { model.edit(path, $0) })
    }
}
