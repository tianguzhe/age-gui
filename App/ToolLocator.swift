import Foundation

enum ExternalTool: String, CaseIterable, Sendable {
    case tar
    case zstd
    case age

    var displayName: String { rawValue }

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

struct ExternalToolStatus: Identifiable, Sendable {
    let tool: ExternalTool
    let path: String?

    var id: String { tool.rawValue }
    var isAvailable: Bool { path != nil }
}

struct EnvironmentStatus: Sendable {
    let tools: [ExternalToolStatus]

    var allAvailable: Bool { tools.allSatisfy(\.isAvailable) }
    var missingTools: [ExternalTool] { tools.filter { !$0.isAvailable }.map(\.tool) }

    static var current: Self {
        Self(tools: ExternalTool.allCases.map { tool in
            ExternalToolStatus(tool: tool, path: try? tool.resolve().path)
        })
    }
}
