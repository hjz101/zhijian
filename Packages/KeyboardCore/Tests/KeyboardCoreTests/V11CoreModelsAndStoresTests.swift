import Foundation
import Testing
@testable import KeyboardCore

@Test func testV10PresetJsonDecodesWithDefaultsAndMigratesV11ToolbarOnce() throws {
    let base = StarterTemplates.standard26Key()
    let baseData = try JSONEncoder().encode(base)
    var jsonObject = try #require(JSONSerialization.jsonObject(with: baseData) as? [String: Any])

    // Simulate a strict v1.0 payload: no autoHideRedundantGlobe, no soundProfile, only 5 v1.0 toolbarItems.
    var canvas = try #require(jsonObject["canvas"] as? [String: Any])
    canvas.removeValue(forKey: "autoHideRedundantGlobe")
    let legacyToolbar: [[String: Any]] = [
        ["kind": "switchPreset", "title": "方案", "systemImage": "square.stack.3d.up", "isEnabled": true, "action": ["switchPreset": [String: Any]()]],
        ["kind": "toggleLanguage", "title": "中/英", "systemImage": "character.textbox", "isEnabled": true, "action": ["toggleLanguage": [String: Any]()]],
        ["kind": "symbolsLayer", "title": "符号", "systemImage": "sparkles", "isEnabled": true, "action": ["switchLayer": ["_0": "symbols"]]],
        ["kind": "pasteClipboard", "title": "粘贴", "systemImage": "doc.on.clipboard", "isEnabled": true, "action": ["pasteClipboard": [String: Any]()]],
        ["kind": "dismissKeyboard", "title": "收起", "systemImage": "keyboard.chevron.compact.down", "isEnabled": true, "action": ["dismissKeyboard": [String: Any]()]],
    ]
    canvas["toolbarItems"] = legacyToolbar
    jsonObject["canvas"] = canvas

    var skin = try #require(jsonObject["skin"] as? [String: Any])
    var feedback = try #require(skin["feedback"] as? [String: Any])
    feedback.removeValue(forKey: "soundProfile")
    skin["feedback"] = feedback
    jsonObject["skin"] = skin

    let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)
    let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: legacyData)

    #expect(decoded.canvas.autoHideRedundantGlobe == true)
    #expect(decoded.skin.feedback.soundProfile == .system)
    #expect(decoded.canvas.toolbarItems.contains { $0.kind == .snippets && $0.isEnabled })
    #expect(decoded.canvas.toolbarItems.contains { $0.kind == .clipboardHistory && $0.isEnabled })
    #expect(decoded.canvas.toolbarItems.contains { $0.kind == .oneHandedMode && $0.isEnabled })

    // Explicitly disable all 3 v1.1 toolbar items, re-encode, and re-decode: they must remain disabled.
    var customized = decoded
    for idx in customized.canvas.toolbarItems.indices {
        let kind = customized.canvas.toolbarItems[idx].kind
        if kind == .snippets || kind == .clipboardHistory || kind == .oneHandedMode {
            customized.canvas.toolbarItems[idx].isEnabled = false
        }
    }
    let reEncoded = try JSONEncoder().encode(customized)
    let reDecoded = try JSONDecoder().decode(KeyboardPreset.self, from: reEncoded)
    for kind in [ToolbarItemKind.snippets, .clipboardHistory, .oneHandedMode] {
        let match = try #require(reDecoded.canvas.toolbarItems.first { $0.kind == kind })
        #expect(match.isEnabled == false)
    }

    // mergedWithAllKinds always returns all 10 ToolbarItemKind cases while preserving existing items.
    let merged = ToolbarItemSpec.mergedWithAllKinds(reDecoded.canvas.toolbarItems)
    #expect(merged.count == ToolbarItemKind.allCases.count)
    #expect(Set(merged.map(\.kind)) == Set(ToolbarItemKind.allCases))
}

@Test func testSnippetStoreSeedsFourItemsAndPersistsCRUD() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("freekey-snippets-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = SnippetStore(rootDirectory: dir)
    let seeded = try store.seedStarterItemsIfEmpty()
    #expect(seeded.count == 4)
    #expect(store.loadAll().count == 4)

    let created = SnippetItem(title: "测试Prompt", content: "请帮我润色这段文字：", category: "AI")
    try store.upsert(created)
    #expect(store.loadAll().contains { $0.id == created.id && $0.content == "请帮我润色这段文字：" })

    var edited = created
    edited.title = "润色模板"
    try store.upsert(edited)
    #expect(store.loadAll().first { $0.id == created.id }?.title == "润色模板")

    try store.delete(id: created.id)
    #expect(store.loadAll().contains { $0.id == created.id } == false)
    #expect(store.loadAll().count == 4)
}

