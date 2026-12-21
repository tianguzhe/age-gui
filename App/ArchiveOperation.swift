import Foundation

enum ArchiveOperation: String, CaseIterable, Identifiable, Sendable {
    case encrypt
    case decrypt

    var id: String { rawValue }

    var title: String {
        switch self {
        case .encrypt:
            "打包加密"
        case .decrypt:
            "解密解压"
        }
    }
}
