# Age GUI

macOS SwiftUI 工具，用于把拖入的文件或文件夹流式打包为 `tar.zst`，再使用 `age` 公钥加密为 `.tar.zst.age`，也可以选择已有的 age 私钥解密并解压归档。

## 技术选型

- Swift 6
- SwiftUI
- macOS 14+
- XcodeGen
- `SWIFT_STRICT_CONCURRENCY=complete`
- Hardened Runtime，关闭 App Sandbox 以便访问用户拖入的文件和系统外部工具
- 支持 `.tar.zst.age` 解密解压

## 外部工具

程序查找以下命令

- `tar`
- `zstd`
- `age`

打包时会以每个输入的相对名称写入归档，避免把 `/Users/...` 这类绝对路径带入解压目录。

需要准备一个 age 公钥，例如

```bash
age-keygen -o key.txt
age-keygen -y key.txt
```

解密时在界面中选择已有的 `key.txt` 私钥文件。程序只读取该文件用于解密，不提供私钥导出或显示功能。

解密目标会自动创建在所选目录下，并使用归档文件名命名。例如 `Downloads/archive.tar.zst.age` 会解压到 `Downloads/archive/`。

## 构建

```bash
bash Scripts/build.sh
```

脚本会运行 XCTest，编译 arm64 和 x86_64 Universal Release，并输出 `dist/AgeGUI-macOS-universal.zip`。只构建时可以使用 `bash Scripts/build.sh --skip-tests`。

单独运行测试

```bash
xcodegen generate
xcodebuild -project AgeGUI.xcodeproj -scheme AgeGUI -configuration Debug -derivedDataPath .build/DerivedData -destination 'platform=macOS' CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=NO test
```
