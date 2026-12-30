import Foundation

struct ArchivePipelineResult: Sendable {
    let locationURL: URL
    let byteCount: Int64
}

/// Cancelling is permanent, so use a new instance for every task. A request can then arrive at any time, even before the
/// tools start, without being lost or reaching a later task.
final class ArchivePipeline: @unchecked Sendable {
    private let processLock = NSLock()
    private var processes: [Process] = []
    private var cancelRequested = false
    private let locateKeySentryHelpers: @Sendable () -> URL?

    init(locateKeySentryHelpers: @escaping @Sendable () -> URL? = KeySentryPlugin.locate) {
        self.locateKeySentryHelpers = locateKeySentryHelpers
    }

    func cancel() {
        processLock.lock()
        cancelRequested = true
        let running = processes
        processLock.unlock()
        for process in running where process.isRunning {
            process.terminate()
        }
    }

    /// Whether the user cancelled. The tools then exit with errors of their own, which must not be reported as failures.
    private var isCancelled: Bool {
        processLock.lock()
        defer { processLock.unlock() }
        return cancelRequested
    }

    /// First name shared by two inputs. Every input lands at the top level of the archive, so on extraction the later
    /// one would silently overwrite the earlier. Case and Unicode form are ignored, as the default macOS volume does.
    static func duplicateName(in inputs: [URL]) -> String? {
        var seen = Set<String>()
        return inputs.map(\.lastPathComponent).first {
            !seen.insert($0.precomposedStringWithCanonicalMapping.lowercased()).inserted
        }
    }

    /// Name of the input folder that contains `folder`. Writing the archive there would pack it into itself.
    /// Compares the folders themselves rather than their paths, which may differ in case or Unicode form. Also runs
    /// whenever the start button is drawn, so it costs only one `lstat` per input.
    static func input(containing folder: URL, in inputs: [URL]) -> String? {
        // Not resolvingSymlinksInPath(): it turns "/private/tmp" back into the link "/tmp".
        guard let resolvedPath = realpath(folder.path, nil) else { return nil }
        defer { free(resolvedPath) }
        let resolved = URL(fileURLWithPath: String(cString: resolvedPath), isDirectory: true)
        let ancestors = Set(sequence(first: resolved) { $0.path == "/" ? nil : $0.deletingLastPathComponent() }
            .compactMap { FileID(path: $0.path) })
        // An input that is itself a link never matches: tar stores the link and does not descend into it.
        return inputs.first { FileID(path: $0.path).map(ancestors.contains) ?? false }?.lastPathComponent
    }

    func run(
        inputs: [URL],
        recipient: String,
        outputURL: URL,
        progress: @escaping @Sendable (String) -> Void
    ) throws -> ArchivePipelineResult {
        guard !inputs.isEmpty else { throw AgeGUIError.noInputs }
        if let name = Self.duplicateName(in: inputs) { throw AgeGUIError.duplicateInputName(name) }
        if let name = Self.input(containing: outputURL.deletingLastPathComponent(), in: inputs) {
            throw AgeGUIError.outputInsideInput(name)
        }
        guard AgeRecipientKind(recipient) != nil else { throw AgeGUIError.invalidRecipient }
        // Unlike fileExists, lstat also notices a broken link and a name too long for this file system. Either would
        // otherwise fail only at the final rename, after all the work.
        var info = stat()
        if lstat(outputURL.path, &info) == 0 { throw AgeGUIError.outputAlreadyExists(outputURL) }
        if errno == ENAMETOOLONG { throw AgeGUIError.outputNameTooLong }

        // Write under a name of our own and rename at the end. Until then the final name may be taken by another program,
        // whose file must be neither deleted nor mistaken for the archive.
        let staging = Self.stagingURL(in: outputURL.deletingLastPathComponent(), isDirectory: false)
        // After a successful rename there is nothing left to remove.
        defer { try? FileManager.default.removeItem(at: staging) }

        let failure = try execute([
            Stage(tool: .tar, arguments: tarArguments(for: inputs)),
            // Level 19 took about 15 times as long as 10 on sample data for a roughly 15% smaller archive.
            Stage(tool: .zstd, arguments: ["-T0", "-10", "-q", "-c"]),
            Stage(tool: .age, arguments: ["-r", recipient, "-o", staging.path]),
        ]) {
            let written = Self.fileSize(at: staging) ?? 0
            progress(written == 0 ? "正在打包并加密" : "正在打包并加密，已写入 \(ByteCountFormatter.string(fromByteCount: written, countStyle: .file))")
        }
        if let failure { throw AgeGUIError.processFailed(tool: failure.tool.rawValue, message: failure.summary) }

        let byteCount = Self.fileSize(at: staging) ?? 0
        do {
            // Throws instead of replacing an existing file.
            try FileManager.default.moveItem(at: staging, to: outputURL)
        } catch CocoaError.fileWriteFileExists {
            throw AgeGUIError.outputAlreadyExists(outputURL)
        }
        return ArchivePipelineResult(locationURL: outputURL, byteCount: byteCount)
    }

