import Foundation
import Testing
import ZIPFoundation
@testable import KeyboardCore

@Test
func testPresetShareCodecRoundTripStripsHeavyAssetsAndAssignsNewID() throws {
    var preset = StarterTemplates.standard26Key()
    let originalID = preset.id
    preset.skin.light.background = .image(assetName: "bg_light.jpg", contentMode: .fill, blurRadius: 8, dimOpacity: 0.25)
    preset.skin.dark.keyStyle.textureAssetName = "tex_dark.png"
    if var firstKey = preset.layers[.main]?.keys.first {
        firstKey.styleOverride = KeyStyleOverride(fillColor: "#112233", textureAssetName: "key_tex.png")
        preset.layers[.main]?.keys[0] = firstKey
    }

    let code = try PresetShareCodec.encode(preset)
    #expect(code.hasPrefix(PresetShareCodec.prefix))
    #expect(code.utf8.count < PresetShareCodec.maxRecommendedQRBytes)

    let decoded = try PresetShareCodec.decode(code)
    #expect(decoded.id != originalID)
    #expect(decoded.name == preset.name)
    #expect(decoded.layers[.main]?.keys.count == preset.layers[.main]?.keys.count)

    if case .solid = decoded.skin.light.background {
        // Expected: image background stripped to solid fallback.
    } else {
        Issue.record("Expected light background to be stripped to .solid")
    }
    #expect(decoded.skin.dark.keyStyle.textureAssetName == nil)
    #expect(decoded.layers[.main]?.keys.first?.styleOverride?.textureAssetName == nil)
    #expect(decoded.layers[.main]?.keys.first?.styleOverride?.fillColor == "#112233")
}

@Test
func testPresetShareCodecRejectsZipBombAndInvalidInputs() throws {
    // 300 KB of highly compressible zeros compresses to a tiny zlib payload (~300 bytes),
    // which must be rejected during streaming decompression before exceeding 256 KB.
    let bombRaw = Data(repeating: 0x41, count: 300 * 1024)
    let bombCompressed = try PresetShareCodec.zlibCompress(bombRaw)
    let bombCode = PresetShareCodec.prefix + bombCompressed.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")

    #expect(throws: ShareCodeError.payloadTooLarge) {
        _ = try PresetShareCodec.decode(bombCode)
    }

    #expect(throws: ShareCodeError.invalidPrefix) {
        _ = try PresetShareCodec.decode("BAD:abc123")
    }

    #expect(throws: ShareCodeError.invalidBase64) {
        _ = try PresetShareCodec.decode("FK1:a")
    }
}

@Test
func testMacroExecutorLazyClipboardAndStepSanitization() {
    var clipboardReads = 0
    let planWithClipboard = MacroExecutor.buildPlan(
        steps: [
            .insertText("[]("),
            .insertText("{{clipboard}})"),
            .insertText("{{clipboard}}"),
            .moveCursor(-3),
        ],
        clipboardTextProvider: {
            clipboardReads += 1
            return "https://freekey.app"
        }
    )
    #expect(clipboardReads == 1)
    #expect(planWithClipboard.missingClipboardForTemplate == false)
    #expect(planWithClipboard.operations == [
        .insertText("[]("),
        .insertText("https://freekey.app)"),
        .insertText("https://freekey.app"),
        .moveCursor(-3),
    ])

    // Macro without {{clipboard}} must NEVER invoke clipboardTextProvider.
    var silentReads = 0
    let planWithoutClipboard = MacroExecutor.buildPlan(
        steps: [.insertText("hello {{date}}"), .enter],
        now: Date(timeIntervalSince1970: 1_700_000_000),
        clipboardTextProvider: {
            silentReads += 1
            return "SECRET"
        }
    )
    #expect(silentReads == 0)
    #expect(planWithoutClipboard.operations.count == 2)
    #expect(planWithoutClipboard.operations.last == .insertText("\n"))

    // Sanitization: 25 steps -> capped at 16; moveCursor(999) -> 200; deleteBackward(99) -> 50.
    var rawSteps: [MacroStep] = [.moveCursor(999), .deleteBackward(99), .moveCursor(0)]
    for i in 0..<25 {
        rawSteps.append(.insertText("s\(i)"))
    }
    let sanitized = MacroStep.sanitizedSteps(rawSteps)
    #expect(sanitized.count == MacroStep.maxStepCount)
    #expect(sanitized[0] == .moveCursor(MacroStep.maxCursorOffset))
    #expect(sanitized[1] == .deleteBackward(MacroStep.maxDeleteCount))
}

