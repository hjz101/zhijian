import Foundation
import Testing
@testable import KeyboardCore

// MARK: - F07: 14键 / 18键 / 五笔 / 五笔画 模板

@Test func v16TemplatesHaveUniqueNonOverlappingFramesAndValidActions() {
    let v16Templates = [
        StarterTemplates.compact14Key(),
        StarterTemplates.compact18Key(),
        StarterTemplates.wubi86Reference(),
        StarterTemplates.stroke5Key(),
    ]

    for template in v16Templates {
        #expect(template.schemaVersion == 1)
        #expect(template.sanitized() == template)
        let mainKeys = template.layers[.main]!.keys
        #expect(mainKeys.count >= 16)

        // Verify zero pairwise overlap on main layer.
        for i in 0..<mainKeys.count {
            for j in (i + 1)..<mainKeys.count {
                let a = mainKeys[i].frame
                let b = mainKeys[j].frame
                let overlapX = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
                let overlapY = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
                #expect(overlapX <= 0.0001 || overlapY <= 0.0001)
            }
        }
    }

    // Wubi 86 root mnemonics present on letter keys.
    let wubiG = StarterTemplates.wubi86Reference().layers[.main]!.keys.first {
        $0.primaryAction == .character("g")
    }
    #expect(wubiG?.swipeUpLabel == "王")
}

// MARK: - F08: KeyNeighborMap 几何邻键容错

@Test func keyNeighborMapFindsNearestLettersOnStandardAndCustomLayouts() {
    let keys = StarterTemplates.standard26Key().layers[.main]!.keys
    let map = KeyNeighborMap(keys: keys, maxNeighbors: 4)

    let fNeighbors = map.neighbors(for: "f").map(\.letter)
    #expect(fNeighbors.count == 4)
    #expect(fNeighbors.contains("d"))
    #expect(fNeighbors.contains("g"))

    // Accurate center tap (offset <= 0.35) returns empty -> zero overhead.
    #expect(map.directionalNeighbors(for: "f", offsetRatioX: 0.1, offsetRatioY: 0.05).isEmpty)

    // Off-center right tap on 'f' prioritizes 'g' first.
    let rightAlternatives = map.directionalNeighbors(for: "f", offsetRatioX: 0.45, offsetRatioY: 0.0)
    #expect(rightAlternatives.first == "g")

    // Off-center left tap on 'f' prioritizes 'd' first.
    let leftAlternatives = map.directionalNeighbors(for: "f", offsetRatioX: -0.45, offsetRatioY: 0.0)
    #expect(leftAlternatives.first == "d")
}

@Test func keyNeighborMapWorksOnArbitraryFreeCanvasLayout() {
    let customKeys = [
        CanvasKeySpec(frame: NormalizedRect(x: 0.1, y: 0.2, width: 0.1, height: 0.15), label: "A", primaryAction: .character("a")),
        CanvasKeySpec(frame: NormalizedRect(x: 0.22, y: 0.2, width: 0.1, height: 0.15), label: "Z", primaryAction: .character("z")),
        CanvasKeySpec(frame: NormalizedRect(x: 0.7, y: 0.7, width: 0.1, height: 0.15), label: "Q", primaryAction: .character("q")),
    ]
    let map = KeyNeighborMap(keys: customKeys, maxNeighbors: 2)
    #expect(map.neighbors(for: "a").first?.letter == "z")
    #expect(map.directionalNeighbors(for: "a", offsetRatioX: 0.42, offsetRatioY: 0.0).first == "z")
}

// MARK: - F09: TextEditNavigator 快捷编辑计算

@Test func textEditNavigatorComputesSentenceStartEndAndLineDelete() {
    let before = "第一句。\n这是第二句，正在输入"
    let startOffset = TextEditNavigator.offsetToLineOrSentenceStart(before: before)
    #expect(startOffset == -"这是第二句，正在输入".count)

    let deleteCount = TextEditNavigator.deleteCurrentLineCount(before: before)
    #expect(deleteCount == "这是第二句，正在输入".count)
    #expect(TextEditNavigator.extractDeletedText(before: before, deleteCount: deleteCount) == "这是第二句，正在输入")

    let after = "剩下内容。下一句"
    let endOffset = TextEditNavigator.offsetToLineOrSentenceEnd(after: after)
    #expect(endOffset == "剩下内容。".count)

    // Empty / nil boundaries are safe.
    #expect(TextEditNavigator.offsetToLineOrSentenceStart(before: nil) == 0)
    #expect(TextEditNavigator.offsetToLineOrSentenceEnd(after: "") == 0)
    #expect(TextEditNavigator.deleteCurrentLineCount(before: "abc\n") == 0)
}

