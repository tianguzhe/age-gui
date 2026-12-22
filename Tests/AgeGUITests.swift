@testable import AgeGUI
import Foundation
import XCTest

final class AgeGUITests: XCTestCase {
    private var temporaryDirectory = URL(fileURLWithPath: "/tmp")

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AgeGUITests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testEnvironmentCheckContainsRequiredTools() {
        let status = EnvironmentStatus.current

        XCTAssertEqual(status.tools.map(\.tool), [.tar, .zstd, .age])
        XCTAssertEqual(status.tools.count, 3)
    }

    func testEncryptAndDecryptRoundTripKeepsRelativePaths() throws {
        let ageKeygen = try resolveAgeKeygen()
        let ageKey = temporaryDirectory.appendingPathComponent("key.txt")
        try run(ageKeygen, arguments: ["-o", ageKey.path])
        let keyText = try String(contentsOf: ageKey, encoding: .utf8)
        let recipient = try XCTUnwrap(keyText.split(separator: "\n").first { $0.hasPrefix("# public key:") }?.split(separator: " ").last)

        let source = temporaryDirectory.appendingPathComponent("source", isDirectory: true)
        let nested = source.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let sourceFile = nested.appendingPathComponent("message.txt")
        try Data("round trip".utf8).write(to: sourceFile)

        let encrypted = temporaryDirectory.appendingPathComponent("archive.tar.zst.age")
        let pipeline = ArchivePipeline()
        _ = try pipeline.run(
            inputs: [source],
            recipient: String(recipient),
            outputURL: encrypted,
            progress: { _ in }
        )

        let extractionBase = temporaryDirectory.appendingPathComponent("Downloads", isDirectory: true)
        let extractionFolder = extractionBase.appendingPathComponent("archive", isDirectory: true)
        try FileManager.default.createDirectory(at: extractionBase, withIntermediateDirectories: true)
        _ = try pipeline.extract(
            inputURL: encrypted,
            key: .file(ageKey),
            outputFolder: extractionFolder,
            progress: { _ in }
        )

        let restored = extractionFolder.appendingPathComponent("source/nested/message.txt")
        XCTAssertEqual(try String(contentsOf: restored, encoding: .utf8), "round trip")
        XCTAssertFalse(FileManager.default.fileExists(atPath: extractionFolder.appendingPathComponent("Users").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: extractionFolder.appendingPathComponent("tmp").path))
    }

    @MainActor
    func testDecryptionFolderUsesArchiveName() {
        let state = AppState()
        state.setOperation(.decrypt)
        state.inputs = [URL(fileURLWithPath: "/Users/mac/Downloads/archive.tar.zst.age")]
        state.outputFolder = URL(fileURLWithPath: "/Users/mac/Downloads")

        XCTAssertEqual(state.extractionURL?.path, "/Users/mac/Downloads/archive")
    }

    @MainActor
    func testStartBlockerExplainsWhatIsMissing() {
        let state = AppState()
        state.environmentStatus = EnvironmentStatus(tools: ExternalTool.allCases.map {
            ExternalToolStatus(tool: $0, path: "/usr/bin/\($0.rawValue)")
        })

        XCTAssertEqual(state.startBlocker, "请添加要打包的文件")
        state.inputs = [URL(fileURLWithPath: "/tmp/a.txt")]
        XCTAssertEqual(state.startBlocker, "请填写 age 公钥")
        state.recipient = "age1example"
        XCTAssertNil(state.startBlocker)

        state.setOperation(.decrypt)
        XCTAssertEqual(state.startBlocker, "请选择一个 .age 归档")
        state.inputs = [URL(fileURLWithPath: "/tmp/a.age")]
        state.usesKeySentry = true
        XCTAssertNil(state.startBlocker, "KeySentry needs no file")
        state.usesKeySentry = false
        XCTAssertEqual(state.startBlocker, "请选择 age 私钥")
        state.identityURL = URL(fileURLWithPath: "/tmp/key.txt")
        XCTAssertNil(state.startBlocker)

        state.environmentStatus = EnvironmentStatus(tools: [ExternalToolStatus(tool: .age, path: nil)])
        XCTAssertEqual(state.startBlocker, "缺少 age，请查看环境检测")
    }