    func extract(
        inputURL: URL,
        key: DecryptionKey,
        outputFolder: URL,
        progress: @escaping @Sendable (String) -> Void
    ) throws -> ArchivePipelineResult {
        guard FileManager.default.fileExists(atPath: inputURL.path) else { throw AgeGUIError.noInputs }
        if case let .file(url) = key, !FileManager.default.fileExists(atPath: url.path) { throw AgeGUIError.invalidIdentity }
        // Checked right before use, as KeySentry may have changed since the app started.
        let helpers = locateKeySentryHelpers()
        if key == .keySentry, helpers == nil { throw AgeGUIError.keySentryUnavailable }
        let parentFolder = outputFolder.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parentFolder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw AgeGUIError.invalidOutputFolder
        }
        guard !FileManager.default.fileExists(atPath: outputFolder.path) else {
            throw AgeGUIError.outputAlreadyExists(outputFolder)
        }

        // Extract beside the destination and rename at the end, so the final name only ever holds a complete result and
        // a failed run can be retried. The name is visible on purpose: a crash must not leave hidden plaintext behind.
        let staging = Self.stagingURL(in: parentFolder, isDirectory: true)
        // Decrypted files must not be readable by other users of this Mac, even in a shared output folder.
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            try extract(inputURL: inputURL, key: key, helpers: helpers, into: staging, progress: progress)
            // Throws instead of replacing if something took the destination name in the meantime.
            try FileManager.default.moveItem(at: staging, to: outputFolder)
        } catch let error as AgeGUIError where error.keepsPartialOutput {
            throw error
        } catch {
            do {
                try FileManager.default.removeItem(at: staging)
            } catch let cleanupError {
                throw AgeGUIError.partialOutputKept(
                    staging, reason: "\(error.localizedDescription)\n清理失败：\(cleanupError.localizedDescription)"
                )
            }
            throw error
        }
        return ArchivePipelineResult(locationURL: outputFolder, byteCount: Self.fileSize(at: inputURL) ?? 0)
    }

    private func extract(
        inputURL: URL,
        key: DecryptionKey,
        helpers: URL?,
        into staging: URL,
        progress: @escaping @Sendable (String) -> Void
    ) throws {
        var waitsForApproval = key == .keySentry
        let failure = try execute([
            Stage(
                tool: .age,
                arguments: ["-d"] + key.ageArguments + [inputURL.path],
                environment: KeySentryPlugin.environment(helpers: helpers)
            ),
            Stage(tool: .zstd, arguments: ["-d", "-q", "-c"]),
            // Older versions stored absolute /Users/<user>/<folder>/ paths. Strip that legacy prefix on extraction.
            // "S" exempts the targets of symbolic links, which are not names in the archive.
            Stage(tool: .tar, arguments: ["-xf", "-", "-C", staging.path, "-s", ",^Users/[^/]*/[^/]*/,,S"]),
        ]) {
            // age emits nothing until KeySentry has released the key, so the first extracted file marks the approval.
            if waitsForApproval { waitsForApproval = Self.isEmptyFolder(staging) }
            progress(waitsForApproval ? "等待 KeySentry 授权…" : "正在解密并解压")
        }

        switch failure?.tool {
        case nil:
            return
        case .age:
            throw AgeGUIError.decryptionFailure(ageMessage: failure?.message ?? "", key: key)
        case .tar where !Self.isEmptyFolder(staging):
            // age has not rejected the data; tar merely could not restore everything. Deleting what it did restore
            // could leave the user with no way to get at the files.
            throw AgeGUIError.partialOutputKept(staging, reason: "tar 执行失败：\(failure?.summary ?? "")")
        case let tool?:
            throw AgeGUIError.processFailed(tool: tool.rawValue, message: failure?.summary ?? "")
        }
    }

    // MARK: - Running tools

    private struct Stage {
        let tool: ExternalTool
        let arguments: [String]
        var environment: [String: String]?
    }

    private struct ToolFailure {
        let tool: ExternalTool
        let message: String

        /// Short enough for an alert: tar prints one line per unreadable file.
        var summary: String {
            let lines = message.split(whereSeparator: \.isNewline)
            return lines.prefix(5).joined(separator: "\n") + (lines.count > 5 ? "\n…" : "")
        }
    }

    /// Runs the stages connected by pipes and waits until all of them have exited.
    /// - Returns: the failure that caused the others, or nil when every tool succeeded.
    /// - Throws: `AgeGUIError.cancelled` after `cancel()`, or the error that kept a tool from starting.
    private func execute(_ stages: [Stage], onPoll: () -> Void) throws -> ToolFailure? {
        let running = try stages.map { stage in
            let process = Process()
            process.executableURL = try stage.tool.resolve()
            process.arguments = stage.arguments
            if let environment = stage.environment { process.environment = environment }
            let errors = ErrorOutput()
            process.standardError = errors.pipe
            return (tool: stage.tool, process: process, errors: errors)
        }
        for (upstream, downstream) in zip(running, running.dropFirst()) {
            let pipe = Pipe()
            upstream.process.standardOutput = pipe
            downstream.process.standardInput = pipe
        }

        processLock.lock()
        processes = running.map(\.process)
        processLock.unlock()
        defer {
            processLock.lock()
            processes.removeAll()
            processLock.unlock()
        }

        if isCancelled { throw AgeGUIError.cancelled }
        var launchError: Error?
        do {
            for stage in running {
                try stage.process.run()
                stage.errors.startReading()
            }
        } catch {
            launchError = error
            cancel()
        }

        while running.contains(where: \.process.isRunning) {
            // Again, for tools launched after the request; then wait for them to exit before cleaning up the output.
            if isCancelled { cancel() }
            onPoll()
            Thread.sleep(forTimeInterval: 0.1)
        }

        if let launchError { throw launchError }
        if isCancelled { throw AgeGUIError.cancelled }

        // When one tool stops, its neighbours fail too. A tool killed by SIGPIPE is always such a victim. Otherwise age
        // comes first: tar reports a plain "Write error" when age rejects the key, and truncated input when decryption
        // breaks off.
        let failures = running.filter { $0.process.terminationReason != .exit || $0.process.terminationStatus != 0 }
        let causes = failures.filter { $0.process.terminationReason != .uncaughtSignal || $0.process.terminationStatus != SIGPIPE }
        let candidates = causes.isEmpty ? failures : causes
        guard let culprit = [ExternalTool.age, .zstd, .tar].lazy.compactMap({ tool in candidates.first { $0.tool == tool } }).first else {
            return nil
        }
        let message = culprit.errors.text()
        return ToolFailure(tool: culprit.tool, message: message.isEmpty ? "退出码 \(culprit.process.terminationStatus)" : message)
    }

    private func tarArguments(for inputs: [URL]) -> [String] {
        inputs.reduce(into: ["-cf", "-"]) { arguments, input in
            // Without "./", tar takes a name starting with "-" for an option and "@" for an archive to include.
            arguments += ["-C", input.deletingLastPathComponent().path, "./" + input.lastPathComponent]
        }
    }

    /// Fixed length, so that any name the user may choose for the result also works while it is being written.
    private static func stagingURL(in folder: URL, isDirectory: Bool) -> URL {
        folder.appendingPathComponent("AgeGUI.partial-\(UUID().uuidString.prefix(8))", isDirectory: isDirectory)
    }

    /// Identifies a file regardless of how its path is written. Does not follow links.
    private struct FileID: Hashable {
        let device: dev_t
        let inode: ino_t

        init?(path: String) {
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            device = info.st_dev
            inode = info.st_ino
        }
    }

    private static func fileSize(at url: URL) -> Int64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value
    }

    private static func isEmptyFolder(_ url: URL) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: url.path))?.isEmpty ?? true
    }
}

/// Collects a tool's stderr while it runs. Reading only after exit would deadlock: once the pipe buffer is full, the
/// tool blocks on its next message and never exits.
private final class ErrorOutput: @unchecked Sendable {
    let pipe = Pipe()
    private static let sizeLimit = 64 * 1024
    private let lock = NSLock()
    private var data = Data()
    private let finished = DispatchSemaphore(value: 0)

    /// Call only after the process has started; the pipe never reaches its end otherwise.
    func startReading() {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            while true {
                let chunk = pipe.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                lock.lock()
                // Keep draining past the limit, but do not store it.
                data.append(chunk.prefix(Self.sizeLimit - data.count))
                lock.unlock()
            }
            finished.signal()
        }
    }

    /// Call once, after the process has exited. The wait is bounded because a helper started by the tool may still hold
    /// the pipe open.
    func text() -> String {
        _ = finished.wait(timeout: .now() + 2)
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
