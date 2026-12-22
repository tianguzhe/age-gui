# AGENTS.md

Age GUI 是一个 macOS SwiftUI 工具，使用 Swift 6 和 XcodeGen。

## 常用命令

```bash
xcodegen generate
xcodebuild -project AgeGUI.xcodeproj -scheme AgeGUI -configuration Debug -derivedDataPath .build/DerivedData build
xcodebuild -project AgeGUI.xcodeproj -scheme AgeGUI -configuration Debug -derivedDataPath .build/DerivedData -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=NO test
bash Scripts/build.sh
```

## 约定

- 开启 `SWIFT_STRICT_CONCURRENCY=complete`，新增类型需要满足 `Sendable` 要求。
- UI 文案和错误提示使用简体中文。
- 加密管线使用参数数组启动外部进程，不经过 shell，不把密码写入命令行或日志。
- 不生成未加密的中间归档文件。
- 解密模式只读取用户选择的 age 私钥文件或 KeySentry 句柄文件，不导出或显示私钥内容。本地私钥文件必须始终可用，不能依赖 KeySentry。