    @MainActor
    func testRecipientFormatCheckMatchesStartValidation() {
        let state = AppState()

        XCTAssertFalse(state.isRecipientFormatValid)
        state.recipient = "age1short"
        XCTAssertFalse(state.isRecipientFormatValid)
        state.recipient = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA"
        XCTAssertFalse(state.isRecipientFormatValid)
        state.recipient = "age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p"
        XCTAssertTrue(state.isRecipientFormatValid)
    }

    func testExtractionRejectsExistingDestination() throws {
        let ageKeygen = try resolveAgeKeygen()
        let ageKey = temporaryDirectory.appendingPathComponent("key.txt")
        try run(ageKeygen, arguments: ["-o", ageKey.path])
        let keyText = try String(contentsOf: ageKey, encoding: .utf8)
        let recipient = try XCTUnwrap(keyText.split(separator: "\n").first { $0.hasPrefix("# public key:") }?.split(separator: " ").last)
        let input = temporaryDirectory.appendingPathComponent("input.txt")
        try Data("existing destination".utf8).write(to: input)
        let encrypted = temporaryDirectory.appendingPathComponent("input.age")
        let pipeline = ArchivePipeline()
        _ = try pipeline.run(inputs: [input], recipient: String(recipient), outputURL: encrypted, progress: { _ in })

        let destination = temporaryDirectory.appendingPathComponent("archive", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        XCTAssertThrowsError(try pipeline.extract(inputURL: encrypted, key: .file(ageKey), outputFolder: destination, progress: { _ in })) { error in
            XCTAssertEqual(error as? AgeGUIError, .outputAlreadyExists(destination))
        }
    }

    // MARK: - Post-quantum keys and KeySentry

    @MainActor
    func testWrappedPostQuantumRecipientIsNormalized() {
        let state = AppState()
        state.recipient = " age1pq1qqqqqqqqqq\n  qqqqqqqqqqqq\r\n"
        XCTAssertEqual(state.normalizedRecipient, "age1pq1qqqqqqqqqqqqqqqqqqqqqq")
        XCTAssertTrue(state.isRecipientFormatValid)
    }

    func testLocalPostQuantumKeyWorksWithoutKeySentry() throws {
        let key = temporaryDirectory.appendingPathComponent("pq.txt")
        try run(resolveAgeKeygen(), arguments: ["-pq", "-o", key.path])
        let encrypted = try encryptSample(to: key)
        let output = temporaryDirectory.appendingPathComponent("out")
        _ = try ArchivePipeline(locateKeySentryHelpers: { nil })
            .extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        XCTAssertEqual(try String(contentsOf: output.appendingPathComponent("sample.txt"), encoding: .utf8), "sample")
    }

    /// Runs the real age against a stand-in plugin that refuses, as KeySentry does when the user denies a request.
    func testKeySentryRefusalIsShownAndRetryIsPossible() throws {
        let key = temporaryDirectory.appendingPathComponent("pq.txt")
        try run(resolveAgeKeygen(), arguments: ["-pq", "-o", key.path])
        let encrypted = try encryptSample(to: key)
        let handle = temporaryDirectory.appendingPathComponent("handle.txt")
        try Data("AGE-PLUGIN-KEYSENTRY-1QQQQQQQQQQQQQQQQQQQQQQQQQQP4XERA\n".utf8)
            .write(to: handle)
        let helpers = temporaryDirectory.appendingPathComponent("Helpers", isDirectory: true)
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        let plugin = helpers.appendingPathComponent(KeySentryPlugin.executableName)
        let body = Data("已在 KeySentry 中拒绝解密请求".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        try Data("""
        #!/bin/sh
        while read -r line; do [ "$line" = "-> done" ] && break; done
        read -r line
        printf -- '-> error internal\\n\(body)\\n'
        read -r line; read -r line
        printf -- '-> done\\n\\n'

        """.utf8).write(to: plugin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: plugin.path)

        let output = temporaryDirectory.appendingPathComponent("out")
        let pipeline = ArchivePipeline(locateKeySentryHelpers: { helpers })
        for source in [DecryptionKey.file(handle), .keySentry] {
            XCTAssertThrowsError(try pipeline.extract(inputURL: encrypted, key: source, outputFolder: output, progress: { _ in })) {
                XCTAssertEqual($0 as? AgeGUIError, .keySentryFailed("已在 KeySentry 中拒绝解密请求"))
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        }
    }

    /// Cancelling while KeySentry waits for approval is the user's choice, not a failure of age.
    func testCancellingWhileWaitingForApprovalReportsCancelled() throws {
        let key = temporaryDirectory.appendingPathComponent("pq.txt")
        try run(resolveAgeKeygen(), arguments: ["-pq", "-o", key.path])
        let encrypted = try encryptSample(to: key)
        let helpers = temporaryDirectory.appendingPathComponent("Helpers", isDirectory: true)
        try FileManager.default.createDirectory(at: helpers, withIntermediateDirectories: true)
        let plugin = helpers.appendingPathComponent(KeySentryPlugin.executableName)
        // Reads until age closes the pipe, like the real plugin waiting for an answer.
        try Data("#!/bin/sh\ncat >/dev/null\n".utf8).write(to: plugin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: plugin.path)

        let output = temporaryDirectory.appendingPathComponent("out")
        let pipeline = ArchivePipeline(locateKeySentryHelpers: { helpers })
        let phases = PhaseRecorder()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { pipeline.cancel() }
        XCTAssertThrowsError(try pipeline.extract(inputURL: encrypted, key: .keySentry, outputFolder: output, progress: phases.record)) {
            XCTAssertEqual($0 as? AgeGUIError, .cancelled)
        }
        XCTAssertEqual(phases.all, ["等待 KeySentry 授权…"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        // A cancelled run must not affect the next one.
        _ = try pipeline.extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        XCTAssertEqual(try String(contentsOf: output.appendingPathComponent("sample.txt"), encoding: .utf8), "sample")
    }

    func testDecryptionFailureMapping() {
        XCTAssertEqual(AgeGUIError.decryptionFailure(ageMessage: "age: error: no identity matched any of the recipients\nage: report x", key: .file(URL(fileURLWithPath: "/k"))),
                       .noMatchingIdentity)
        XCTAssertEqual(AgeGUIError.decryptionFailure(ageMessage: "age: error: keysentry plugin: couldn't start plugin: \"keysentry\" plugin not found", key: .file(URL(fileURLWithPath: "/k"))),
                       .keySentryNotInstalled)
        XCTAssertEqual(AgeGUIError.decryptionFailure(ageMessage: "age: error: something else\n", key: .file(URL(fileURLWithPath: "/k"))),
                       .processFailed(tool: "age", message: "age: error: something else"))
    }

    func testKeySentryModePassesNoFile() {
        XCTAssertEqual(DecryptionKey.keySentry.ageArguments, ["-j", "keysentry"])
        XCTAssertEqual(DecryptionKey.file(URL(fileURLWithPath: "/k")).ageArguments, ["-i", "/k"])
        XCTAssertEqual(AgeGUIError.decryptionFailure(ageMessage: "age: error: no identity matched any of the recipients", key: .keySentry),
                       .noMatchingKeySentryKey)
    }

    func testPluginEnvironmentPutsKeySentryFirst() {
        let environment = KeySentryPlugin.environment(helpers: URL(fileURLWithPath: "/K/Helpers"), base: ["PATH": "/usr/bin", "A": "b"])
        XCTAssertEqual(environment, ["PATH": "/K/Helpers:/opt/homebrew/bin:/usr/local/bin:/usr/bin", "A": "b"])
    }

    // MARK: - Failure handling

    func testInputsWithTheSameNameAreRejected() throws {
        let inputs = ["/a/Report.txt", "/b/other.txt", "/b/report.txt"].map { URL(fileURLWithPath: $0) }
        XCTAssertEqual(ArchivePipeline.duplicateName(in: inputs), "report.txt")
        XCTAssertNil(ArchivePipeline.duplicateName(in: Array(inputs.prefix(2))))
        let output = temporaryDirectory.appendingPathComponent("out.age")
        XCTAssertThrowsError(try ArchivePipeline().run(inputs: inputs, recipient: Self.unusedRecipient, outputURL: output, progress: { _ in })) {
            XCTAssertEqual($0 as? AgeGUIError, .duplicateInputName("report.txt"))
        }
    }

    func testNamesThatLookLikeTarArgumentsRoundTrip() throws {
        let key = try makeKey()
        let inputs = ["-dash", "@at"].map { temporaryDirectory.appendingPathComponent($0) }
        for input in inputs {
            try Data(input.lastPathComponent.utf8).write(to: input)
        }
        let encrypted = temporaryDirectory.appendingPathComponent("names.age")
        let output = temporaryDirectory.appendingPathComponent("out")
        _ = try ArchivePipeline().run(inputs: inputs, recipient: recipient(of: key), outputURL: encrypted, progress: { _ in })
        _ = try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: output.path).sorted(), ["-dash", "@at"])
    }

    /// tar warns about each unreadable empty file (58 bytes) but still succeeds. 1500 of them overflow the 64 KB stderr
    /// pipe, which used to hang the run forever.
    func testManyWarningsDoNotBlockThePipeline() throws {
        // Outside the assertion below, which would report the skip for a missing age as a failure.
        let recipient = try recipient(of: makeKey())
        let source = temporaryDirectory.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        for index in 0 ..< 1500 {
            let file = source.appendingPathComponent(String(repeating: "n", count: 150) + "\(index)")
            try Data().write(to: file)
            XCTAssertEqual(chmod(file.path, 0), 0)
        }
        let pipeline = ArchivePipeline()
        let output = temporaryDirectory.appendingPathComponent("out.age")
        // Turns a regression into a failure instead of a hung test run.
        let watchdog = DispatchWorkItem { pipeline.cancel() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: watchdog)
        defer { watchdog.cancel() }
        XCTAssertNoThrow(try pipeline.run(inputs: [source], recipient: recipient, outputURL: output, progress: { _ in }))
    }

    func testRejectedRecipientIsBlamedOnAge() throws {
        _ = try resolveAgeKeygen() // Skips when age is not installed.
        let source = try makeRandomFile("big", size: 8_000_000)
        let output = temporaryDirectory.appendingPathComponent("out.age")
        XCTAssertThrowsError(try ArchivePipeline().run(inputs: [source], recipient: "age1invalidinvalidinvalidinvalid", outputURL: output, progress: { _ in })) {
            guard case let .processFailed(tool, message) = $0 as? AgeGUIError else { return XCTFail("\($0)") }
            XCTAssertEqual(tool, "age")
            XCTAssertTrue(message.contains("malformed recipient"), message)
        }
    }

    func testPayloadThatIsNotZstdIsBlamedOnZstd() throws {
        let key = try makeKey()
        let encrypted = temporaryDirectory.appendingPathComponent("raw.age")
        try run(ExternalTool.age.resolve(), arguments: ["-r", recipient(of: key), "-o", encrypted.path, makeRandomFile("raw", size: 8_000_000).path])
        let output = temporaryDirectory.appendingPathComponent("out")
        XCTAssertThrowsError(try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })) {
            guard case let .processFailed(tool, _) = $0 as? AgeGUIError else { return XCTFail("\($0)") }
            XCTAssertEqual(tool, "zstd")
        }
        XCTAssertEqual(try partialFolders(), [])
    }

    func testDamagedArchiveLeavesNothingBehindAndCanBeRetried() throws {
        let key = try makeKey()
        let encrypted = temporaryDirectory.appendingPathComponent("damaged.age")
        let inputs = try [makeRandomFile("1", size: 3_000_000), makeRandomFile("2", size: 3_000_000)]
        _ = try ArchivePipeline().run(inputs: inputs, recipient: recipient(of: key), outputURL: encrypted, progress: { _ in })
        let intact = try Data(contentsOf: encrypted)
        try intact.prefix(4_000_000).write(to: encrypted)

        let output = temporaryDirectory.appendingPathComponent("out")
        XCTAssertThrowsError(try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })) {
            guard case let .processFailed(tool, _) = $0 as? AgeGUIError else { return XCTFail("\($0)") }
            XCTAssertEqual(tool, "age")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        XCTAssertEqual(try partialFolders(), [])

        try intact.write(to: encrypted)
        _ = try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        XCTAssertEqual(try Data(contentsOf: output.appendingPathComponent("2")), try Data(contentsOf: inputs[1]))
    }

