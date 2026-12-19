import Foundation
import Testing
@testable import KeyboardCore

@Test func aiSettingsStoreRoundTripsWithoutStoringSecrets() throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-v17-ai-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = AISettingsStore(rootDirectory: dir)
    let config = AISettingsConfig(
        provider: .gemini,
        endpointURL: "https://example.invalid/v1/generateContent",
        modelName: "gemini-2.0-flash",
        targetLanguage: .ja,
        customPrompts: AIPromptPreset.defaultPresets,
        maxContextCharacters: 999 // should clamp to 600
    )
    try store.save(config)
    let loaded = store.load()
    #expect(loaded.provider == .gemini)
    #expect(loaded.targetLanguage == .ja)
    #expect(loaded.maxContextCharacters == 600)
    #expect(loaded.resolvedBYOKEndpointURL()?.scheme == "https")

    let rawJSON = try String(contentsOf: store.fileURL, encoding: .utf8)
    #expect(!rawJSON.contains("apiKey"))
}

@Test func cellDictParserParsesMixedFormatsDeduplicatesAndMergesWithBaseDict() {
    let raw = """
    # 医疗细胞词库
    ---
    name: medical_cell
    version: "1.0"
    ...
    心肌梗死\txin ji geng si\t500
    心肌梗死\txin ji geng si\t900
    阿司匹林 a si pi lin
    核磁共振
    invalid_yaml_key: value
    """

    let parsed = CellDictParser.parse(raw)
    #expect(parsed.count == 3)
    #expect(parsed[0] == CellDictEntry(word: "心肌梗死", code: "xin ji geng si", weight: 900))
    #expect(parsed[1] == CellDictEntry(word: "阿司匹林", code: "a si pi lin", weight: CellDictParser.defaultWeight))
    #expect(parsed[2].word == "核磁共振")
    #expect(!parsed[2].code.isEmpty)

    let baseDict = """
    ---
    name: base
    ...
    你好\tni hao\t1000
    心肌梗死\txin ji geng si\t10
    """
    let merged = CellDictParser.renderMergedRimeDictYAML(
        dictName: "merged_med",
        cellEntries: parsed,
        baseDictYAML: baseDict
    )
    #expect(merged.contains("name: merged_med"))
    #expect(merged.contains("心肌梗死\txin ji geng si\t900"))
    #expect(!merged.contains("心肌梗死\txin ji geng si\t10\n"))
    #expect(merged.contains("你好\tni hao\t1000"))
}

@Test func v17ActionsAndToolbarItemsRoundTripThroughShareCodec() throws {
    var preset = StarterTemplates.standard26Key()
    preset.canvas.toolbarItems = ToolbarItemSpec.mergedWithAllKinds(preset.canvas.toolbarItems).map { item in
        var copy = item
        if copy.kind == .translation || copy.kind == .aiAssist {
            copy.isEnabled = true
        }
        return copy
    }
    preset.layers[.main]?.keys[0].longPressAction = .openTranslationPanel
    preset.layers[.main]?.keys[1].longPressAction = .openAIAssistPanel

    let code = try PresetShareCodec.encode(preset)
    let restored = try PresetShareCodec.decode(code)
    #expect(restored.canvas.toolbarItems.first(where: { $0.kind == .translation })?.isEnabled == true)
    #expect(restored.canvas.toolbarItems.first(where: { $0.kind == .aiAssist })?.isEnabled == true)
    #expect(restored.layers[.main]?.keys[0].longPressAction == .openTranslationPanel)
    #expect(restored.layers[.main]?.keys[1].longPressAction == .openAIAssistPanel)
}
