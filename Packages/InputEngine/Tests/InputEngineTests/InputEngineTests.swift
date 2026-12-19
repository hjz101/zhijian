import Foundation
import XCTest
@testable import InputEngine

final class InputEngineTests: XCTestCase {
    private static var repoRimeDataURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // InputEngineTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // InputEngine
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("FreeKeyExtension/Resources/RimeData", isDirectory: true)
    }

    private func makeTempDir(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSnapshot(of directory: URL) throws -> [String: Data] {
        let fm = FileManager.default
        let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey])
        var snapshot: [String: Data] = [:]
        while let fileURL = enumerator?.nextObject() as? URL {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            if values.isRegularFile == true {
                let relative = fileURL.path.replacingOccurrences(of: directory.path + "/", with: "")
                snapshot[relative] = try Data(contentsOf: fileURL)
            }
        }
        return snapshot
    }

    func testRimePinyinTypingNihaoProducesChineseCandidateAndCommits() async throws {
        let userDir = try makeTempDir(prefix: "freekey-user")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let config = RimeEngineConfiguration(
            sharedDataDir: Self.repoRimeDataURL,
            userDataDir: userDir,
            schemaId: "freekey_pinyin",
            isEphemeral: false
        )
        let engine = RimeInputEngine(configuration: config)
        try await engine.prepareIfNeeded()

        var lastOutput = EngineOutput(committedText: nil, preedit: "", candidates: [], hasMoreCandidates: false)
        for ch in "nihao" {
            lastOutput = engine.processKey(.ascii(ch))
        }

        XCTAssertFalse(lastOutput.preedit.isEmpty, "Expected non-empty preedit for 'nihao'")
        XCTAssertEqual(
            lastOutput.candidates.first?.text,
            "你好",
            "Expected '你好' at index 0, got: \(lastOutput.candidates.map(\.text))"
        )

        let page0 = engine.fetchCandidates(page: 0, pageSize: 5)
        XCTAssertFalse(page0.isEmpty)

        let committed = engine.selectCandidate(at: 0)
        XCTAssertEqual(committed.committedText, "你好")
        XCTAssertEqual(committed.preedit, "")
        XCTAssertTrue(committed.candidates.isEmpty)

        // Verify ü -> v mapping and everyday phrase ranking.
        for (input, expected) in [("zhongguo", "中国"), ("women", "我们"), ("nv", "女"), ("lv", "绿")] {
            engine.clearComposition()
            for ch in input {
                _ = engine.processKey(.ascii(ch))
            }
            let candidates = engine.fetchCandidates(page: 0, pageSize: 20)
            XCTAssertTrue(
                candidates.contains(where: { $0.text == expected }),
                "Expected '\(expected)' for '\(input)', got: \(candidates.map(\.text))"
            )
        }
        engine.clearComposition()
        engine.releaseTransientMemory()
    }

    func testInsertTextMidCompositionCommitsTopCandidateFirst() async throws {
        let userDir = try makeTempDir(prefix: "freekey-coordinator")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let config = RimeEngineConfiguration(
            sharedDataDir: Self.repoRimeDataURL,
            userDataDir: userDir,
            schemaId: "freekey_pinyin",
            isEphemeral: false
        )
        let engine = RimeInputEngine(configuration: config)
        try await engine.prepareIfNeeded()

        let coordinator = InputCoordinator(engine: engine)
        var last = CoordinatorOutput(
            textToInsert: nil,
            deleteBackwardCount: 0,
            preedit: "",
            candidates: [],
            hasMoreCandidates: false,
            isChineseActive: true
        )
        for ch in "nihao" {
            last = coordinator.handle(.character(String(ch)))
        }
        XCTAssertFalse(last.preedit.isEmpty)
        let topCandidate = try XCTUnwrap(last.candidates.first?.text)

        let afterInsert = coordinator.handle(.insertText("！"))
        XCTAssertEqual(afterInsert.textToInsert, topCandidate + "！")
        XCTAssertEqual(afterInsert.preedit, "")
        XCTAssertTrue(afterInsert.candidates.isEmpty)
        XCTAssertEqual(afterInsert.deleteBackwardCount, 0)

        let emptyBackspace = coordinator.handle(.backspace)
        XCTAssertEqual(emptyBackspace.deleteBackwardCount, 1)

        // Backspace mid-composition edits preedit instead of deleting host text.
        _ = coordinator.handle(.character("n"))
        let beforeBackspace = coordinator.handle(.character("i"))
        XCTAssertFalse(beforeBackspace.preedit.isEmpty)
        let midBackspace = coordinator.handle(.backspace)
        XCTAssertEqual(midBackspace.deleteBackwardCount, 0)
        XCTAssertNotEqual(midBackspace.preedit, beforeBackspace.preedit)
        coordinator.clearComposition()
    }

    func testEnglishModeAndAsciiKeyboardTypeBypassRime() async throws {
        let userDir = try makeTempDir(prefix: "freekey-ascii")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let config = RimeEngineConfiguration(
            sharedDataDir: Self.repoRimeDataURL,
            userDataDir: userDir,
            schemaId: "freekey_pinyin",
            isEphemeral: false
        )
        let engine = RimeInputEngine(configuration: config)
        try await engine.prepareIfNeeded()

        let coordinator = InputCoordinator(engine: engine)

        // Toggle to English mode.
        _ = coordinator.handle(.toggleLanguage)
        XCTAssertFalse(coordinator.isChineseActive)
        let englishOut = coordinator.handle(.character("a"))
        XCTAssertEqual(englishOut.textToInsert, "a")
        XCTAssertEqual(englishOut.preedit, "")
        XCTAssertTrue(englishOut.candidates.isEmpty)

        // Re-enable Chinese, then activate ASCII/Email keyboard context.
        _ = coordinator.handle(.toggleLanguage)
        XCTAssertTrue(coordinator.isChineseActive)
        coordinator.setAsciiContext(true)
        let asciiOut = coordinator.handle(.character("a"))
        XCTAssertEqual(asciiOut.textToInsert, "a")
        XCTAssertEqual(asciiOut.preedit, "")
        XCTAssertTrue(asciiOut.candidates.isEmpty)

        // Disable ASCII context and confirm Chinese punctuator maps "." -> "。".
        coordinator.setAsciiContext(false)
        let punctOut = coordinator.handle(.character("."))
        XCTAssertEqual(punctOut.textToInsert, "。")
        XCTAssertEqual(punctOut.preedit, "")
    }

    func testEphemeralModeDoesNotWriteToSharedDataDir() async throws {
        let fm = FileManager.default
        let sharedCopy = try makeTempDir(prefix: "freekey-shared-ro")
        let placeholderUserDir = try makeTempDir(prefix: "freekey-unused-user")
        defer {
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sharedCopy.path)
            try? fm.removeItem(at: sharedCopy)
            try? fm.removeItem(at: placeholderUserDir)
        }

        for item in try fm.contentsOfDirectory(at: Self.repoRimeDataURL, includingPropertiesForKeys: nil) {
            try fm.copyItem(at: item, to: sharedCopy.appendingPathComponent(item.lastPathComponent))
        }
        let beforeSnapshot = try makeSnapshot(of: sharedCopy)
        let beforeUserContents = try fm.contentsOfDirectory(atPath: placeholderUserDir.path)

        var ephemeralDir: URL?
        do {
            let config = RimeEngineConfiguration(
                sharedDataDir: sharedCopy,
                userDataDir: placeholderUserDir,
                schemaId: "freekey_pinyin",
                isEphemeral: true
            )
            let engine = RimeInputEngine(configuration: config)
            try await engine.prepareIfNeeded()
            ephemeralDir = engine.activeUserDataDir
            let resolvedDir = try XCTUnwrap(ephemeralDir)
            XCTAssertNotEqual(resolvedDir.standardizedFileURL, sharedCopy.standardizedFileURL)
            XCTAssertNotEqual(resolvedDir.standardizedFileURL, placeholderUserDir.standardizedFileURL)
            XCTAssertTrue(fm.fileExists(atPath: resolvedDir.path))

            for ch in "nihao" {
                _ = engine.processKey(.ascii(ch))
            }
            _ = engine.selectCandidate(at: 0)
            engine.clearComposition()
        }

        let afterSnapshot = try makeSnapshot(of: sharedCopy)
        let afterUserContents = try fm.contentsOfDirectory(atPath: placeholderUserDir.path)
        XCTAssertEqual(beforeSnapshot, afterSnapshot)
        XCTAssertEqual(beforeUserContents, afterUserContents)
        if let ephemeralDir {
            XCTAssertFalse(
                fm.fileExists(atPath: ephemeralDir.path),
                "Expected ephemeral userDataDir to be cleaned up on teardown: \(ephemeralDir.path)"
            )
        }

        // Passing sharedDataDir as userDataDir in non-ephemeral mode must fall back cleanly.
        var fallbackDir: URL?
        do {
            let fallbackConfig = RimeEngineConfiguration(
                sharedDataDir: sharedCopy,
                userDataDir: sharedCopy,
                schemaId: "freekey_pinyin",
                isEphemeral: false
            )
            let fallbackEngine = RimeInputEngine(configuration: fallbackConfig)
            try await fallbackEngine.prepareIfNeeded()
            fallbackDir = fallbackEngine.activeUserDataDir
            let resolved = try XCTUnwrap(fallbackDir)
            XCTAssertNotEqual(resolved.standardizedFileURL, sharedCopy.standardizedFileURL)
            XCTAssertTrue(fm.fileExists(atPath: resolved.path))
        }
        let afterFallbackSnapshot = try makeSnapshot(of: sharedCopy)
        XCTAssertEqual(beforeSnapshot, afterFallbackSnapshot)
        if let fallbackDir {
            XCTAssertFalse(fm.fileExists(atPath: fallbackDir.path))
        }
    }

    func testConcurrentEphemeralEngineReleaseKeepsUserDataDirUntilLastReleases() async throws {
        let fm = FileManager.default
        let placeholderUserDir = try makeTempDir(prefix: "freekey-concurrent-user")
        defer { try? fm.removeItem(at: placeholderUserDir) }

        let config = RimeEngineConfiguration(
            sharedDataDir: Self.repoRimeDataURL,
            userDataDir: placeholderUserDir,
            schemaId: "freekey_pinyin",
            isEphemeral: true
        )

        var engineA: RimeInputEngine? = RimeInputEngine(configuration: config)
        var engineB: RimeInputEngine? = RimeInputEngine(configuration: config)
        try await engineA?.prepareIfNeeded()
        try await engineB?.prepareIfNeeded()

        let sharedTempDir = try XCTUnwrap(engineA?.activeUserDataDir)
        XCTAssertEqual(engineB?.activeUserDataDir?.standardizedFileURL, sharedTempDir.standardizedFileURL)
        XCTAssertTrue(fm.fileExists(atPath: sharedTempDir.path))

        // Releasing Engine A while Engine B is still active must not remove the mounted temp directory.
        engineA = nil
        XCTAssertTrue(
            fm.fileExists(atPath: sharedTempDir.path),
            "Expected mounted user_data_dir to stay alive while Engine B is active: \(sharedTempDir.path)"
        )

        var output = EngineOutput()
        for ch in "nihao" {
            output = try XCTUnwrap(engineB).processKey(.ascii(ch))
        }
        XCTAssertEqual(output.candidates.first?.text, "你好")
        XCTAssertEqual(try XCTUnwrap(engineB).selectCandidate(at: 0).committedText, "你好")

        // Once the last engine releases, RimeRuntime finalizes and deletes the owned temp directory.
        engineB = nil
        XCTAssertFalse(
            fm.fileExists(atPath: sharedTempDir.path),
            "Expected mounted user_data_dir to be removed after last engine releases: \(sharedTempDir.path)"
        )
    }

    func testCandidatePaginationLoadsSecondPageAndCommitsAbsoluteIndex() async throws {
        let userDir = try makeTempDir(prefix: "freekey-pagination")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let config = RimeEngineConfiguration(
            sharedDataDir: Self.repoRimeDataURL,
            userDataDir: userDir,
            schemaId: "freekey_pinyin",
            isEphemeral: false
        )
        let engine = RimeInputEngine(configuration: config)
        try await engine.prepareIfNeeded()

        let coordinator = InputCoordinator(engine: engine)
        var page0 = CoordinatorOutput()
        for ch in "shi" {
            page0 = coordinator.handle(.character(String(ch)))
        }
        XCTAssertEqual(page0.candidates.count, 9)
        XCTAssertTrue(page0.hasMoreCandidates, "Expected more than 9 candidates for 'shi'")

        let page1 = coordinator.loadMoreCandidates(pageSize: 9)
        XCTAssertGreaterThan(page1.candidates.count, page0.candidates.count)
        let secondPageFirst = page1.candidates[9]
        XCTAssertEqual(secondPageFirst.index, 9)
        XCTAssertFalse(secondPageFirst.text.isEmpty)

        let committed = coordinator.selectCandidate(at: secondPageFirst.index)
        XCTAssertEqual(committed.textToInsert, secondPageFirst.text)
        XCTAssertEqual(committed.preedit, "")
        XCTAssertTrue(committed.candidates.isEmpty)
        XCTAssertFalse(committed.hasMoreCandidates)
    }

    func testUpgradedMITDictionaryRanksDailyWordsOnPageZero() async throws {
        let userDir = try makeTempDir(prefix: "freekey-v11-dict")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let config = RimeEngineConfiguration(
            sharedDataDir: Self.repoRimeDataURL,
            userDataDir: userDir,
            schemaId: "freekey_pinyin",
            isEphemeral: false
        )
        let engine = RimeInputEngine(configuration: config)
        try await engine.prepareIfNeeded()

        func candidates(for input: String, pageSize: Int = 9) -> [String] {
            engine.clearComposition()
            for ch in input {
                _ = engine.processKey(.ascii(ch))
            }
            return engine.fetchCandidates(page: 0, pageSize: pageSize).map(\.text)
        }

        let dhPage0 = candidates(for: "dh")
        XCTAssertTrue(
            dhPage0.contains("电话") || dhPage0.contains("对话"),
            "Expected '电话' or '对话' on page 0 for 'dh', got: \(dhPage0)"
        )

        let jintianPage0 = candidates(for: "jintian")
        XCTAssertEqual(
            jintianPage0.first,
            "今天",
            "Expected '今天' first for 'jintian', got: \(jintianPage0)"
        )

        let xiexiePage0 = candidates(for: "xiexie")
        XCTAssertEqual(
            xiexiePage0.first,
            "谢谢",
            "Expected '谢谢' first for 'xiexie', got: \(xiexiePage0)"
        )

        let lvPage0 = candidates(for: "lv")
        XCTAssertTrue(
            lvPage0.contains("绿"),
            "Expected '绿' on page 0 for 'lv', got: \(lvPage0)"
        )
        engine.clearComposition()
    }

    func testStaleEngineDeinitAfterSharedDataDirHotSwitchDoesNotFinalizeNewRuntime() async throws {
        let fm = FileManager.default
        let sharedA = try makeTempDir(prefix: "freekey-hotswitch-a")
        let sharedB = try makeTempDir(prefix: "freekey-hotswitch-b")
        let userDir = try makeTempDir(prefix: "freekey-hotswitch-user")
        defer {
            try? fm.removeItem(at: sharedA)
            try? fm.removeItem(at: sharedB)
            try? fm.removeItem(at: userDir)
        }
        for item in try fm.contentsOfDirectory(at: Self.repoRimeDataURL, includingPropertiesForKeys: nil) {
            try fm.copyItem(at: item, to: sharedA.appendingPathComponent(item.lastPathComponent))
            try fm.copyItem(at: item, to: sharedB.appendingPathComponent(item.lastPathComponent))
        }

        var engineA: RimeInputEngine? = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: sharedA,
                userDataDir: userDir,
                schemaId: "freekey_pinyin",
                isEphemeral: true
            )
        )
        try await engineA?.prepareIfNeeded()

        // Hot-switch to a distinct sharedDataDir while engineA is still retained (e.g., cancelled Task).
        let engineB = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: sharedB,
                userDataDir: userDir,
                schemaId: "freekey_pinyin",
                isEphemeral: true
            )
        )
        try await engineB.prepareIfNeeded()

        // Dropping stale engineA must NOT destroy engineB's session or finalize its live runtime.
        engineA = nil

        var output = EngineOutput()
        for ch in "nihao" {
            output = engineB.processKey(.ascii(ch))
        }
        XCTAssertEqual(
            output.candidates.first?.text,
            "你好",
            "Expected engineB to remain functional after stale engineA deinit, got: \(output.candidates.map(\.text))"
        )
        XCTAssertEqual(engineB.selectCandidate(at: 0).committedText, "你好")
    }
}