    /// The encryption is intact but the tar inside is cut off: what could be restored must not be deleted.
    func testFilesRestoredBeforeATarErrorAreKept() throws {
        let key = try makeKey()
        let tar = temporaryDirectory.appendingPathComponent("cut.tar")
        let inputs = try [makeRandomFile("1", size: 1_000_000), makeRandomFile("2", size: 1_000_000)]
        try run(ExternalTool.tar.resolve(), arguments: ["-cf", tar.path, "-C", temporaryDirectory.path, "1", "2"])
        try Data(contentsOf: tar).prefix(1_500_000).write(to: tar)
        let compressed = temporaryDirectory.appendingPathComponent("cut.tar.zst")
        try run(ExternalTool.zstd.resolve(), arguments: ["-q", tar.path, "-o", compressed.path])
        let encrypted = temporaryDirectory.appendingPathComponent("cut.age")
        try run(ExternalTool.age.resolve(), arguments: ["-r", recipient(of: key), "-o", encrypted.path, compressed.path])

        let output = temporaryDirectory.appendingPathComponent("out")
        XCTAssertThrowsError(try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })) {
            guard case let .partialOutputKept(folder, _) = $0 as? AgeGUIError else { return XCTFail("\($0)") }
            XCTAssertEqual(try? Data(contentsOf: folder.appendingPathComponent("1")), try? Data(contentsOf: inputs[0]))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    @MainActor
    func testResultLocationSurvivesLaterEdits() async throws {
        let state = AppState()
        state.inputs = try [makeRandomFile("file", size: 1000)]
        state.recipient = try recipient(of: makeKey())
        state.outputFolder = temporaryDirectory
        state.outputName = "first.age"
        state.start()
        for _ in 0 ..< 100 where state.isRunning {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNil(state.errorMessage)
        state.outputName = "second.age"
        XCTAssertEqual(state.resultURL?.lastPathComponent, "first.age")
    }

    private static let unusedRecipient = "age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p"

    private func makeKey() throws -> URL {
        let key = temporaryDirectory.appendingPathComponent("key-\(UUID().uuidString).txt")
        try run(resolveAgeKeygen(), arguments: ["-o", key.path])
        return key
    }

    private func recipient(of key: URL) throws -> String {
        try String(XCTUnwrap(String(contentsOf: key, encoding: .utf8).split(separator: "\n")
                .first { $0.hasPrefix("# public key:") }?.split(separator: " ").last))
    }

    private func makeRandomFile(_ name: String, size: Int) throws -> URL {
        let url = temporaryDirectory.appendingPathComponent(name)
        let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/dev/urandom"))
        defer { try? handle.close() }
        try XCTUnwrap(handle.read(upToCount: size)).write(to: url)
        return url
    }

    private func partialFolders() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: temporaryDirectory.path).filter { $0.contains(".partial-") }
    }

    private func encryptSample(to key: URL) throws -> URL {
        let recipient = try XCTUnwrap(String(contentsOf: key, encoding: .utf8).split(separator: "\n")
            .first { $0.hasPrefix("# public key:") }?.split(separator: " ").last)
        let source = temporaryDirectory.appendingPathComponent("sample.txt")
        try Data("sample".utf8).write(to: source)
        let encrypted = temporaryDirectory.appendingPathComponent("sample.age")
        _ = try ArchivePipeline().run(inputs: [source], recipient: String(recipient), outputURL: encrypted, progress: { _ in })
        return encrypted
    }

    private func resolveAgeKeygen() throws -> URL {
        for path in ["/opt/homebrew/bin/age-keygen", "/usr/local/bin/age-keygen", "/usr/bin/age-keygen"] {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }
        throw XCTSkip("age-keygen 未安装")
    }

    private func run(_ executableURL: URL, arguments: [String]) throws {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
    }
}

private final class PhaseRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var phases: Set<String> = []

    var all: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return phases
    }

    @Sendable func record(_ phase: String) {
        lock.lock()
        defer { lock.unlock() }
        phases.insert(phase)
    }
}
