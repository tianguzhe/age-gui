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
            progress: { _, _ in }
        )

        let extractionBase = temporaryDirectory.appendingPathComponent("Downloads", isDirectory: true)
        let extractionFolder = extractionBase.appendingPathComponent("archive", isDirectory: true)
        try FileManager.default.createDirectory(at: extractionBase, withIntermediateDirectories: true)
        _ = try pipeline.extract(
            inputURL: encrypted,
            identityURL: ageKey,
            outputFolder: extractionFolder,
            progress: { _, _ in }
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
        _ = try pipeline.run(inputs: [input], recipient: String(recipient), outputURL: encrypted, progress: { _, _ in })

        let destination = temporaryDirectory.appendingPathComponent("archive", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        XCTAssertThrowsError(try pipeline.extract(inputURL: encrypted, identityURL: ageKey, outputFolder: destination, progress: { _, _ in })) { error in
            XCTAssertEqual(error as? AgeGUIError, .outputAlreadyExists(destination))
        }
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