@Test
func testFullBackupExportMergeReplaceAndFailureIsolation() throws {
    let fm = FileManager.default
    let sourceRoot = fm.temporaryDirectory.appendingPathComponent("fk-backup-src-\(UUID().uuidString)", isDirectory: true)
    let targetRoot = fm.temporaryDirectory.appendingPathComponent("fk-backup-dst-\(UUID().uuidString)", isDirectory: true)
    let backupURL = fm.temporaryDirectory.appendingPathComponent("fk-test-\(UUID().uuidString).freekeybackup", isDirectory: false)
    let badBackupURL = fm.temporaryDirectory.appendingPathComponent("fk-bad-\(UUID().uuidString).freekeybackup", isDirectory: false)
    defer {
        try? fm.removeItem(at: sourceRoot)
        try? fm.removeItem(at: targetRoot)
        try? fm.removeItem(at: backupURL)
        try? fm.removeItem(at: badBackupURL)
    }

    let presetStore = PresetLibraryStore(rootDirectory: sourceRoot)
    var p1 = StarterTemplates.standard26Key()
    p1.name = "主力 26 键"
    p1.skin.light.keyStyle.textureAssetName = "key_tex.png"
    var p2 = StarterTemplates.oneHandedRight()
    p2.name = "单手方案"
    try presetStore.savePreset(p1, assets: ["key_tex.png": Data([0x89, 0x50, 0x4E, 0x47])])
    try presetStore.savePreset(p2)
    _ = try presetStore.applyPreset(id: p1.id)

    let snippetStore = SnippetStore(rootDirectory: sourceRoot)
    try snippetStore.saveAll([
        SnippetItem(title: "邮箱", content: "me@freekey.dev"),
        SnippetItem(title: "地址", content: "Wuhan"),
    ])

    let phraseStore = CustomPhraseStore(rootDirectory: sourceRoot)
    try phraseStore.saveAll([
        CustomPhrase(code: "fk", text: "FreeKey"),
        CustomPhrase(code: "hi", text: "你好"),
    ])

    let rimeStore = RimePackStore(rootDirectory: sourceRoot)
    let mockPackStaging = sourceRoot.appendingPathComponent("tmp_pack", isDirectory: true)
    try fm.createDirectory(at: mockPackStaging, withIntermediateDirectories: true)
    try Data("schema_list: []\n".utf8).write(to: mockPackStaging.appendingPathComponent("default.yaml"))
    let packSummary = RimePackSummary(name: "测试词库", schemaId: "test_schema", compiledSizeBytes: 16)
    _ = try rimeStore.registerCompiledPack(packSummary, stagingDirectory: mockPackStaging)
    try fm.removeItem(at: mockPackStaging)

    // Seed private decoy files that MUST NEVER be exported.
    let heatmapStore = TouchHeatmapStore(rootDirectory: sourceRoot)
    try heatmapStore.recordBatch(presetId: p1.id, samples: [(keyId: UUID(), layerId: .main, dx: 0.1, dy: 0.1)])
    try Data("{\"entries\":[]}".utf8).write(to: sourceRoot.appendingPathComponent("clipboard_history.json"))

    let manifest = try FullBackupCodec.exportBackup(
        rootDirectory: sourceRoot,
        includeRimePacks: true,
        appVersion: "1.4.0",
        to: backupURL
    )
    #expect(manifest.presetCount == 2)
    #expect(manifest.snippetCount == 2)
    #expect(manifest.customPhraseCount == 2)
    #expect(manifest.rimePackCount == 1)

    let inspected = try FullBackupCodec.inspectBackup(at: backupURL)
    #expect(inspected == manifest)

    // Verify archive has ZERO heatmap or clipboard_history entries.
    let archive = try Archive(url: backupURL, accessMode: .read)
    for entry in archive {
        #expect(!entry.path.contains("heatmap"))
        #expect(!entry.path.contains("clipboard_history"))
    }

    // Seed target with colliding preset ID (modified name) + 1 existing snippet.
    let targetPresetStore = PresetLibraryStore(rootDirectory: targetRoot)
    var localP1 = p1
    localP1.name = "本地已修改 26 键"
    try targetPresetStore.savePreset(localP1)
    let targetSnippetStore = SnippetStore(rootDirectory: targetRoot)
    try targetSnippetStore.saveAll([SnippetItem(title: "邮箱", content: "me@freekey.dev")])

    // Merge mode: preserves localP1 untouched, imports restored copy with new ID + "（恢复）", deduplicates snippet.
    let mergeSummary = try FullBackupCodec.restoreBackup(from: backupURL, to: targetRoot, mode: .merge)
    #expect(mergeSummary.importedPresets == 2)
    #expect(mergeSummary.importedSnippets == 1)
    #expect(mergeSummary.importedCustomPhrases == 2)
    #expect(mergeSummary.importedRimePacks == 1)
    #expect(targetPresetStore.loadPreset(id: localP1.id)?.name == "本地已修改 26 键")
    let mergedEntries = targetPresetStore.loadIndex()?.entries ?? []
    #expect(mergedEntries.count == 3)
    #expect(mergedEntries.contains { $0.name.hasSuffix("（恢复）") })

    // ReplaceAll mode: exact match with source workspace.
    let replaceSummary = try FullBackupCodec.restoreBackup(from: backupURL, to: targetRoot, mode: .replaceAll)
    #expect(replaceSummary.importedPresets == 2)
    #expect(targetPresetStore.loadIndex()?.entries.count == 2)
    #expect(targetPresetStore.loadPreset(id: p1.id)?.name == "主力 26 键")

    // Failure isolation: path-traversal / corrupt archive throws AND leaves targetRoot 100% untouched.
    let badArchive = try Archive(url: badBackupURL, accessMode: .create)
    try badArchive.addEntry(with: "../evil.txt", type: .file, uncompressedSize: Int64(4), compressionMethod: .none) { _, _ in
        Data("evil".utf8)
    }
    #expect(throws: FullBackupError.pathTraversalDetected) {
        _ = try FullBackupCodec.restoreBackup(from: badBackupURL, to: targetRoot, mode: .replaceAll)
    }
    #expect(targetPresetStore.loadIndex()?.entries.count == 2)
    #expect(targetPresetStore.loadPreset(id: p1.id)?.name == "主力 26 键")
}

