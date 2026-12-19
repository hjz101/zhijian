import Foundation
import XCTest
import KeyboardCore
@testable import InputEngine

final class V12MultimodalAndCoordinatorTests: XCTestCase {
    private static var repoRimeDataURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("FreeKeyExtension/Resources/RimeData", isDirectory: true)
    }

    private func makeTempDir(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testBuiltinFourSchemasCompileAndSwitchInPlaceViaSelectSchema() async throws {
        let userDir = try makeTempDir(prefix: "freekey-v12-schemas")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: Self.repoRimeDataURL,
                userDataDir: userDir,
                schemaId: BuiltinRimeSchema.pinyin.rawValue,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()

        func candidates(for input: String) -> [String] {
            engine.clearComposition()
            for ch in input {
                _ = engine.processKey(.ascii(ch))
            }
            return engine.fetchCandidates(page: 0, pageSize: 9).map(\.text)
        }

        // 1. Full Pinyin
        XCTAssertEqual(candidates(for: "nihao").first, "你好")

        // 2. Xiaohe Shuangpin (ni + h + ao(c) = nihc -> 你好; zh(v)+ong(s) + g+uo(o) = vsgo -> 中国)
        XCTAssertTrue(engine.selectSchema(BuiltinRimeSchema.xiaohe.rawValue))
        XCTAssertEqual(candidates(for: "nihc").first, "你好")
        XCTAssertTrue(candidates(for: "vsgo").contains("中国"))

        // 3. Ziranma Shuangpin (ni + h + ao(k) = nihk -> 你好; vsgo -> 中国; -ian/-iao: tm -> 天, xc -> 小/笑)
        XCTAssertTrue(engine.selectSchema(BuiltinRimeSchema.ziranma.rawValue))
        XCTAssertEqual(candidates(for: "nihk").first, "你好")
        XCTAssertTrue(candidates(for: "vsgo").contains("中国"))
        let zrmTian = candidates(for: "tm")
        XCTAssertTrue(zrmTian.contains("天"), "Expected '天' for Ziranma 'tm' (-ian), got: \(zrmTian)")
        let zrmXiao = candidates(for: "xc")
        XCTAssertTrue(zrmXiao.contains("小") || zrmXiao.contains("笑"), "Expected '小' or '笑' for Ziranma 'xc' (-iao), got: \(zrmXiao)")

        // 4. T9 9-Key Pinyin (nihao -> 64426 -> 你好; dianhua -> 3426482 -> 电话; zhongguo -> 94664486 -> 中国)
        XCTAssertTrue(engine.selectSchema(BuiltinRimeSchema.t9.rawValue))
        XCTAssertTrue(
            candidates(for: "64426").contains("你好"),
            "Expected '你好' for T9 '64426', got: \(candidates(for: "64426"))"
        )
        let t9Dianhua = candidates(for: "3426482")
        XCTAssertTrue(
            t9Dianhua.contains("电话"),
            "Expected '电话' for T9 '3426482', got: \(t9Dianhua)"
        )
        let t9Zhongguo = candidates(for: "94664486")
        XCTAssertTrue(
            t9Zhongguo.contains("中国"),
            "Expected '中国' for T9 '94664486', got: \(t9Zhongguo)"
        )
        engine.clearComposition()
    }

    func testCustomPhrasesInjectAtIndexZeroAndExpandTemplateVariables() async throws {
        let userDir = try makeTempDir(prefix: "freekey-v12-customphrase")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: Self.repoRimeDataURL,
                userDataDir: userDir,
                schemaId: BuiltinRimeSchema.pinyin.rawValue,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()

        let coordinator = InputCoordinator(engine: engine)
        var clipboardReadCount = 0
        coordinator.clipboardTextProvider = {
            clipboardReadCount += 1
            return "CLIP_VAL"
        }
        coordinator.customPhrases = [
            CustomPhrase(code: "yx", text: "me@freekey.dev", priority: 200),
            CustomPhrase(code: "rq", text: "今天:{{date}}", priority: 300),
            CustomPhrase(code: "cp", text: "粘贴:{{clipboard}}", priority: 300),
        ]

        var out = CoordinatorOutput()
        for ch in "yx" {
            out = coordinator.handle(.character(String(ch)))
        }
        XCTAssertEqual(out.candidates.first?.text, "me@freekey.dev")
        XCTAssertEqual(clipboardReadCount, 0, "Must NOT read UIPasteboard when custom phrase lacks {{clipboard}}")
        let committed = coordinator.selectCandidate(at: out.candidates[0].index)
        XCTAssertEqual(committed.textToInsert, "me@freekey.dev")
        XCTAssertEqual(committed.preedit, "")

        // Dynamic date template expands without touching clipboard.
        for ch in "rq" {
            out = coordinator.handle(.character(String(ch)))
        }
        XCTAssertEqual(clipboardReadCount, 0)
        XCTAssertTrue(out.candidates.first?.text.hasPrefix("今天:20") == true)
        let dateCommit = coordinator.selectCandidate(at: out.candidates[0].index)
        XCTAssertTrue(dateCommit.textToInsert?.hasPrefix("今天:20") == true)

        // Only a phrase containing {{clipboard}} invokes clipboardTextProvider.
        for ch in "cp" {
            out = coordinator.handle(.character(String(ch)))
        }
        XCTAssertGreaterThanOrEqual(clipboardReadCount, 1)
        XCTAssertEqual(out.candidates.first?.text, "粘贴:CLIP_VAL")
        coordinator.clearComposition()
    }

    func testInlineCalculatorModeEvaluatesAndPassesThroughStandaloneEquals() async throws {
        let userDir = try makeTempDir(prefix: "freekey-v12-calc")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: Self.repoRimeDataURL,
                userDataDir: userDir,
                schemaId: BuiltinRimeSchema.pinyin.rawValue,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()

        let coordinator = InputCoordinator(engine: engine)

        // Typing "=128*15" produces calculator candidates "1920" and "128*15=1920".
        var out = CoordinatorOutput()
        for ch in "=128*15" {
            out = coordinator.handle(.character(String(ch)))
        }
        XCTAssertEqual(out.preedit, "=128*15")
        XCTAssertEqual(out.candidates.first?.text, "1920")
        let picked = coordinator.selectCandidate(at: out.candidates[0].index)
        XCTAssertEqual(picked.textToInsert, "1920")
        XCTAssertEqual(picked.preedit, "")

        // Standalone "=" followed by space outputs "= " without swallowing "=".
        let eq = coordinator.handle(.character("="))
        XCTAssertEqual(eq.preedit, "=")
        XCTAssertTrue(coordinator.hasActiveComposition)
        let afterSpace = coordinator.handle(.space)
        XCTAssertEqual(afterSpace.textToInsert, "= ")
        XCTAssertEqual(afterSpace.preedit, "")

        // Plain assignment like "=30 " (no binary operator) must NOT swallow "=" into "30".
        for ch in "=30" {
            out = coordinator.handle(.character(String(ch)))
        }
        XCTAssertTrue(out.candidates.isEmpty, "Single number without operator must not emit calculator candidates")
        let assignSpace = coordinator.handle(.space)
        XCTAssertEqual(assignSpace.textToInsert, "=30 ")
        XCTAssertEqual(assignSpace.preedit, "")
    }

    func testAutoPairPunctuationAndEmojiCandidateInjection() async throws {
        let userDir = try makeTempDir(prefix: "freekey-v12-pair-emoji")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: Self.repoRimeDataURL,
                userDataDir: userDir,
                schemaId: BuiltinRimeSchema.pinyin.rawValue,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()

        let coordinator = InputCoordinator(engine: engine)
        coordinator.autoPairPunctuation = true
        coordinator.enableEmojiCandidates = true

        // 1. Auto-pair opening bracket in idle state returns pair + cursor offset -1.
        let paired = coordinator.handle(.insertText("（"))
        XCTAssertEqual(paired.textToInsert, "（）")
        XCTAssertEqual(paired.cursorOffsetAfterInsert, -1)

        // When disabled, inserts only the opening symbol with 0 cursor offset.
        coordinator.autoPairPunctuation = false
        let unpaired = coordinator.handle(.insertText("（"))
        XCTAssertEqual(unpaired.textToInsert, "（")
        XCTAssertEqual(unpaired.cursorOffsetAfterInsert, 0)

        // 2. Emoji injection for "kaixin" appears on page 0 without hijacking index 0 Chinese text.
        var emojiOut = CoordinatorOutput()
        for ch in "kaixin" {
            emojiOut = coordinator.handle(.character(String(ch)))
        }
        XCTAssertEqual(emojiOut.candidates.first?.text, "开心")
        let emojiItem = emojiOut.candidates.first { $0.text == "😀" || $0.text == "😄" || $0.text == "😊" }
        let unwrappedEmoji = try XCTUnwrap(emojiItem, "Expected matching emoji on page 0 for 'kaixin', got: \(emojiOut.candidates.map(\.text))")
        let emojiCommit = coordinator.selectCandidate(at: unwrappedEmoji.index)
        XCTAssertEqual(emojiCommit.textToInsert, unwrappedEmoji.text)
        XCTAssertEqual(emojiCommit.preedit, "")
    }
}
