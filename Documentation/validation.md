# 验证与复现

[473680c 的模拟器运行](https://github.com/lllunimon-gy/folio-preferences/actions/runs/51912197481) 从 v1 字号 20 启动。预览后仍能用 v1 读取，随后首次 v2 读取返回 migrated。结束进程并重开，确认 stored、20 pt、羊皮纸、8 pt 行距以及独立的 Objective-C 原值 22。[63c753b 的完整运行](https://github.com/lllunimon-gy/folio-preferences/actions/runs/51913985235) 通过 17 项 Swift 测试、外部调用方编译、Release 构建与模拟器重开。相同提交在[主分支复跑](https://github.com/lllunimon-gy/folio-preferences/actions/runs/51915841608)遇到首次启动等待超时，截图仍为系统桌面，未收到应用结果。脚本将此类冷启动超时与业务断言分开处理。

测试包含手动编辑时的同版本冲突、空值条件、不同实例与错误类型、校验失败、重入迁移、自增并发、订阅取消和释放。正常结束进程后的重开不能证明异常退出或掉电时已持久化。

```sh
swift test --enable-code-coverage
xcodebuild -project Examples/FolioExample.xcodeproj -scheme FolioExample \
  -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
python3 Tools/simulator_smoke.py
```

在仓库根目录执行。需要 Mac、Xcode 和可用的 iPhone 模拟器运行时。脚本在本地创建并移除本次专用的模拟器，保留 `artifacts/` 中的结果与截图。两次启动共用一次安装。CI 另用最新 SDK 构建 Release 示例。

构建产物中的显示名称、AppIcon 和包内隐私清单由 `Tools/simulator_smoke.py` 检查。首次冷启动若 simctl 等待超时且没有进程号或业务标记，额外尝试一次。已返回的失败、业务断言和重开都不重试。`python3 Tools/check_readme.py` 将 README 的 Swift 代码作为外部包调用方编译。

库与示例的 `CA92.1` 仅覆盖本应用私有的偏好读写。App Group 或扩展共享数据需要另行核对用途。清单随 Swift Package 资源打包。分发前根据实际集成方式复核 [Apple 的用途说明](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons)。示例没有上传逻辑。
