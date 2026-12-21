import Foundation

enum AgeGUIError: LocalizedError, Sendable, Equatable {
    case noInputs
    case invalidRecipient
    case invalidIdentity
    case invalidOutputFolder
    case outputAlreadyExists(URL)
    case toolMissing(String)
    case processFailed(tool: String, message: String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .noInputs:
            "请先拖入至少一个文件或文件夹。"
        case .invalidRecipient:
            "请输入有效的 age 公钥，格式通常以 age1 开头。"
        case .invalidIdentity:
            "请选择存在的 age 私钥文件。"
        case .invalidOutputFolder:
            "请选择存在的输出目录。"
        case let .outputAlreadyExists(url):
            "输出位置已存在：\(url.path)"
        case let .toolMissing(tool):
            "找不到 \(tool)。请先安装 age 和 zstd，并确保它们位于 PATH 常见目录。"
        case let .processFailed(tool, message):
            "\(tool) 执行失败：\(message)"
        case .cancelled:
            "任务已取消。"
        }
    }
}