@Test
func testShareCodeHandlesDuplicateToolbarItemsAndLegacyBranchStripsAssets() throws {
    // 1. Legacy preset payload with image background + texture must still be stripped on decode.
    var preset = StarterTemplates.standard26Key()
    preset.skin.light.background = .image(assetName: "../escape.jpg", contentMode: .fill, blurRadius: 4, dimOpacity: 0.2)
    preset.skin.light.keyStyle.textureAssetName = "tex.png"
    struct LegacyWrapper: Encodable {
        let version: Int = 1
        let preset: KeyboardPreset
    }
    let legacyJSON = try JSONEncoder().encode(LegacyWrapper(preset: preset))
    let legacyCompressed = try PresetShareCodec.zlibCompress(legacyJSON)
    let legacyCode = PresetShareCodec.prefix + legacyCompressed.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    let decodedLegacy = try PresetShareCodec.decode(legacyCode)
    if case .image = decodedLegacy.skin.light.background {
        Issue.record("Legacy share payload must strip background image assets")
    }
    #expect(decodedLegacy.skin.light.keyStyle.textureAssetName == nil)

    // 2. Duplicate toolbar entries in compact share code must NOT crash Dictionary(uniqueKeysWithValues:).
    let encoded = try PresetShareCodec.encode(StarterTemplates.standard26Key())
    let b64 = String(encoded.dropFirst(PresetShareCodec.prefix.count))
    var stdB64 = b64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    let rem = stdB64.count % 4
    if rem > 0 { stdB64.append(String(repeating: "=", count: 4 - rem)) }
    let compressed = try #require(Data(base64Encoded: stdB64))
    let rawJSON = try PresetShareCodec.zlibDecompressStreaming(compressed, maxBytes: PresetShareCodec.maxDecompressedBytes)
    var jsonStr = try #require(String(data: rawJSON, encoding: .utf8))
    jsonStr = jsonStr.replacingOccurrences(of: "\"emoji\"", with: "\"emoji\",\"emoji\"")
    let craftedCompressed = try PresetShareCodec.zlibCompress(Data(jsonStr.utf8))
    let craftedCode = PresetShareCodec.prefix + craftedCompressed.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
    let decodedCrafted = try PresetShareCodec.decode(craftedCode)
    #expect(decodedCrafted.canvas.toolbarItems.count == ToolbarItemSpec.defaultItems.count)
}
