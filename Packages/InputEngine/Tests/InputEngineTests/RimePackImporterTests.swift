import Foundation
import XCTest
import KeyboardCore
import ZIPFoundation
@testable import InputEngine

final class RimePackImporterTests: XCTestCase {
    private func makeTempDir(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeZip(at url: URL, entries: [(path: String, data: Data)]) throws {
        let archive = try Archive(url: url, accessMode: .create)
        for entry in entries {
            try archive.addEntry(
                with: entry.path,
                type: .file,
                uncompressedSize: Int64(entry.data.count),
                compressionMethod: .deflate,
                provider: { position, size in
                    let start = Int(position)
                    let end = min(start + size, entry.data.count)
                    return entry.data.subdata(in: start..<end)
                }
            )
        }
    }

    func testImportSingleDictYamlWrapsSchemaCompilesAndProducesCustomWord() async throws {
        let root = try makeTempDir(prefix: "freekey-importer-dict")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = RimePackStore(rootDirectory: root.appendingPathComponent("store", isDirectory: true))
        let dictURL = root.appendingPathComponent("custom_words.dict.yaml")
        let dictContent = """
        ---
        name: custom_words
        version: "1.0"
        sort: by_weight
        ...
        啊\ta\t1000
        测试词\tce shi ci\t9000
        你好\tni hao\t5000
        """
        try Data(dictContent.utf8).write(to: dictURL)

        let summary = try RimePackImporter.importPack(
            from: dictURL,
            displayName: "测试自建词库",
            into: store
        )
        XCTAssertEqual(summary.name, "测试自建词库")
        XCTAssertGreaterThan(summary.compiledSizeBytes, 0)
        XCTAssertLessThanOrEqual(summary.compiledSizeBytes, RimePackImporter.maxCompiledBytes)

        let packDir = store.packDirectory(id: summary.id)
        let userDir = try makeTempDir(prefix: "freekey-importer-user")
        defer { try? FileManager.default.removeItem(at: userDir) }

        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: packDir,
                userDataDir: userDir,
                schemaId: summary.schemaId,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()
        for ch in "ceshici" {
            _ = engine.processKey(.ascii(ch))
        }
        let candidates = engine.fetchCandidates(page: 0, pageSize: 9).map(\.text)
        XCTAssertEqual(candidates.first, "测试词", "Expected '测试词' first, got: \(candidates)")
        engine.clearComposition()
    }

    func testImportNestedZipStripsRootAndPatchesMobileCommaPaging() async throws {
        let root = try makeTempDir(prefix: "freekey-importer-zip")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = RimePackStore(rootDirectory: root.appendingPathComponent("store", isDirectory: true))
        let zipURL = root.appendingPathComponent("nested_schema.zip")

        let defaultYaml = """
        config_version: "1.0"
        schema_list:
          - schema: mini_pinyin
        menu:
          page_size: 9
        key_binder:
          bindings:
            - { when: paging, accept: comma, send: Page_Up }
            - { when: has_menu, accept: period, send: Page_Down }
            - { when: has_menu, accept: minus, send: Page_Up }
            - { when: has_menu, accept: equal, send: Page_Down }
        """
        let schemaYaml = """
        schema:
          schema_id: mini_pinyin
          name: Mini Pinyin
          version: "1.0"
        engine:
          processors:
            - ascii_composer
            - key_binder
            - speller
            - punctuator
            - selector
            - navigator
            - express_editor
          segmentors:
            - ascii_segmentor
            - abc_segmentor
            - punct_segmentor
            - fallback_segmentor
          translators:
            - punct_translator
            - script_translator
        speller:
          alphabet: zyxwvutsrqponmlkjihgfedcba
          delimiter: " '"
        translator:
          dictionary: mini_pinyin
          prism: mini_pinyin
        punctuator:
          half_shape:
            ",": "，"
            ".": "。"
        key_binder:
          import_preset: default
        """
        let dictYaml = """
        ---
        name: mini_pinyin
        version: "1.0"
        sort: by_weight
        ...
        啊\ta\t1000
        你好\tni hao\t9000
        """

        try makeZip(at: zipURL, entries: [
            ("my-rime-pack-main/default.yaml", Data(defaultYaml.utf8)),
            ("my-rime-pack-main/mini_pinyin.schema.yaml", Data(schemaYaml.utf8)),
            ("my-rime-pack-main/mini_pinyin.dict.yaml", Data(dictYaml.utf8)),
        ])

        let summary = try RimePackImporter.importPack(from: zipURL, displayName: nil, into: store)
        XCTAssertEqual(summary.schemaId, "mini_pinyin")

        let packDir = store.packDirectory(id: summary.id)
        let builtDefault = try String(contentsOf: packDir.appendingPathComponent("default.yaml"), encoding: .utf8)
        // Verify comma/period paging bindings were neutralized by injected default.custom.yaml.
        XCTAssertFalse(
            builtDefault.contains("accept: comma") && builtDefault.contains("send: Page_Up"),
            "Expected comma Page_Up binding to be removed from compiled default.yaml:\n\(builtDefault)"
        )

        let userDir = try makeTempDir(prefix: "freekey-importer-zip-user")
        defer { try? FileManager.default.removeItem(at: userDir) }
        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: packDir,
                userDataDir: userDir,
                schemaId: summary.schemaId,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()
        for ch in "nihao" {
            _ = engine.processKey(.ascii(ch))
        }
        let commaOut = engine.processKey(.ascii(","))
        XCTAssertEqual(commaOut.committedText, "你好，", "Expected comma to commit Chinese comma instead of paging")
    }

    func testImportZipWithPathTraversalOrSymlinkFailsWithoutPollutingStore() throws {
        let root = try makeTempDir(prefix: "freekey-importer-traversal")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = RimePackStore(rootDirectory: root.appendingPathComponent("store", isDirectory: true))

        // 1. Path traversal entry
        let traversalZip = root.appendingPathComponent("traversal.zip")
        try makeZip(at: traversalZip, entries: [
            ("../evil.yaml", Data("evil".utf8)),
        ])
        XCTAssertThrowsError(try RimePackImporter.importPack(from: traversalZip, displayName: "Evil", into: store)) { error in
            XCTAssertEqual(error as? RimePackImportError, .pathTraversalDetected)
        }
        XCTAssertTrue(store.loadIndex().packs.isEmpty)

        // 2. Symlink entry
        let symlinkZip = root.appendingPathComponent("symlink.zip")
        do {
            let archive = try Archive(url: symlinkZip, accessMode: .create)
            let target = Data("/etc/passwd".utf8)
            try archive.addEntry(
                with: "link.yaml",
                type: .symlink,
                uncompressedSize: Int64(target.count),
                compressionMethod: .none,
                provider: { pos, size in
                    target.subdata(in: Int(pos)..<min(Int(pos) + size, target.count))
                }
            )
        }
        XCTAssertThrowsError(try RimePackImporter.importPack(from: symlinkZip, displayName: "Symlink", into: store)) { error in
            XCTAssertEqual(error as? RimePackImportError, .pathTraversalDetected)
        }
        XCTAssertTrue(store.loadIndex().packs.isEmpty)
    }

    func testImportZipBombExceeding30MBThrowsArchiveTooLarge() throws {
        let root = try makeTempDir(prefix: "freekey-importer-bomb")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = RimePackStore(rootDirectory: root.appendingPathComponent("store", isDirectory: true))
        let bombZip = root.appendingPathComponent("bomb.zip")
        let hugeData = Data(repeating: 0x41, count: 31 * 1024 * 1024)
        try makeZip(at: bombZip, entries: [
            ("huge.dict.yaml", hugeData),
        ])

        XCTAssertThrowsError(try RimePackImporter.importPack(from: bombZip, displayName: "Bomb", into: store)) { error in
            XCTAssertEqual(error as? RimePackImportError, .archiveTooLarge)
        }
        XCTAssertTrue(store.loadIndex().packs.isEmpty)
    }

    func testImportBadSchemaProducingNoCandidatesRollsBackCleanly() throws {
        let root = try makeTempDir(prefix: "freekey-importer-bad")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = RimePackStore(rootDirectory: root.appendingPathComponent("store", isDirectory: true))
        let badZip = root.appendingPathComponent("bad_schema.zip")

        // Schema referencing a nonexistent dictionary produces no candidates on 'a' probe.
        let badSchema = """
        schema:
          schema_id: broken_schema
          name: Broken
          version: "1.0"
        engine:
          processors:
            - speller
          segmentors:
            - abc_segmentor
          translators:
            - script_translator
        speller:
          alphabet: zyxwvutsrqponmlkjihgfedcba
        translator:
          dictionary: nonexistent_dict_xyz
        """
        try makeZip(at: badZip, entries: [
            ("broken_schema.schema.yaml", Data(badSchema.utf8)),
        ])

        XCTAssertThrowsError(try RimePackImporter.importPack(from: badZip, displayName: "Broken", into: store)) { error in
            guard let importErr = error as? RimePackImportError else {
                XCTFail("Expected RimePackImportError, got \(error)")
                return
            }
            switch importErr {
            case .probeProducedNoCandidates, .compileFailed:
                break
            default:
                XCTFail("Expected probeProducedNoCandidates or compileFailed, got \(importErr)")
            }
        }
        XCTAssertTrue(store.loadIndex().packs.isEmpty)
    }

    func testImportZipWithDuplicateSchemaIdAndTrailingCustomizationPatchSucceedsSafely() async throws {
        let root = try makeTempDir(prefix: "freekey-importer-dup-custom")
        defer { try? FileManager.default.removeItem(at: root) }

        let store = RimePackStore(rootDirectory: root.appendingPathComponent("store", isDirectory: true))
        let zipURL = root.appendingPathComponent("dup_and_custom.zip")

        let defaultYaml = """
        config_version: "1.0"
        schema_list:
          - schema: mini_dup
        menu:
          page_size: 9
        key_binder:
          bindings:
            - { when: paging, accept: comma, send: Page_Up }
            - { when: has_menu, accept: period, send: Page_Down }
        """
        // Trailing customization block after patch: plus an existing key_binder/bindings override.
        let defaultCustomYaml = """
        patch:
          "menu/page_size": 5
          "key_binder/bindings":
            - { when: paging, accept: comma, send: Page_Up }
            - { when: has_menu, accept: period, send: Page_Down }
        customization:
          distribution_code_name: Squirrel
          distribution_version: "1.0"
        """
        let schemaYaml = """
        schema:
          schema_id: mini_dup
          name: Mini Dup
          version: "1.0"
        engine:
          processors:
            - ascii_composer
            - key_binder
            - speller
            - punctuator
            - selector
            - navigator
            - express_editor
          segmentors:
            - ascii_segmentor
            - abc_segmentor
            - punct_segmentor
            - fallback_segmentor
          translators:
            - punct_translator
            - script_translator
        speller:
          alphabet: zyxwvutsrqponmlkjihgfedcba
          delimiter: " '"
        translator:
          dictionary: mini_dup
          prism: mini_dup
        punctuator:
          half_shape:
            ",": "，"
            ".": "。"
        key_binder:
          import_preset: default
        """
        let dictYaml = """
        ---
        name: mini_dup
        version: "1.0"
        sort: by_weight
        ...
        啊\ta\t1000
        你好\tni hao\t9000
        """

        // Two schema files declaring the exact same schema_id must NOT crash Dictionary(uniqueKeysWithValues:).
        try makeZip(at: zipURL, entries: [
            ("default.yaml", Data(defaultYaml.utf8)),
            ("default.custom.yaml", Data(defaultCustomYaml.utf8)),
            ("mini_dup.schema.yaml", Data(schemaYaml.utf8)),
            ("mini_dup_backup.schema.yaml", Data(schemaYaml.utf8)),
            ("mini_dup.dict.yaml", Data(dictYaml.utf8)),
        ])

        let summary = try RimePackImporter.importPack(from: zipURL, displayName: "重复Schema测试", into: store)
        XCTAssertEqual(summary.schemaId, "mini_dup")

        let packDir = store.packDirectory(id: summary.id)
        let builtDefault = try String(contentsOf: packDir.appendingPathComponent("default.yaml"), encoding: .utf8)
        XCTAssertFalse(
            builtDefault.contains("accept: comma") && builtDefault.contains("send: Page_Up"),
            "Expected comma Page_Up binding to be neutralized even with trailing customization block:\n\(builtDefault)"
        )
    }
}
