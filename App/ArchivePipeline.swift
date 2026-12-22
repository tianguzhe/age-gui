import Foundation

struct ArchivePipelineResult: Sendable {
    let locationURL: URL
    let byteCount: Int64
}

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

    /// Whether the user cancelled the current run. The tools then exit with errors of their own, which must not be
    /// reported as failures.
    private var isCancelled: Bool {
        processLock.lock()
        defer { processLock.unlock() }
        return cancelRequested
    }

    func run(
        inputs: [URL],
        recipient: String,
        outputURL: URL,
        progress: @escaping @Sendable (Double, String) -> Void
    ) throws -> ArchivePipelineResult {
        guard !inputs.isEmpty else { throw AgeGUIError.noInputs }
        guard recipient.hasPrefix("age1"), recipient.count > 20 else { throw AgeGUIError.invalidRecipient }
        guard !FileManager.default.fileExists(atPath: outputURL.path) else {
            throw AgeGUIError.outputAlreadyExists(outputURL)
        }

        let tar = try ExternalTool.tar.resolve()
        let zstd = try ExternalTool.zstd.resolve()
        let age = try ExternalTool.age.resolve()

        let tarToZstd = Pipe()
        let zstdToAge = Pipe()
        var succeeded = false
        defer {
            if !succeeded {
                try? FileManager.default.removeItem(at: outputURL)
            }
        }

        let tarProcess = Process()
        tarProcess.executableURL = tar
        tarProcess.arguments = tarArguments(for: inputs)
        tarProcess.standardOutput = tarToZstd
        let tarError = Pipe()
        tarProcess.standardError = tarError

        let zstdProcess = Process()
        zstdProcess.executableURL = zstd
        zstdProcess.arguments = ["-T0", "-19", "-q", "-c"]
        zstdProcess.standardInput = tarToZstd
        zstdProcess.standardOutput = zstdToAge
        let zstdError = Pipe()
        zstdProcess.standardError = zstdError

        let ageProcess = Process()
        ageProcess.executableURL = age
        ageProcess.arguments = ["-r", recipient, "-o", outputURL.path]
        ageProcess.standardInput = zstdToAge
        let ageError = Pipe()
        ageProcess.standardError = ageError

        processLock.lock()
        processes = [tarProcess, zstdProcess, ageProcess]
        cancelRequested = false
        processLock.unlock()
        defer {
            processLock.lock()
            processes.removeAll()
            processLock.unlock()
        }

        progress(0.05, "正在启动加密管线")
        do {
            try tarProcess.run()
            try zstdProcess.run()
            try ageProcess.run()
        } catch {
            cancel()
            throw error
        }
        progress(0.2, "正在打包并压缩")

        while tarProcess.isRunning || zstdProcess.isRunning || ageProcess.isRunning {
            // Again, for tools launched after the request; then wait for them to exit before cleaning up the output.
            if isCancelled { cancel() }
            if Task.isCancelled {
                cancel()
                throw AgeGUIError.cancelled
            }
            Thread.sleep(forTimeInterval: 0.1)
            let phase = if ageProcess.isRunning {
                0.7
            } else if zstdProcess.isRunning {
                0.5
            } else {
                0.35
            }
            progress(phase, "正在加密")
        }

        if isCancelled { throw AgeGUIError.cancelled }

        let tarMessage = String(decoding: tarError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let zstdMessage = String(decoding: zstdError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let ageMessage = String(decoding: ageError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard tarProcess.terminationStatus == 0 else {
            throw AgeGUIError.processFailed(tool: "tar", message: tarMessage.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard zstdProcess.terminationStatus == 0 else {
            throw AgeGUIError.processFailed(tool: "zstd", message: zstdMessage.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard ageProcess.terminationStatus == 0 else {
            throw AgeGUIError.processFailed(tool: "age", message: ageMessage.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        let byteCount = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        progress(1, "完成")
        succeeded = true
        return ArchivePipelineResult(locationURL: outputURL, byteCount: byteCount)
    }

    func extract(
        inputURL: URL,
        key: DecryptionKey,
        outputFolder: URL,
        progress: @escaping @Sendable (Double, String) -> Void
    ) throws -> ArchivePipelineResult {
        guard FileManager.default.fileExists(atPath: inputURL.path) else { throw AgeGUIError.noInputs }
        if case let .file(url) = key, !FileManager.default.fileExists(atPath: url.path) { throw AgeGUIError.invalidIdentity }
        let parentFolder = outputFolder.deletingLastPathComponent()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parentFolder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw AgeGUIError.invalidOutputFolder
        }
        guard !FileManager.default.fileExists(atPath: outputFolder.path) else {
            throw AgeGUIError.outputAlreadyExists(outputFolder)
        }
        try FileManager.default.createDirectory(at: outputFolder, withIntermediateDirectories: false)
        var succeeded = false
        defer {
            // Otherwise a denied KeySentry approval would make every retry fail with "output exists".
            // rmdir only removes an empty folder, so partially extracted files are never deleted.
            if !succeeded { rmdir(outputFolder.path) }
        }

        let tar = try ExternalTool.tar.resolve()
        let zstd = try ExternalTool.zstd.resolve()
        let age = try ExternalTool.age.resolve()

        let ageToZstd = Pipe()
        let zstdToTar = Pipe()
        let ageProcess = Process()
        ageProcess.executableURL = age
        ageProcess.arguments = ["-d"] + key.ageArguments + [inputURL.path]
        ageProcess.environment = KeySentryPlugin.environment(helpers: locateKeySentryHelpers())
        ageProcess.standardOutput = ageToZstd
        let ageError = Pipe()
        ageProcess.standardError = ageError

        let zstdProcess = Process()
        zstdProcess.executableURL = zstd
        zstdProcess.arguments = ["-d", "-q", "-c"]
        zstdProcess.standardInput = ageToZstd
        zstdProcess.standardOutput = zstdToTar
        let zstdError = Pipe()
        zstdProcess.standardError = zstdError

        let tarProcess = Process()
        tarProcess.executableURL = tar
        // Older versions stored absolute /Users/<user>/<folder>/ paths. Strip that legacy prefix on extraction.
        tarProcess.arguments = ["-xf", "-", "-C", outputFolder.path, "-s", ",^Users/[^/]*/[^/]*/,,"]
        tarProcess.standardInput = zstdToTar
        let tarError = Pipe()
        tarProcess.standardError = tarError

        processLock.lock()
        processes = [ageProcess, zstdProcess, tarProcess]
        cancelRequested = false
        processLock.unlock()
        defer {
            processLock.lock()
            processes.removeAll()
            processLock.unlock()
        }

        progress(0.05, "正在启动解密管线")
        do {
            try ageProcess.run()
            try zstdProcess.run()
            try tarProcess.run()
        } catch {
            cancel()
            throw error
        }
        progress(0.2, "正在解密并解压")

        while ageProcess.isRunning || zstdProcess.isRunning || tarProcess.isRunning {
            // Again, for tools launched after the request; then wait for them to exit before cleaning up the output.
            if isCancelled { cancel() }
            if Task.isCancelled {
                cancel()
                throw AgeGUIError.cancelled
            }
            Thread.sleep(forTimeInterval: 0.1)
            let phase = if tarProcess.isRunning {
                0.75
            } else if zstdProcess.isRunning {
                0.5
            } else {
                0.35
            }
            progress(phase, "正在解密并解压")
        }

        if isCancelled { throw AgeGUIError.cancelled }

        let ageMessage = String(decoding: ageError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let zstdMessage = String(decoding: zstdError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let tarMessage = String(decoding: tarError.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard ageProcess.terminationStatus == 0 else {
            throw AgeGUIError.decryptionFailure(ageMessage: ageMessage, key: key)
        }
        guard zstdProcess.terminationStatus == 0 else {
            throw AgeGUIError.processFailed(tool: "zstd", message: zstdMessage.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard tarProcess.terminationStatus == 0 else {
            throw AgeGUIError.processFailed(tool: "tar", message: tarMessage.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        progress(1, "完成")
        let attributes = try FileManager.default.attributesOfItem(atPath: inputURL.path)
        let byteCount = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        succeeded = true
        return ArchivePipelineResult(locationURL: outputFolder, byteCount: byteCount)
    }

    private func tarArguments(for inputs: [URL]) -> [String] {
        inputs.reduce(into: ["-cf", "-"]) { arguments, input in
            arguments += ["-C", input.deletingLastPathComponent().path, input.lastPathComponent]
        }
    }
}
