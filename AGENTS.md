# AGENTS.md

Age GUI 是一个 macOS SwiftUI 工具，使用 Swift 6 和 XcodeGen。

## 常用命令

```bash
make          # 列出可用命令
make lint     # 检查格式，不改文件
make test     # 生成 Xcode 项目并运行测试
make package  # 打包 Universal Release 到 dist/
make clean    # 删除构建产物
```

## 约定

- 开启 `SWIFT_STRICT_CONCURRENCY=complete`，新增类型需要满足 `Sendable` 要求。
- UI 文案和错误提示使用简体中文。
- 加密管线使用参数数组启动外部进程，不经过 shell，不把密码写入命令行或日志。
- 不生成未加密的中间归档文件。
- 解密模式只读取用户选择的 age 私钥文件或 KeySentry 句柄文件，不导出或显示私钥内容。本地私钥文件必须始终可用，不能依赖 KeySentry。
