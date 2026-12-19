import Foundation
import Testing
@testable import KeyboardCore

@Test func testTemplateExpanderExpandsDateTimeWeekdayAndClipboardSafely() {
    var comps = DateComponents()
    comps.calendar = Calendar(identifier: .gregorian)
    comps.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
    comps.year = 2026
    comps.month = 12
    comps.day = 19 // Saturday (星期六)
    comps.hour = 16
    comps.minute = 5
    let fixedDate = comps.date!
    let tz = TimeZone(secondsFromGMT: 8 * 3600)!

    let expanded = TemplateExpander.expand(
        "日期:{{date}} 时间:{{time}} 完整:{{datetime}} 星期:{{weekday}} 剪贴板:{{clipboard}}",
        now: fixedDate,
        timeZone: tz,
        clipboardText: "HelloWorld"
    )
    #expect(expanded.text == "日期:2026-12-19 时间:16:05 完整:2026-12-19 16:05 星期:星期六 剪贴板:HelloWorld")
    #expect(expanded.missingClipboard == false)

    // Missing clipboard permission/text degrades gracefully and flags missingClipboard.
    let noClip = TemplateExpander.expand("回复：{{clipboard}} ({{date}})", now: fixedDate, timeZone: tz, clipboardText: nil)
    #expect(noClip.text == "回复： (2026-12-19)")
    #expect(noClip.missingClipboard == true)

    // Plain text without tokens returns untouched.
    let plain = TemplateExpander.expand("普通常用语", now: fixedDate, timeZone: tz, clipboardText: nil)
    #expect(plain.text == "普通常用语")
    #expect(plain.missingClipboard == false)
}

@Test func testInlineCalculatorEvaluatesArithmeticAndRejectsInvalidOrUnsafeInput() {
    #expect(InlineCalculator.evaluate("128*15") == "1920")
    #expect(InlineCalculator.evaluate("(12+8)/4") == "5")
    #expect(InlineCalculator.evaluate("10÷4") == "2.5")
    #expect(InlineCalculator.evaluate("3×(2+4)-5") == "13")
    #expect(InlineCalculator.evaluate("-3+10") == "7")
    #expect(InlineCalculator.evaluate("1/3") == "0.333333")
    // Division by zero, empty, non-math, unmatched parens, and excessive nesting return nil.
    #expect(InlineCalculator.evaluate("10/0") == nil)
    #expect(InlineCalculator.evaluate("") == nil)
    #expect(InlineCalculator.evaluate("abc") == nil)
    #expect(InlineCalculator.evaluate("(1+2") == nil)
    #expect(InlineCalculator.evaluate(String(repeating: "(", count: 20) + "1" + String(repeating: ")", count: 20)) == nil)
}

@Test func testPunctuationPairerReturnsMatchingClosingSymbols() {
    #expect(PunctuationPairer.closingPair(for: "(") == ")")
    #expect(PunctuationPairer.closingPair(for: "[") == "]")
    #expect(PunctuationPairer.closingPair(for: "{") == "}")
    #expect(PunctuationPairer.closingPair(for: "\"") == "\"")
    #expect(PunctuationPairer.closingPair(for: "（") == "）")
    #expect(PunctuationPairer.closingPair(for: "【") == "】")
    #expect(PunctuationPairer.closingPair(for: "「") == "」")
    #expect(PunctuationPairer.closingPair(for: "《") == "》")
    #expect(PunctuationPairer.closingPair(for: "“") == "”")
    #expect(PunctuationPairer.closingPair(for: "a") == nil)
    #expect(PunctuationPairer.closingPair(for: "，") == nil)
}

@Test func testSmartBackspaceEngineRespectsWordPunctuationAnd12CharCap() {
    let english = SmartBackspaceEngine.wordDeletion(before: "hello world")
    #expect(english.deleteCount == 5)
    #expect(english.deletedText == "world")

    let englishTrailingSpaces = SmartBackspaceEngine.wordDeletion(before: "hello world  ")
    #expect(englishTrailingSpaces.deleteCount == 7)
    #expect(englishTrailingSpaces.deletedText == "world  ")

    let chineseClause = SmartBackspaceEngine.wordDeletion(before: "你好，今天天气真好")
    #expect(chineseClause.deleteCount == 6)
    #expect(chineseClause.deletedText == "今天天气真好")

    // Long unpunctuated Chinese text is capped at 12 characters so a swipe never wipes a paragraph.
    let longText = "这是一段非常非常长而且完全没有任何标点符号的连续中文句子"
    let capped = SmartBackspaceEngine.wordDeletion(before: longText)
    #expect(capped.deleteCount == 12)
    #expect(capped.deletedText == String(longText.suffix(12)))

    let empty = SmartBackspaceEngine.wordDeletion(before: "")
    #expect(empty.deleteCount == 0)
    #expect(empty.deletedText == "")
}

