import AppKit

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

/// KeySentry's age plugin, which lets a key handle file stand in for a private key file.
enum KeySentryPlugin {
    static let executableName = "age-plugin-keysentry"

    /// Directory holding the plugin inside an installed KeySentry; nil when KeySentry is missing or too old to have it.
    static func locate() -> URL? {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: "app.keysentry.mac")
            .map { $0.appendingPathComponent("Contents/Helpers", isDirectory: true) }
            .first { FileManager.default.isExecutableFile(atPath: $0.appendingPathComponent(executableName).path) }
    }

    /// Environment for the age child process. age finds plugins on PATH, and a GUI app inherits only the system
    /// directories, so KeySentry's and Homebrew's are put in front.
    static func environment(helpers: URL?, base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let directories: [String?] = [helpers?.path, "/opt/homebrew/bin", "/usr/local/bin", base["PATH"] ?? "/usr/bin:/bin"]
        return base.merging(["PATH": directories.compactMap(\.self).joined(separator: ":")]) { $1 }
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