@Test func testClipboardHistoryCaps30EvictsUnpinnedTruncates4000AndDeduplicates() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("freekey-clip-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let fileURL = dir.appendingPathComponent("clipboard_history.json")

    let store = ClipboardHistoryStore(fileURL: fileURL)

    // Whitespace-only input is ignored.
    try store.record("   \n\t  ")
    #expect(store.loadEntries().isEmpty)

    // Oversized text > 4,000 chars is truncated cleanly to 4,000 chars.
    let longText = String(repeating: "测", count: 4_500)
    try store.record(longText)
    let first = try #require(store.loadEntries().first)
    #expect(first.text.count == 4_000)

    // Record 35 items, pinning 3 of the earliest entries.
    try store.clearAllForTestReset()
    var pinnedTexts: [String] = []
    for i in 1...35 {
        let text = "item-\(i)"
        try store.record(text)
        if i <= 3, let entry = store.loadEntries().first(where: { $0.text == text }) {
            try store.togglePin(id: entry.id)
            pinnedTexts.append(text)
        }
    }

    let afterCap = store.loadEntries()
    #expect(afterCap.count == 30)
    // All 3 pinned items must survive and appear first.
    let topThree = Set(afterCap.prefix(3).map(\.text))
    #expect(topThree == Set(pinnedTexts))
    let topThreePinned = afterCap.prefix(3).allSatisfy { $0.isPinned }
    #expect(topThreePinned)

    // Recording an existing pinned item bumps it without losing isPinned or creating duplicates.
    try store.record("item-1")
    let afterDedupe = store.loadEntries()
    #expect(afterDedupe.count == 30)
    #expect(afterDedupe.first?.text == "item-1")
    #expect(afterDedupe.first?.isPinned == true)
    #expect(afterDedupe.filter { $0.text == "item-1" }.count == 1)

    // clearUnpinned removes all unpinned while keeping pinned items intact.
    try store.clearUnpinned()
    let pinnedOnly = store.loadEntries()
    #expect(pinnedOnly.count == 3)
    let allRemainingPinned = pinnedOnly.allSatisfy { $0.isPinned }
    #expect(allRemainingPinned)
}

@Test func testRimePackStoreActivatesIncrementsVersionAndDeletesIndexFirst() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("freekey-rimepack-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = RimePackStore(rootDirectory: dir)
    let stage1 = dir.appendingPathComponent("stage1", isDirectory: true)
    let stage2 = dir.appendingPathComponent("stage2", isDirectory: true)
    try FileManager.default.createDirectory(at: stage1, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: stage2, withIntermediateDirectories: true)
    try Data("table1".utf8).write(to: stage1.appendingPathComponent("p1.table.bin"))
    try Data("table2".utf8).write(to: stage2.appendingPathComponent("p2.table.bin"))

    let pack1 = RimePackSummary(id: UUID(), name: "词库一", schemaId: "p1", compiledSizeBytes: 6)
    let pack2 = RimePackSummary(id: UUID(), name: "词库二", schemaId: "p2", compiledSizeBytes: 6)

    let idx1 = try store.registerCompiledPack(pack1, stagingDirectory: stage1)
    #expect(idx1.packs.count == 1)
    let idx2 = try store.registerCompiledPack(pack2, stagingDirectory: stage2)
    #expect(idx2.packs.count == 2)

    let activated1 = try store.setActivePack(id: pack1.id)
    #expect(activated1.activePackId == pack1.id)
    let activated2 = try store.setActivePack(id: pack2.id)
    #expect(activated2.activePackId == pack2.id)
    #expect(activated2.version > activated1.version)

    // Deleting active pack reverts activePackId to nil and removes its directory.
    let afterDelete = try store.deletePack(id: pack2.id)
    #expect(afterDelete.activePackId == nil)
    #expect(afterDelete.packs.map(\.id) == [pack1.id])
    #expect(!FileManager.default.fileExists(atPath: store.packDirectory(id: pack2.id).path))
    #expect(FileManager.default.fileExists(atPath: store.packDirectory(id: pack1.id).path))

    // Activating nil explicitly switches back to built-in MIT dictionary.
    let resetIndex = try store.setActivePack(id: nil)
    #expect(resetIndex.activePackId == nil)
    #expect(resetIndex.version > afterDelete.version)
}

private extension ClipboardHistoryStore {
    func clearAllForTestReset() throws {
        for entry in loadEntries() {
            try delete(id: entry.id)
        }
    }
}