// MARK: - F09 & F10: Models & PresetShareCodec Round-Trip

@Test func v16ActionsToolbarAndCanvasConfigRoundTripThroughShareCodec() throws {
    var preset = StarterTemplates.standard26Key()
    preset.canvas.geometricErrorCorrectionEnabled = true
    preset.canvas.toolbarItems = ToolbarItemSpec.defaultItems.map { item in
        var copy = item
        if item.kind == .textEdit || item.kind == .floatingMode {
            copy.isEnabled = true
        }
        return copy
    }
    preset.layers[.main]?.keys[0].longPressAction = .openTextEditPanel
    preset.layers[.main]?.keys[1].longPressAction = .toggleFloatingMode

    let code = try PresetShareCodec.encode(preset)
    let decoded = try PresetShareCodec.decode(code)

    #expect(decoded.canvas.geometricErrorCorrectionEnabled == true)
    #expect(decoded.canvas.toolbarItems.first(where: { $0.kind == .textEdit })?.isEnabled == true)
    #expect(decoded.canvas.toolbarItems.first(where: { $0.kind == .floatingMode })?.isEnabled == true)
    #expect(decoded.layers[.main]?.keys[0].longPressAction == .openTextEditPanel)
    #expect(decoded.layers[.main]?.keys[1].longPressAction == .toggleFloatingMode)
}

@Test func legacyCanvasConfigDecodesGeometricCorrectionFalseByDefault() throws {
    let legacyJSON = """
    {
      "portraitHeight": 228,
      "landscapeHeight": 168,
      "topBarHeight": 56,
      "snapGapRadius": 12,
      "toolbarItems": []
    }
    """.data(using: .utf8)!
    let config = try JSONDecoder().decode(CanvasConfig.self, from: legacyJSON)
    #expect(config.geometricErrorCorrectionEnabled == false)
}

// MARK: - F11: ContactNameImporter 联系人姓名导入与一键清除

@Test func contactNameImporterBuildsPinyinAndInitialsDeduplicatedAndRemovable() throws {
    let records = [
        ContactNameRecord(familyName: "张", givenName: "伟", nickname: ""),
        ContactNameRecord(familyName: "诸葛", givenName: "亮", nickname: "孔明"),
        ContactNameRecord(familyName: "", givenName: "13800138000", nickname: "test@example.com"),
        ContactNameRecord(familyName: "王", givenName: "", nickname: ""), // single char skipped
    ]
    let existing = [
        CustomPhrase(code: "zw", text: "张伟", priority: 200, isContactImported: false),
    ]

    let built = ContactNameImporter.buildPhrases(from: records, existing: existing)
    let codes = Set(built.map(\.code))
    #expect(codes.contains("zhangwei"))
    // "zw|张伟" already exists in `existing`, so it must not be duplicated.
    #expect(!built.contains(where: { $0.code == "zw" && $0.text == "张伟" }))
    #expect(codes.contains("zhugeliang"))
    #expect(codes.contains("zgl"))
    #expect(codes.contains("kongming"))
    #expect(codes.contains("km"))
    // Phone numbers and emails must never be imported.
    #expect(!built.contains(where: { $0.text.contains("138") || $0.text.contains("@") }))
    let allMarkedContact = built.allSatisfy(\.isContactImported)
    #expect(allMarkedContact)

    // Store persistence + one-tap contact cleanup preserves user phrases.
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let store = CustomPhraseStore(rootDirectory: tempDir)
    try store.saveAll(existing + built)
    #expect(store.loadAll().count == existing.count + built.count)

    let removed = try store.removeContactImported()
    #expect(removed == built.count)
    let remaining = store.loadAll()
    #expect(remaining.count == 1)
    #expect(remaining.first?.text == "张伟")
    #expect(remaining.first?.isContactImported == false)
}
