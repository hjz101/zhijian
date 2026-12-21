import Foundation
import InputEngine
import KeyboardCore
import Testing

private final class V17StubEngine: InputMethodEngine {
    let modeId: String = "zh_pinyin_26"
    var isChineseActive: Bool = true
    var activeSchemaId: String = BuiltinRimeSchema.pinyin.rawValue

    func prepareIfNeeded() async throws {}
    func processKey(_ key: EngineKeyInput) -> EngineOutput { EngineOutput() }
    func selectCandidate(at index: Int) -> EngineOutput { EngineOutput() }
    func deleteCandidate(at index: Int) -> EngineOutput { EngineOutput() }
    func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem] { [] }
    func fetchCandidatesPage(page: Int, pageSize: Int) -> (items: [CandidateItem], hasMore: Bool) { ([], false) }
    func clearComposition() {}
    func releaseTransientMemory() {}
    @discardableResult func selectSchema(_ schemaId: String) -> Bool { activeSchemaId = schemaId; return true }
    func applyFuzzyPinyin(_ config: FuzzyPinyinConfig) {}
}

@Suite("v1.7 InputCoordinator & Cell Dict Importer", .serialized)
struct V17CellDictImporterTests {
    @Test("InputCoordinator passes through v1.7 translation and AI panel actions cleanly")
    func coordinatorHandlesV17PanelActions() {
        let engine = V17StubEngine()
        let coordinator = InputCoordinator(engine: engine)
        let out1 = coordinator.handle(.openTranslationPanel)
        let out2 = coordinator.handle(.openAIAssistPanel)
        #expect(out1.textToInsert == nil)
        #expect(out2.textToInsert == nil)
    }

    @Test("RimePackImporter.importCellDict rejects empty and unsupported files")
    func importCellDictValidation() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v17-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = RimePackStore(rootDirectory: tmp.appendingPathComponent("packs", isDirectory: true))

