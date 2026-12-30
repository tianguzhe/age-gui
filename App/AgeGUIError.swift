import Foundation

enum AgeGUIError: LocalizedError, Sendable, Equatable {
    case noInputs
    case duplicateInputName(String)
    case invalidRecipient
    case invalidIdentity
    case invalidOutputFolder
    case invalidOutputName
    case outputNameTooLong
    case outputAlreadyExists(URL)
    case outputInsideInput(String)
    case toolMissing(String)
    case processFailed(tool: String, message: String)
    /// Extraction failed, but the files restored so far are still in this folder.
    case partialOutputKept(URL, reason: String)
    case noMatchingIdentity
    case noMatchingKeySentryKey
    case keySentryUnavailable
    case keySentryFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noInputs:
            "请先拖入至少一个文件或文件夹。"
        case let .duplicateInputName(name):
            "有多个项目都叫“\(name)”，解压时会互相覆盖。请重命名，或分开打包。"
        case .invalidRecipient:
            "age 公钥无效或不完整。请重新复制以 age1 开头的完整公钥。"
        case .invalidIdentity:
            "请选择存在的 age 私钥文件。"
        case .invalidOutputFolder:
            "请选择存在的输出目录。"
        case let .outputAlreadyExists(url):
            "输出位置已存在：\(url.path)"
        case .invalidOutputName:
            "归档名不能为空，也不能包含“/”。"
        case .outputNameTooLong:
            "归档名太长，请缩短后重试。"
        case let .outputInsideInput(name):
            "输出目录在要打包的“\(name)”里面，归档会把自己也打包进去。请换一个输出目录。"
        case let .toolMissing(tool):
            "找不到 \(tool)。请先安装 age 和 zstd，并确保它们位于 PATH 常见目录。"
        case let .processFailed(tool, message):
            "\(tool) 执行失败：\(message)"
        case let .partialOutputKept(url, reason):
            "\(reason)\n已解压的部分内容保留在：\(url.path)"
        case .noMatchingIdentity:
            "所选私钥无法解密此归档，请确认它与加密时使用的公钥对应。"
        case .noMatchingKeySentryKey:
            "KeySentry 中没有能解密此归档的 age 密钥。可以改用本地私钥文件。"
        case .keySentryUnavailable:
            "找不到可用的 KeySentry：可能未安装、版本过旧，或签名无效。请重新安装后重试，也可以改用本地私钥文件。"
        case let .keySentryFailed(message):
            "\(message)。"
        case .cancelled:
            "任务已取消。"
        }
    }

    var keepsPartialOutput: Bool {
        if case .partialOutputKept = self { true } else { false }
    }

    /// Turns age's stderr after a failed decryption into something the user can act on. Unrecognised output is kept
    /// as is, so no information is lost when age changes its wording.
    static func decryptionFailure(ageMessage: String, key: DecryptionKey) -> AgeGUIError {
        let prefix = "age: error: "
        let error = ageMessage.split(whereSeparator: \.isNewline).first { $0.hasPrefix(prefix) }?.dropFirst(prefix.count) ?? ""
        if error == "no identity matched any of the recipients" {
            return key == .keySentry ? .noMatchingKeySentryKey : .noMatchingIdentity
        }
        let pluginPrefix = "keysentry plugin: "
        if error.hasPrefix(pluginPrefix) {
            // KeySentry already words its own refusals (not running, denied, timed out, locked) in Chinese.
            return error.contains("couldn't start plugin")
                ? .keySentryUnavailable : .keySentryFailed(String(error.dropFirst(pluginPrefix.count)))
        }
        return .processFailed(tool: "age", message: ageMessage.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
