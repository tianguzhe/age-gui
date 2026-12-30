import AppKit
import Observation
import UniformTypeIdentifiers

@MainActor
@Observable
final class AppState {
    var operation: ArchiveOperation = .encrypt
    var inputs: [URL] = []
    var recipient = ""
    var identityURL: URL?
    /// Automatic when KeySentry is installed, so nothing has to be picked; the local file stays one click away.
    var usesKeySentry: Bool
    var keySentryHelpers: URL?
    var outputFolder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSHomeDirectory())
    var outputName = "archive.tar.zst.age"
    var phase = "等待文件"
    var errorMessage: String?
    var resultMessage: String?
    /// What the last run produced; the settings may have been edited since.
    var resultURL: URL?
    var isRunning = false
    var isDropTargeted = false
    var environmentStatus = EnvironmentStatus.current

    /// Replaced by every `start()`; see `ArchivePipeline`.
    private var pipeline = ArchivePipeline()

    init() {
        // Once only: checking the signature takes about 0.1 s.
        let helpers = KeySentryPlugin.locate()
        keySentryHelpers = helpers
        usesKeySentry = helpers != nil
    }

    var outputURL: URL { outputFolder.appendingPathComponent(outputName) }

    /// A "/" would place the archive outside the folder shown as the output folder.
    private var isOutputNameValid: Bool {
        !outputName.contains("/") && !outputName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var extractionURL: URL? {
        guard let archiveURL = inputs.first else { return nil }
        let filename = archiveURL.lastPathComponent
        let folderName: String = if filename.hasSuffix(".tar.zst.age") {
            String(filename.dropLast(".tar.zst.age".count))
        } else if filename.hasSuffix(".age") {
            String(filename.dropLast(".age".count))
        } else {
            archiveURL.deletingPathExtension().lastPathComponent
        }
        return outputFolder.appendingPathComponent(folderName.isEmpty ? "archive" : folderName)
    }

    /// First reason the start button is unavailable, shown next to it; nil when ready.
    /// Holds only checks cheap enough for every redraw. `start()` and the pipeline validate again, as files may change.
    var startBlocker: String? {
        if !environmentStatus.allAvailable {
            let missing = environmentStatus.missingTools.map(\.displayName).joined(separator: "、")
            return "缺少 \(missing)，请查看环境检测"
        }
        switch operation {
        case .encrypt:
            if inputs.isEmpty { return "请添加要打包的文件" }
            if let name = ArchivePipeline.duplicateName(in: inputs) { return "有重名项目“\(name)”，请重命名或分开打包" }
            if normalizedRecipient.isEmpty { return "请填写 age 公钥" }
            if recipientKind == nil { return "公钥无效或不完整" }
            if !isOutputNameValid { return "归档名不能为空，也不能包含“/”" }
            if let name = ArchivePipeline.input(containing: outputFolder, in: inputs) { return "输出目录在“\(name)”里面，请换一个" }
        case .decrypt:
            if inputs.count != 1 { return "请选择一个 .age 归档" }
            if usesKeySentry, keySentryHelpers == nil { return "找不到可用的 KeySentry，请查看环境检测" }
            if decryptionKey == nil { return "请选择 age 私钥" }
        }
        return nil
    }

    /// Checksum and length check shared by the inline field hint and `start()`; `age` itself
    /// remains the authority on whether the key is actually usable.
    var recipientKind: AgeRecipientKind? { AgeRecipientKind(normalizedRecipient) }

    /// Post-quantum keys run to about 1960 characters and often arrive wrapped by mail or chat, so line breaks and
    /// spaces are dropped; no age key contains any.
    var normalizedRecipient: String { recipient.filter { !$0.isWhitespace } }

    var decryptionKey: DecryptionKey? { usesKeySentry ? .keySentry : identityURL.map(DecryptionKey.file) }

    var operationTitle: String { operation == .encrypt ? "打包加密" : "解密解压" }

    func setOperation(_ operation: ArchiveOperation) {
        guard !isRunning, operation != self.operation else { return }
        self.operation = operation
        inputs.removeAll()
        errorMessage = nil
        resultMessage = nil
        phase = "等待文件"
    }

    func addFiles(_ urls: [URL]) {
        let filtered = urls.filter(\.isFileURL)
        if operation == .decrypt {
            inputs = Array(filtered.prefix(1))
        } else {
            for url in filtered where !inputs.contains(url) {
                inputs.append(url)
            }
        }
        errorMessage = nil
        resultMessage = nil
    }

    func chooseInputFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = operation == .encrypt
        panel.allowsMultipleSelection = operation == .encrypt
        panel.prompt = operation == .encrypt ? "添加到归档" : "选择归档"
        if operation == .decrypt {
            panel.allowedContentTypes = [.data]
        }
        if panel.runModal() == .OK {
            addFiles(panel.urls)
        }
    }

    func refreshEnvironment() {
        environmentStatus = .current
        keySentryHelpers = KeySentryPlugin.locate()
    }

    func removeInput(_ url: URL) {
        inputs.removeAll { $0 == url }
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "选择输出目录"
        if panel.runModal() == .OK, let url = panel.url {
            outputFolder = url
        }
    }

    func chooseIdentityFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "选择 age 私钥"
        panel.message = "选择本地 age 私钥文件，或 KeySentry 导出的句柄文件"
        if panel.runModal() == .OK {
            identityURL = panel.url
        }
    }

    func start() {
        guard !isRunning else { return }
        errorMessage = nil
        resultMessage = nil
        do {
            guard environmentStatus.allAvailable else {
                let missing = environmentStatus.missingTools.map(\.displayName).joined(separator: "、")
                throw AgeGUIError.toolMissing(missing)
            }
            switch operation {
            case .encrypt:
                guard !inputs.isEmpty else { throw AgeGUIError.noInputs }
                guard recipientKind != nil else { throw AgeGUIError.invalidRecipient }
                guard isOutputNameValid else { throw AgeGUIError.invalidOutputName }
                guard !FileManager.default.fileExists(atPath: outputURL.path) else {
                    throw AgeGUIError.outputAlreadyExists(outputURL)
                }
            case .decrypt:
                guard inputs.count == 1, let decryptionKey else { throw AgeGUIError.invalidIdentity }
                guard FileManager.default.fileExists(atPath: inputs[0].path) else { throw AgeGUIError.noInputs }
                if case let .file(url) = decryptionKey, !FileManager.default.fileExists(atPath: url.path) {
                    throw AgeGUIError.invalidIdentity
                }
                var isDirectory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: outputFolder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                    throw AgeGUIError.invalidOutputFolder
                }
                guard let extractionURL, !FileManager.default.fileExists(atPath: extractionURL.path) else {
                    throw AgeGUIError.outputAlreadyExists(extractionURL ?? outputFolder)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        isRunning = true
        phase = "准备中"
        let inputSnapshot = inputs
        let recipientSnapshot = normalizedRecipient
        let keySnapshot = decryptionKey
        let operationSnapshot = operation
        let outputSnapshot = outputURL
        let extractionSnapshot = extractionURL
        let pipelineSnapshot = ArchivePipeline()
        pipeline = pipelineSnapshot

        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    switch operationSnapshot {
                    case .encrypt:
                        try pipelineSnapshot.run(
                            inputs: inputSnapshot,
                            recipient: recipientSnapshot,
                            outputURL: outputSnapshot,
                            progress: { message in
                                Task { @MainActor in self.phase = message }
                            }
                        )
                    case .decrypt:
                        try pipelineSnapshot.extract(
                            inputURL: inputSnapshot[0],
                            key: keySnapshot!,
                            outputFolder: extractionSnapshot!,
                            progress: { message in
                                Task { @MainActor in self.phase = message }
                            }
                        )
                    }
                }.value
                isRunning = false
                resultURL = result.locationURL
                if operationSnapshot == .encrypt {
                    resultMessage = "已生成 \(result.locationURL.lastPathComponent)，大小 \(ByteCountFormatter.string(fromByteCount: result.byteCount, countStyle: .file))"
                } else {
                    resultMessage = "已解压到 \(result.locationURL.path)"
                }
                phase = "完成"
            } catch {
                isRunning = false
                if (error as? AgeGUIError) == .cancelled || Task.isCancelled {
                    phase = "已取消"
                } else {
                    errorMessage = error.localizedDescription
                    phase = "失败"
                }
            }
        }
    }

    func cancel() {
        pipeline.cancel()
    }

    func revealOutput() {
        guard let resultURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([resultURL])
    }
}
