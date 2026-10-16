# Folio

偏好设置很小，类型变更和版本迁移带来的问题却经常出现在发布之后。
Folio 把 key、默认值、版本和迁移规则放在一起，读取失败会明确返回错误。

作者：**gy** · MIT · iOS 15+ / macOS 12+ · Swift 5.9+ / Objective-C

## 运行

在 Mac 上执行 `swift test`；用 Xcode 打开 `Examples/FolioExample.xcodeproj`，
选择模拟器后运行。示例会修改阅读设置、制造旧版本数据、执行迁移和展示损坏错误。
库通过本地 Swift Package 引用，不需要 CocoaPods 或第三方依赖。

```swift
let preferences = Preferences(namespace: "reader")
let font = PreferenceKey("fontSize", default: 16)
try preferences.set(20, for: font)
let result = try preferences.read(font)
print(result.value, result.origin)
```

## 已实现

- Codable 类型约束、命名空间、缺省值来源标记。
- 单个配置对象的逐版本迁移；迁移或解码失败保留旧数据。
- 新版本数据被旧代码读取时显式报错。
- 实例内 set/remove 通知、可指定回调队列。
- Objective-C 原生类型门面与 Swift 封装格式分开存储。

## 使用边界

同一命名空间使用一个实例。`set` 不是同步落盘保证，不提供跨 key 事务，
不调用 `synchronize()` 制造持久性承诺。迁移函数必须纯净，不可回调当前 Preferences。
Swift 和 Objective-C 门面使用不同格式；不要把两者当作同一 key 的双向桥接。
已排队的通知不会因移除观察者而撤回；外部写入不触发实例通知。
密码应使用 Keychain，大对象应使用文件或数据库。

## 阅读顺序

1. `Sources/Folio/Folio.swift`：先读 Envelope，再读 read 的迁移提交点。
2. `Tests/FolioTests/PreferencesTests.swift`：关注失败后旧值是否仍可读。
3. [设计](Documentation/design.md) → [实验](Documentation/experiments.md) → [验证范围](Documentation/validation.md)。
