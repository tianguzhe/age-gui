import Foundation

enum ExternalTool: String, Sendable {
    case tar
    case zstd
    case age

    var candidates: [String] {
        switch self {
        case .tar:
            ["/usr/bin/tar", "/bin/tar"]
        case .zstd:
            ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"]
        case .age:
            ["/opt/homebrew/bin/age", "/usr/local/bin/age", "/usr/bin/age"]
        }
    }

    func resolve() throws -> URL {
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        throw AgeGUIError.toolMissing(rawValue)
    }
}
