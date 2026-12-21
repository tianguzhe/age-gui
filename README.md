# Age GUI

Age GUI 是一个 macOS SwiftUI 工具，用于把文件或文件夹打包成 `tar.zst`，再用 `age` 公钥加密为 `.tar.zst.age`。解密时选择对应的 age 私钥，归档内容会解压到以归档名命名的独立文件夹。

## 功能

- 拖放或选择多个文件和文件夹
- 流式执行 `tar → zstd → age`，不生成未加密的中间归档
- 使用 age 公钥加密
- 使用本地 age 私钥解密
- 解密结果自动写入 `Downloads/<归档名>/`
- 右上角环境检测，检查 `tar`、`zstd` 和 `age`
- 加密和解密过程支持进度显示与取消
- 支持 Apple Silicon 和 Intel Mac

## 运行要求

- macOS 14 或更高版本
- `tar`
- `zstd`
- `age`

macOS 自带 `tar`。可以用 Homebrew 安装其余工具。

```bash
brew install age zstd
```

生成一对 age 密钥。

```bash
age-keygen -o key.txt
age-keygen -y key.txt
```

界面中填入以 `age1` 开头的公钥。解密时选择 `key.txt` 私钥文件。私钥只会被读取用于解密，不会显示或导出。

## 使用方式

1. 启动 Age GUI
2. 在标题栏选择“打包加密”或“解密解压”
3. 拖入文件，或点击“添加文件”
4. 填写公钥，或选择 age 私钥
5. 选择输出目录并开始操作

解密 `archive.tar.zst.age` 时，默认输出到 `archive/`。如果目标文件夹已经存在，程序会停止并提示，避免覆盖已有文件。

## 本地构建

项目使用 Swift 6、SwiftUI、XcodeGen 和严格并发检查。

安装 XcodeGen 后运行完整构建。脚本会生成 Xcode 项目、运行 XCTest，并打包 Universal Release。

```bash
brew install xcodegen swiftformat
bash Scripts/build.sh
```

输出文件位于 `dist/AgeGUI-macOS-universal.zip`。只编译不运行测试时，可以使用 `bash Scripts/build.sh --skip-tests`。

单独运行测试。

```bash
xcodegen generate
xcodebuild \
  -project AgeGUI.xcodeproj \
  -scheme AgeGUI \
  -configuration Debug \
  -derivedDataPath .build/DerivedData \
  -destination 'platform=macOS' \
  CODE_SIGN_IDENTITY=- \
  CODE_SIGNING_ALLOWED=NO \
  test
```

## GitHub Actions

`.github/workflows/macos.yml` 会在推送、Pull Request 和手动触发时运行 SwiftFormat、XCTest 和 Universal Release 构建。构建完成后，ZIP 会作为 `AgeGUI-macOS` artifact 上传。

推送形如 `v0.1.0` 的标签时，工作流还会创建 GitHub Release 并附加 ZIP 文件。

## 安全说明

- 加密管线通过参数数组启动外部进程，不经过 shell
- 不把私钥或密码写入命令行和日志
- 不生成未加密的中间归档
- 解密只读取用户选择的本地私钥文件
- 输出文件已存在时不会覆盖

## 技术选型

- Swift 6
- SwiftUI
- macOS 14+
- XcodeGen
- `SWIFT_STRICT_CONCURRENCY=complete`
- Hardened Runtime
