import AppKit
import Security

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
    private static let bundleIdentifier = "app.keysentry.mac"

    /// Directory holding the plugin inside an installed KeySentry; nil when KeySentry is missing, too old to have it, or
    /// was modified.
    static func locate() -> URL? {
        NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleIdentifier).first {
            FileManager.default.isExecutableFile(atPath: helpers(in: $0).appendingPathComponent(executableName).path) && isIntact($0)
        }.map(helpers)
    }

    private static func helpers(in app: URL) -> URL {
        app.appendingPathComponent("Contents/Helpers", isDirectory: true)
    }

    /// Whether the app, including the plugin sealed inside it, is unchanged since it was signed as KeySentry.
    /// This does not prove who signed it: KeySentry is signed ad hoc, so anyone can sign an app with this identifier. Once
    /// it has a Developer ID, add "anchor apple generic" and the team identifier to the requirement.
    static func isIntact(_ app: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(bundleIdentifier)\"" as CFString, [], &requirement) == errSecSuccess
        else { return false }
        // Without the nested check, a plugin replaced by another validly signed program would go unnoticed.
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    /// Environment for the age child process. age finds plugins on PATH, and a GUI app inherits only the system
    /// directories, so KeySentry's and Homebrew's are put in front. Without a verified KeySentry, folders that hold a plugin
    /// of its name are left out: age would run that one unchecked.
    static func environment(helpers: URL?, base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var directories = ["/opt/homebrew/bin", "/usr/local/bin"] + (base["PATH"] ?? "/usr/bin:/bin").split(separator: ":").map(String.init)
        if let helpers {
            directories.insert(helpers.path, at: 0)
        } else {
            directories.removeAll { FileManager.default.fileExists(atPath: "\($0)/\(executableName)") }
        }
        return base.merging(["PATH": directories.joined(separator: ":")]) { $1 }
    }
}

/// Where the private key for a decryption comes from.
enum DecryptionKey: Equatable, Sendable {
    /// KeySentry picks the matching key from its vault and asks the user, as an SSH agent does.
    case keySentry
    /// A local private key file (or a KeySentry handle file) chosen by the user.
    case file(URL)

    var ageArguments: [String] {
        switch self {
        case .keySentry: ["-j", "keysentry"]
        case let .file(url): ["-i", url.path]
        }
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