@Test func testEmojiCatalogMatchesPinyinAndProvidesCategoriesAndKaomoji() {
    let happy = EmojiCatalog.matchingEmojis(forPinyin: "kaixin", limit: 2)
    #expect(!happy.isEmpty)
    #expect(happy.count <= 2)

    let laugh = EmojiCatalog.matchingEmojis(forPinyin: "xiao", limit: 2)
    #expect(!laugh.isEmpty)

    let heart = EmojiCatalog.matchingEmojis(forPinyin: "xin", limit: 2)
    #expect(!heart.isEmpty)

    #expect(EmojiCatalog.allEmojis.count >= 150)
    #expect(EmojiCatalog.kaomojis.count >= 40)
    #expect(EmojiCatalog.symbols.count >= 30)
}

@Test func testCustomPhraseStoreSeedsAndPersistsCRUD() throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-customphrase-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = CustomPhraseStore(rootDirectory: dir)
    let seeded = try store.seedStarterItemsIfEmpty()
    #expect(seeded.count == 3)
    #expect(seeded.contains { $0.code == "rq" && $0.text.contains("{{date}}") })

    let added = CustomPhrase(code: "  GH ", text: "https://github.com/freekey", priority: 200)
    try store.upsert(added)
    let afterAdd = store.loadAll()
    #expect(afterAdd.count == 4)
    #expect(afterAdd.first { $0.id == added.id }?.code == "gh")

    try store.delete(id: added.id)
    #expect(store.loadAll().count == 3)
}

@Test func testRimePackStoreBackwardCompatAndMultimodalQuickSlots() throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-v12-slots-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = RimePackStore(rootDirectory: dir)
    // Simulate a legacy v1.1 rime_index.json without activeBuiltinSchemaId / quickSlots.
    try FileManager.default.createDirectory(at: store.rimeCustomDirectory, withIntermediateDirectories: true)
    let legacyJSON = """
    {"activePackId":null,"packs":[],"version":2}
    """
    try Data(legacyJSON.utf8).write(to: store.indexFileURL)

    let decoded = store.loadIndex()
    #expect(decoded.version == 2)
    #expect(decoded.activeBuiltinSchemaId == BuiltinRimeSchema.pinyin.rawValue)
    #expect(decoded.quickSlots.count == 3)

    let updated = try store.setActiveBuiltinSchema(BuiltinRimeSchema.xiaohe.rawValue)
    #expect(updated.activePackId == nil)
    #expect(updated.activeBuiltinSchemaId == BuiltinRimeSchema.xiaohe.rawValue)
    #expect(updated.version == 3)

    let customSlots: [RimeSchemaSlot] = [
        .builtin(schemaId: BuiltinRimeSchema.ziranma.rawValue, name: BuiltinRimeSchema.ziranma.displayName),
        .builtin(schemaId: BuiltinRimeSchema.t9.rawValue, name: BuiltinRimeSchema.t9.displayName),
    ]
    let withSlots = try store.setQuickSlots(customSlots)
    #expect(withSlots.quickSlots == customSlots)
    #expect(store.loadIndex().quickSlots == customSlots)
}

@Test func testV12CanvasConfigBackwardCompatAndT9Template() throws {
    let preset = StarterTemplates.t9NineKey()
    #expect(preset.canvas.defaultSchemaId == BuiltinRimeSchema.t9.rawValue)
    #expect(preset.sanitized() == preset)
    let mainKeys = try #require(preset.layers[.main]?.keys)
    for digit in ["2", "3", "4", "5", "6", "7", "8", "9"] {
        #expect(mainKeys.contains { $0.primaryAction == .character(digit) })
    }

    // Legacy v1.1 CanvasConfig JSON lacking v1.2 keys decodes cleanly with defaults.
    let v11Preset = StarterTemplates.standard26Key()
    let data = try JSONEncoder().encode(v11Preset)
    var rawDict = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    if var canvas = rawDict["canvas"] as? [String: Any] {
        canvas.removeValue(forKey: "autoPairPunctuation")
        canvas.removeValue(forKey: "enableEmojiCandidates")
        canvas.removeValue(forKey: "defaultSchemaId")
        rawDict["canvas"] = canvas
    }
    let strippedData = try JSONSerialization.data(withJSONObject: rawDict)
    let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: strippedData)
    #expect(decoded.canvas.autoPairPunctuation == true)
    #expect(decoded.canvas.enableEmojiCandidates == true)
    #expect(decoded.canvas.defaultSchemaId == nil)
    #expect(ToolbarItemSpec.mergedWithAllKinds(decoded.canvas.toolbarItems).count == ToolbarItemKind.allCases.count)
}
