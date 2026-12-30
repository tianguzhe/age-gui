# Age GUI

Age GUI 是一个 macOS SwiftUI 工具，用于把文件或文件夹打包成 `tar.zst`，再用 `age` 公钥加密为 `.tar.zst.age`。解密时选择对应的 age 私钥，归档内容会解压到以归档名命名的独立文件夹。

## 功能

- 拖放或选择多个文件和文件夹
- 流式执行 `tar → zstd → age`，不生成未加密的中间归档
- 使用 age 公钥加密
- 使用本地 age 私钥解密，或通过 KeySentry 审批解密
- 支持后量子公钥（`age1pq1…`，需要 age 1.3 或更高版本）
- 解密结果自动写入 `Downloads/<归档名>/`
- 右上角环境检测，检查 `tar`、`zstd`、`age` 和可选的 KeySentry
- 加密和解密过程显示当前阶段，可随时取消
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

### 使用 KeySentry 中的密钥（可选）

如果 age 私钥保存在 KeySentry 中，解密时把“age 私钥”设为 KeySentry 即可，不需要选择任何文件：KeySentry 会自动找出能解密的密钥，并弹窗审批。安装了支持 age 的 KeySentry 时默认使用这种方式。程序会自动找到 KeySentry 自带的插件，无需设置 `PATH`，但 KeySentry 需要正在运行。

选择本地私钥文件的方式不变，也不需要安装 KeySentry。

## 使用方式

1. 启动 Age GUI
2. 在标题栏选择“打包加密”或“解密解压”
3. 拖入文件，或点击“添加文件”
4. 填写公钥，或选择 age 私钥
5. 选择输出目录并开始操作

解密 `archive.tar.zst.age` 时，默认输出到 `archive/`。如果目标文件夹已经存在，程序会停止并提示，避免覆盖已有文件。

解压过程中内容先写入同目录下的 `AgeGUI.partial-…`，全部完成后才改名为 `archive/`。解密失败或取消时会删除这个临时文件夹；如果只是部分文件无法还原，会保留它并提示位置。

一次打包的多个项目不能重名（不区分大小写），否则解压时会互相覆盖。

## 本地构建

项目使用 Swift 6、SwiftUI、XcodeGen 和严格并发检查。

先安装构建工具。

```bash
brew install xcodegen swiftformat
```

然后使用 `make` 命令。

```bash
make          # 列出可用命令
make lint     # 检查格式，不改文件
make test     # 生成 Xcode 项目并运行 XCTest
make package  # 打包 Universal Release
make clean    # 删除构建产物
```

`make package` 会清空 `dist/`，再写入 `AgeGUI-<版本>-macos-universal.zip` 和 `SHA256SUMS`。版本号只在 `project.yml` 的 `MARKETING_VERSION` 里修改。

## GitHub Actions

`.github/workflows/macos.yml` 会在推送到主分支、Pull Request 和手动触发时运行 `make lint`、`make test` 和 `make package`，并把 ZIP 作为 artifact 上传。

推送形如 `v0.1.0` 的标签时，检查通过后会把同一个 ZIP 和 `SHA256SUMS` 发布到 GitHub Releases。标签必须与 `project.yml` 中的版本号一致，否则不会发布。

## 安全说明

- 加密管线通过参数数组启动外部进程，不经过 shell
- 不把私钥或密码写入命令行和日志
- 不生成未加密的中间归档
- 解密只读取用户选择的本地私钥文件或 KeySentry 句柄文件
- 输出文件已存在时不会覆盖；加密先写入同目录下的 `AgeGUI.partial-…` 临时文件，全部成功后才改名
- 解密得到的文件夹只有当前用户可以访问
- 使用 KeySentry 前检查它的签名是否完整，App 或插件被改动后不再使用。KeySentry 目前是临时签名，这项检查不能证明开发者身份

## 技术选型

- Swift 6
- SwiftUI
- macOS 14+
- XcodeGen
- `SWIFT_STRICT_CONCURRENCY=complete`
- Hardened Runtime