        let emptyTxt = tmp.appendingPathComponent("empty.txt")
        try Data("# comment only\n".utf8).write(to: emptyTxt)
        #expect(throws: RimePackImportError.missingSchemaOrDict) {
            try RimePackImporter.importCellDict(
                from: emptyTxt,
                displayName: "空词库",
                baseDictURL: nil,
                into: store
            )
        }

        let badExt = tmp.appendingPathComponent("notes.json")
        try Data("{}".utf8).write(to: badExt)
        #expect(throws: RimePackImportError.corruptArchive) {
            try RimePackImporter.importCellDict(
                from: badExt,
                displayName: "非法格式",
                baseDictURL: nil,
                into: store
            )
        }
    }

    @Test("RimePackImporter.importCellDict merges with base dict, compiles via librime, and registers pack")
    func importCellDictEndToEndCompileAndRegister() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v17-compile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = RimePackStore(rootDirectory: tmp.appendingPathComponent("packs", isDirectory: true))

        let baseDict = tmp.appendingPathComponent("base.dict.yaml")
        let baseContent = """
        ---
        name: base
        version: "1.0"
        sort: by_weight
        ...
        啊\ta\t5000
        你好\tni hao\t4000
        """
        try Data(baseContent.utf8).write(to: baseDict)

        let cellTxt = tmp.appendingPathComponent("medical_terms.txt")
        let cellContent = "\u{FEFF}" + """
        # Medical domain terms
        阿司匹林\ta si pi lin\t9000
        心电图 xin dian tu 8500
        高血压
        """
        try Data(cellContent.utf8).write(to: cellTxt)

        let summary = try RimePackImporter.importCellDict(
            from: cellTxt,
            displayName: "医学细胞词库",
            baseDictURL: baseDict,
            into: store
        )

        #expect(summary.name == "医学细胞词库")
        #expect(summary.schemaId == "cell_medical_terms")
        #expect(summary.compiledSizeBytes > 0)
        #expect(summary.compiledSizeBytes <= RimePackImporter.maxCompiledBytes)

        let index = store.loadIndex()
        #expect(index.packs.contains(where: { $0.id == summary.id }))
    }

    @Test("CellDictParser parses and merges 10,000 entries well within 5 seconds")
    func cellDict10kPerformance() {
        var lines: [String] = []
        lines.reserveCapacity(10_000)
        for i in 0..<10_000 {
            lines.append("词条\(i)\tci tiao\t\(100 + (i % 500))")
        }
        let raw = lines.joined(separator: "\n")
        let start = CFAbsoluteTimeGetCurrent()
        let parsed = CellDictParser.parse(raw)
        let merged = CellDictParser.renderMergedRimeDictYAML(dictName: "perf_10k", cellEntries: parsed)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        #expect(parsed.count == 10_000)
        #expect(merged.contains("词条9999\tci tiao"))
        #expect(elapsed < 5.0)
    }

    @Test("Runtime fuzzy pinyin surfaces '你好' for 'lihao' when n<->l is enabled and hides it when disabled")
    func runtimeFuzzyPinyinWorksEndToEnd() async throws {
        let rimeDataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // InputEngineTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // InputEngine
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("FreeKeyExtension/Resources/RimeData", isDirectory: true)
        guard FileManager.default.fileExists(atPath: rimeDataDir.appendingPathComponent("freekey_pinyin.table.bin").path) else {
            return
        }

        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: rimeDataDir,
                userDataDir: FileManager.default.temporaryDirectory,
                schemaId: BuiltinRimeSchema.pinyin.rawValue,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()
        let coordinator = InputCoordinator(engine: engine)

        // Disabled: typing "lihao" should not surface "你好".
        coordinator.fuzzyPinyin = .none
        var outDisabled = CoordinatorOutput()
        for ch in "lihao" {
            outDisabled = coordinator.handle(.character(String(ch)))
        }
        #expect(!outDisabled.candidates.contains(where: { $0.text == "你好" }))

        // Enabled (n <-> l): typing "lihao" must surface "你好" and commit it cleanly.
        coordinator.clearComposition()
        coordinator.fuzzyPinyin = FuzzyPinyinConfig(nL: true)
        var outEnabled = CoordinatorOutput()
        for ch in "lihao" {
            outEnabled = coordinator.handle(.character(String(ch)))
        }
        let target = try #require(outEnabled.candidates.first(where: { $0.text == "你好" }))
        let committed = coordinator.selectCandidate(at: target.index)
        #expect(committed.textToInsert == "你好")
    }

    @Test("importCellDict merges with precompiled freekey_pinyin.table.bin via import_tables and preserves base vocabulary")
    func importCellDictMergesPrecompiledBaseTable() async throws {
        let baseTableURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("FreeKeyExtension/Resources/RimeData/freekey_pinyin.table.bin")
        guard FileManager.default.fileExists(atPath: baseTableURL.path) else {
            return
        }

        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v17-base-merge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = RimePackStore(rootDirectory: tmp.appendingPathComponent("packs", isDirectory: true))
        let cellTxt = tmp.appendingPathComponent("astro.txt")
        try Data("脉冲星\tmai chong xing\t9500\n".utf8).write(to: cellTxt)

        let summary = try RimePackImporter.importCellDict(
            from: cellTxt,
            displayName: "天文细胞词库",
            baseDictURL: baseTableURL,
            into: store
        )
        #expect(summary.compiledSizeBytes <= RimePackImporter.maxCompiledBytes)

        let packDir = store.packDirectory(id: summary.id)
        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: packDir,
                userDataDir: tmp.appendingPathComponent("userdb", isDirectory: true),
                schemaId: summary.schemaId,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()
        // Verify domain cell term works
        var outDomain = EngineOutput()
        for ch in "maichongxing" { outDomain = engine.processKey(.ascii(ch)) }
        #expect(outDomain.candidates.contains(where: { $0.text == "脉冲星" }))
        engine.clearComposition()
        // Verify base MIT vocabulary is preserved!
        var outBase = EngineOutput()
        for ch in "nihao" { outBase = engine.processKey(.ascii(ch)) }
        #expect(outBase.candidates.contains(where: { $0.text == "你好" }))
    }
}
