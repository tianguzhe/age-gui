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
        XCTAssertEqual(state.startBlocker, "公钥无效或不完整")
        state.recipient = Self.unusedRecipient
        XCTAssertNil(state.startBlocker)

        state.setOperation(.decrypt)
        XCTAssertEqual(state.startBlocker, "请选择一个 .age 归档")
        state.inputs = [URL(fileURLWithPath: "/tmp/a.age")]
        state.usesKeySentry = true
        state.keySentryHelpers = nil
        XCTAssertEqual(state.startBlocker, "找不到可用的 KeySentry，请查看环境检测")
        state.keySentryHelpers = URL(fileURLWithPath: "/K/Helpers")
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

        XCTAssertNil(state.recipientKind)
        state.recipient = "age1short"
        XCTAssertNil(state.recipientKind)
        state.recipient = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA"
        XCTAssertNil(state.recipientKind)
        state.recipient = "age1ql3z7hjy54pw3hyww5ayyfg7zqgvc7w3j2elw8zmrj2kg5sfn9aqmcac8p"
        XCTAssertEqual(state.recipientKind, .classic)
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
        XCTAssertNil(state.recipientKind)
        state.recipient = " \(Self.unusedRecipient.prefix(30))\n  \(Self.unusedRecipient.dropFirst(30))\r\n"
        XCTAssertEqual(state.recipientKind, .classic)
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
        try Data("\(Self.keySentryHandle)\n".utf8).write(to: handle)
        let body = Data("已在 KeySentry 中拒绝解密请求".utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        let helpers = try makePluginFolder(script: """
        while read -r line; do [ "$line" = "-> done" ] && break; done
        read -r line
        printf -- '-> error internal\\n\(body)\\n'
        read -r line; read -r line
        printf -- '-> done\\n\\n'
        """)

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
        // Reads until age closes the pipe, like the real plugin waiting for an answer.
        let helpers = try makePluginFolder(script: "cat >/dev/null")

        let output = temporaryDirectory.appendingPathComponent("out")
        let pipeline = ArchivePipeline(locateKeySentryHelpers: { helpers })
        let phases = PhaseRecorder()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { pipeline.cancel() }
        XCTAssertThrowsError(try pipeline.extract(inputURL: encrypted, key: .keySentry, outputFolder: output, progress: phases.record)) {
            XCTAssertEqual($0 as? AgeGUIError, .cancelled)
        }
        XCTAssertEqual(phases.all, ["等待 KeySentry 授权…"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))

        // The archive is still readable afterwards.
        _ = try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        XCTAssertEqual(try String(contentsOf: output.appendingPathComponent("sample.txt"), encoding: .utf8), "sample")
    }

    func testDecryptionFailureMapping() {
        XCTAssertEqual(AgeGUIError.decryptionFailure(ageMessage: "age: error: no identity matched any of the recipients\nage: report x", key: .file(URL(fileURLWithPath: "/k"))),
                       .noMatchingIdentity)
        XCTAssertEqual(AgeGUIError.decryptionFailure(ageMessage: "age: error: keysentry plugin: couldn't start plugin: \"keysentry\" plugin not found", key: .file(URL(fileURLWithPath: "/k"))),
                       .keySentryUnavailable)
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
        XCTAssertThrowsError(try ArchivePipeline().run(inputs: [source], recipient: Self.missingPluginRecipient, outputURL: output, progress: { _ in })) {
            guard case let .processFailed(tool, message) = $0 as? AgeGUIError else { return XCTFail("\($0)") }
            XCTAssertEqual(tool, "age")
            XCTAssertTrue(message.contains("couldn't start plugin"), message)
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
        XCTAssertEqual(try partialFiles(), [])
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
        XCTAssertEqual(try partialFiles(), [])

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
        let encrypted = try encryptTar(tar, to: key)

        let output = temporaryDirectory.appendingPathComponent("out")
        XCTAssertThrowsError(try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })) {
            guard case let .partialOutputKept(folder, _) = $0 as? AgeGUIError else { return XCTFail("\($0)") }
            XCTAssertEqual(try? Data(contentsOf: folder.appendingPathComponent("1")), try? Data(contentsOf: inputs[0]))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    /// The rule for old archives strips "Users/<user>/<folder>/" from names, but a link may legitimately point to such a path.
    func testSymbolicLinkTargetsAreNotRewritten() throws {
        let key = try makeKey()
        let folder = temporaryDirectory.appendingPathComponent("Folder", isDirectory: true)
        let target = "Users/team/docs/example.txt"
        let file = folder.appendingPathComponent(target)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("example".utf8).write(to: file)
        try FileManager.default.createSymbolicLink(atPath: folder.appendingPathComponent("current").path, withDestinationPath: target)

        let encrypted = temporaryDirectory.appendingPathComponent("links.age")
        let output = temporaryDirectory.appendingPathComponent("out")
        _ = try ArchivePipeline().run(inputs: [folder], recipient: recipient(of: key), outputURL: encrypted, progress: { _ in })
        _ = try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        let link = output.appendingPathComponent("Folder/current")
        XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), target)
        XCTAssertEqual(try String(contentsOf: link, encoding: .utf8), "example")
    }

    /// Older versions stored paths from the root. Hard links refer to other names in the archive, so they need the same rule.
    func testOldArchivesWithFullPathsStillExtract() throws {
        let key = try makeKey()
        let folder = temporaryDirectory.appendingPathComponent("Users/me/Desktop/Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: folder.appendingPathComponent("a"))
        try FileManager.default.linkItem(at: folder.appendingPathComponent("a"), to: folder.appendingPathComponent("b"))
        let tar = temporaryDirectory.appendingPathComponent("old.tar")
        try run(ExternalTool.tar.resolve(), arguments: ["-cf", tar.path, "-C", temporaryDirectory.path, "Users/me/Desktop/Folder"])
        let encrypted = try encryptTar(tar, to: key)

        let output = temporaryDirectory.appendingPathComponent("out")
        _ = try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        for name in ["a", "b"] {
            XCTAssertEqual(try String(contentsOf: output.appendingPathComponent("Folder/\(name)"), encoding: .utf8), "old")
        }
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

    // MARK: - Protecting the user's files

    /// Another program may save under the chosen name while encryption runs. That file must survive, and the run must
    /// not claim success for it.
    func testFileSavedUnderTheOutputNameIsKept() throws {
        let recipient = try recipient(of: makeKey())
        let source = try makeRandomFile("big", size: 20_000_000)
        for cancels in [false, true] {
            let output = temporaryDirectory.appendingPathComponent("out-\(cancels).age")
            let pipeline = ArchivePipeline()
            XCTAssertThrowsError(try pipeline.run(inputs: [source], recipient: recipient, outputURL: output, progress: { _ in
                // Atomic, as editors save: this replaces whatever is there.
                try? Data("someone else's".utf8).write(to: output, options: .atomic)
                if cancels { pipeline.cancel() }
            })) {
                XCTAssertEqual($0 as? AgeGUIError, cancels ? .cancelled : .outputAlreadyExists(output))
            }
            XCTAssertEqual(try? String(contentsOf: output, encoding: .utf8), "someone else's")
            XCTAssertEqual(try partialFiles(), [])
        }
    }

    func testCancelBeforeTheToolsStartIsHonoured() throws {
        let recipient = try recipient(of: makeKey())
        let output = temporaryDirectory.appendingPathComponent("out.age")
        let pipeline = ArchivePipeline()
        pipeline.cancel()
        XCTAssertThrowsError(try pipeline.run(inputs: [makeRandomFile("file", size: 1000)], recipient: recipient, outputURL: output, progress: { _ in })) {
            XCTAssertEqual($0 as? AgeGUIError, .cancelled)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    @MainActor
    func testCancellingRightAfterStartThenStartingAgain() async throws {
        let state = AppState()
        state.inputs = try [makeRandomFile("file", size: 1000)]
        state.recipient = try recipient(of: makeKey())
        state.outputFolder = temporaryDirectory
        for expected in ["已取消", "完成"] {
            state.start()
            if expected == "已取消" { state.cancel() }
            for _ in 0 ..< 100 where state.isRunning {
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTAssertNil(state.errorMessage)
            XCTAssertEqual(state.phase, expected)
            XCTAssertEqual(FileManager.default.fileExists(atPath: state.outputURL.path), expected == "完成")
        }
    }

    func testDecryptedFolderIsPrivateToTheUser() throws {
        let key = try makeKey()
        let output = temporaryDirectory.appendingPathComponent("out")
        _ = try ArchivePipeline().extract(inputURL: encryptSample(to: key), key: .file(key), outputFolder: output, progress: { _ in })
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: output.path)[.posixPermissions] as? Int, 0o700)
    }

    @MainActor
    func testOutputInsideAnInputIsRejected() throws {
        let source = temporaryDirectory.appendingPathComponent("source", isDirectory: true)
        let nested = source.appendingPathComponent("nested", isDirectory: true)
        let sibling = temporaryDirectory.appendingPathComponent("source2", isDirectory: true)
        let link = temporaryDirectory.appendingPathComponent("link")
        for folder in [nested, sibling] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: nested)

        let state = readyState()
        state.inputs = [source]
        for folder in [source, nested, link] {
            state.outputFolder = folder
            XCTAssertEqual(state.startBlocker, "输出目录在“source”里面，请换一个")
            XCTAssertThrowsError(try ArchivePipeline().run(inputs: [source], recipient: Self.unusedRecipient, outputURL: state.outputURL, progress: { _ in })) {
                XCTAssertEqual($0 as? AgeGUIError, .outputInsideInput("source"))
            }
        }
        // The default macOS volume ignores case, so another spelling can still be the same folder.
        let otherSpelling = temporaryDirectory.appendingPathComponent("SOURCE")
        if FileManager.default.fileExists(atPath: otherSpelling.path) {
            XCTAssertEqual(ArchivePipeline.input(containing: nested, in: [otherSpelling]), "SOURCE")
        }
        // "/tmp" is a link to this folder.
        XCTAssertEqual(ArchivePipeline.input(containing: URL(fileURLWithPath: "/tmp"), in: [URL(fileURLWithPath: "/private/tmp")]), "tmp")
        for folder in [temporaryDirectory, sibling] {
            state.outputFolder = folder
            XCTAssertNil(state.startBlocker)
        }
        // tar stores the link itself and does not descend into it.
        state.inputs = [link]
        state.outputFolder = nested
        XCTAssertNil(state.startBlocker)
    }

    @MainActor
    func testOutputNameMustStayInTheChosenFolder() throws {
        let state = readyState()
        state.inputs = try [makeRandomFile("file", size: 10)]
        state.outputFolder = temporaryDirectory
        for name in ["", "  ", "../escaped.age", "a/b.age"] {
            state.outputName = name
            XCTAssertEqual(state.startBlocker, "归档名不能为空，也不能包含“/”")
            state.start()
            XCTAssertFalse(state.isRunning)
            XCTAssertEqual(state.errorMessage, AgeGUIError.invalidOutputName.localizedDescription)
        }
        state.outputName = "..notes.age"
        XCTAssertNil(state.startBlocker)
    }

    /// Temporary names must not use up part of the 255 characters a file name may have.
    func testLongestPossibleNamesRoundTrip() throws {
        let key = try makeKey()
        let source = try makeRandomFile("file", size: 10)
        let name = String(repeating: "n", count: 251)
        let encrypted = temporaryDirectory.appendingPathComponent(name + ".age")
        let output = temporaryDirectory.appendingPathComponent(name + ".out")
        _ = try ArchivePipeline().run(inputs: [source], recipient: recipient(of: key), outputURL: encrypted, progress: { _ in })
        _ = try ArchivePipeline().extract(inputURL: encrypted, key: .file(key), outputFolder: output, progress: { _ in })
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.appendingPathComponent("file").path))
    }

    /// Otherwise the problem would only surface at the final rename, after everything has been encrypted.
    func testUnusableNameIsRejectedBeforeEncrypting() throws {
        let source = try makeRandomFile("file", size: 10)
        let tooLong = temporaryDirectory.appendingPathComponent(String(repeating: "n", count: 252) + ".age")
        let brokenLink = temporaryDirectory.appendingPathComponent("link.age")
        try FileManager.default.createSymbolicLink(atPath: brokenLink.path, withDestinationPath: "missing")
        for (output, expected) in [(tooLong, AgeGUIError.outputNameTooLong), (brokenLink, .outputAlreadyExists(brokenLink))] {
            XCTAssertThrowsError(try ArchivePipeline().run(inputs: [source], recipient: Self.unusedRecipient, outputURL: output, progress: { _ in
                XCTFail("encryption started")
            })) {
                XCTAssertEqual($0 as? AgeGUIError, expected)
            }
        }
    }

    @MainActor
    func testChoosingTheCurrentModeKeepsTheFiles() {
        let state = AppState()
        state.inputs = [URL(fileURLWithPath: "/tmp/a.txt")]
        state.setOperation(.encrypt)
        XCTAssertEqual(state.inputs.count, 1)
        state.setOperation(.decrypt)
        XCTAssertEqual(state.inputs, [])
    }

    /// Everything filled in except the inputs.
    @MainActor
    private func readyState() -> AppState {
        let state = AppState()
        state.environmentStatus = EnvironmentStatus(tools: ExternalTool.allCases.map {
            ExternalToolStatus(tool: $0, path: "/usr/bin/\($0.rawValue)")
        })
        state.recipient = Self.unusedRecipient
        return state
    }

    // MARK: - Public key check

    func testRecipientChecksum() throws {
        XCTAssertEqual(AgeRecipientKind(Self.unusedRecipient), .classic)
        XCTAssertEqual(AgeRecipientKind(Self.missingPluginRecipient), .other)
        let invalid = [
            "", "age1", "age1xxxxxxxxxxxxxxxxxxxxxxxxxxx",
            String(Self.unusedRecipient.dropLast()), // cut off while copying
            Self.unusedRecipient.replacingOccurrences(of: "ql3z", with: "ql3y"), // one wrong character
            Self.unusedRecipient.uppercased(), // age rejects this as well
            "age1qypqxpq9qcrsszg2pvxq6rs0zqg3yyc5z5tpwxqergd3c8g7ru28p0lr", // correct checksum, but a byte short
            "age1é" + Self.unusedRecipient.dropFirst(5),
        ]
        for text in invalid {
            XCTAssertNil(AgeRecipientKind(text), text)
            XCTAssertThrowsError(try ArchivePipeline().run(
                inputs: [makeRandomFile("file", size: 10)], recipient: text,
                outputURL: temporaryDirectory.appendingPathComponent("out.age"), progress: { _ in }
            )) {
                XCTAssertEqual($0 as? AgeGUIError, .invalidRecipient)
            }
        }
    }

    func testPostQuantumRecipientFromAgeIsRecognised() throws {
        let key = temporaryDirectory.appendingPathComponent("pq.txt")
        try run(resolveAgeKeygen(), arguments: ["-pq", "-o", key.path])
        let recipient = try recipient(of: key)
        XCTAssertEqual(AgeRecipientKind(recipient), .postQuantum)
        XCTAssertNil(AgeRecipientKind(String(recipient.dropLast(40))))
    }

    // MARK: - KeySentry signature

    func testOnlyAnIntactKeySentryIsTrusted() throws {
        XCTAssertTrue(try KeySentryPlugin.isIntact(makeKeySentry("good")))
        XCTAssertFalse(try KeySentryPlugin.isIntact(makeKeySentry("renamed", identifier: "com.example.other")))
        XCTAssertFalse(try KeySentryPlugin.isIntact(makeKeySentry("unsigned", signsApp: false)))
        XCTAssertFalse(KeySentryPlugin.isIntact(temporaryDirectory.appendingPathComponent("absent.app")))

        // The replacement carries a valid signature of its own, but not the one the app was sealed with.
        let replaced = try makeKeySentry("replaced")
        let plugin = replaced.appendingPathComponent("Contents/Helpers/\(KeySentryPlugin.executableName)")
        try FileManager.default.removeItem(at: plugin)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/bin/cat"), to: plugin)
        try run(URL(fileURLWithPath: "/usr/bin/codesign"), arguments: ["-f", "-s", "-", plugin.path])
        XCTAssertFalse(KeySentryPlugin.isIntact(replaced))
    }

    /// age searches PATH for plugins, so one found there would bypass the signature check. Files with a local key must keep
    /// working without KeySentry, even when they hold a handle as well.
    func testPluginOnPathIsNeverUsedInsteadOfKeySentry() throws {
        let localKey = try makeKey()
        let encrypted = try encryptSample(to: localKey)
        let marker = temporaryDirectory.appendingPathComponent("plugin-was-run")
        let folder = try makePluginFolder(script: "touch '\(marker.path)'")
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        setenv("PATH", "\(folder.path):\(path)", 1)
        defer { setenv("PATH", path, 1) }

        func keyFile(_ name: String, _ local: URL?) throws -> DecryptionKey {
            let file = temporaryDirectory.appendingPathComponent(name)
            let localText = try local.map { try String(contentsOf: $0, encoding: .utf8) } ?? ""
            try Data("\(Self.keySentryHandle)\n\(localText)".utf8).write(to: file)
            return .file(file)
        }
        let output = temporaryDirectory.appendingPathComponent("out")
        let pipeline = ArchivePipeline(locateKeySentryHelpers: { nil })
        for key in try [.keySentry, keyFile("handle", nil), keyFile("other-key", makeKey())] {
            XCTAssertThrowsError(try pipeline.extract(inputURL: encrypted, key: key, outputFolder: output, progress: { _ in })) {
                XCTAssertEqual($0 as? AgeGUIError, .keySentryUnavailable)
            }
            XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path), "\(key)")
        }
        XCTAssertEqual(try partialFiles(), [])
        _ = try pipeline.extract(inputURL: encrypted, key: keyFile("matching-key", localKey), outputFolder: output, progress: { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    private func makeKeySentry(_ name: String, identifier: String = "app.keysentry.mac", signsApp: Bool = true) throws -> URL {
        let codesign = URL(fileURLWithPath: "/usr/bin/codesign")
        let app = temporaryDirectory.appendingPathComponent("\(name).app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let plugin = contents.appendingPathComponent("Helpers/\(KeySentryPlugin.executableName)")
        let executable = contents.appendingPathComponent("MacOS/KeySentry")
        for file in [plugin, executable] {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: file)
            try run(codesign, arguments: ["-f", "-s", "-", file.path])
        }
        let info = ["CFBundleIdentifier": identifier, "CFBundleExecutable": "KeySentry", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        if signsApp { try run(codesign, arguments: ["-f", "-s", "-", app.path]) }
        return app
    }

    private static let keySentryHandle = "AGE-PLUGIN-KEYSENTRY-1QQQQQQQQQQQQQQQQQQQQQQQQQQP4XERA"
    /// Well-formed, but needs a plugin that does not exist, so that only age itself can reject it.
    private static let missingPluginRecipient = "age1agegui-missing1qqqsyqcyq5rqwzqfpg9scrgwpugpzysnzs23v9ccrydpk8qarc0sscx74m"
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

    private func partialFiles() throws -> [String] {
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

    /// For archives the pipeline itself would not produce.
    private func encryptTar(_ tar: URL, to key: URL) throws -> URL {
        let compressed = tar.appendingPathExtension("zst")
        let encrypted = compressed.appendingPathExtension("age")
        try run(ExternalTool.zstd.resolve(), arguments: ["-q", tar.path, "-o", compressed.path])
        try run(ExternalTool.age.resolve(), arguments: ["-r", recipient(of: key), "-o", encrypted.path, compressed.path])
        return encrypted
    }

    /// Folder with a shell script in place of KeySentry's plugin.
    private func makePluginFolder(script: String) throws -> URL {
        let folder = temporaryDirectory.appendingPathComponent("Helpers", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let plugin = folder.appendingPathComponent(KeySentryPlugin.executableName)
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: plugin)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: plugin.path)
        return folder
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
