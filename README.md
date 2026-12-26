# Folio

[![CI](https://github.com/lllunimon-gy/folio-preferences/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/lllunimon-gy/folio-preferences/actions/workflows/ci.yml)　**gy** · Swift 5.9+ / Objective-C · iOS 15+ / macOS 12+ · MIT

字号已经从 16 调到了 22，为什么重启后又变成 16？Folio 用一份可预览、可校验的配置把这个问题复现出来。旧版本迁移如果晚于用户的修改完成，提交时会发现原始值已经改变。

<img src="Documentation/reader.png" width="310" alt="Folio 示例的 iOS 模拟器运行截图">

## 运行阅读页

在 Mac 上克隆仓库，用 Xcode 打开 [示例工程](Examples/FolioExample.xcodeproj)，选择 iPhone 模拟器运行。示例直接依赖仓库根目录的 Swift Package。已有工程可以在 Xcode 的 Add Package Dependencies 中选择本地目录，勾选 `Folio` 产品。要固定版本，可使用仓库 URL 和经过验证的提交号。

```sh
git clone https://github.com/lllunimon-gy/folio-preferences.git
cd folio-preferences
swift test
open Examples/FolioExample.xcodeproj
```

在阅读页切换纸张、字号和行距。进入“迁移与恢复实验”，写入 v1、预览、确认迁移，再试损坏数据和 Objective-C 旧字号导入。实验页使用单独的命名空间，复位只移除当前阅读样式。

## 集成到设置页

```swift
import Folio

let preferences = Preferences(namespace: "reader")
let font = PreferenceKey("fontSize", default: 18, validate: { (14...28).contains($0) })

let token = preferences.subscribe(font) { change in
    print(change)
}
let editing = try preferences.preview(font)
try preferences.set(20, for: font, ifUnchanged: editing)
let stored = try preferences.read(font)
print(stored.value, stored.origin)
// 页面退出时取消，或释放持有的 token
token.cancel()
```

| 操作 | 适合的场景 | 失败后的处理 |
|---|---|---|
| `preview` | 展示迁移后的候选值 | 旧数据保留，展示失败原因 |
| `read` | 调用方接受自动写回迁移 | 冲突最多尝试三次，随后交给上层 |
| `set(_:for:ifUnchanged:)` | 用户确认一份编辑 | 收到 writeConflict 后重新预览 |
| `update` | 可重试的单项计算 | 转换函数禁止依赖只执行一次的副作用 |
| `set` / `remove` | 明确覆盖或单项复位 | 未来版本和损坏数据也会被替换，先征得用户确认 |

缺省值只用于从未存储或已经移除的 key。遇到未来版本、缺少迁移、解码或校验失败，调用方能区分错误。版本迁移实现见 [Reader.swift](Examples/Reader.swift)，并发回归用例在 [SettingsTests](Tests/FolioTests/SettingsTests.swift)。

同一命名空间复用一个实例。Swift 信封和 Objective-C 原生类型各自存储。实例外的改写不参与并发保护或回调。持久化遵循 UserDefaults 的异步语义，不提供跨 key 事务或断电保证。密码交给 Keychain，大对象使用文件或数据库。

[设计](Documentation/design.md) · [动手实验](Documentation/experiments.md) · [验证记录](Documentation/validation.md) · [变更记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md)
