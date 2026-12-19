import Foundation
import KeyboardCore
import XCTest
@testable import FreeKeyApp

final class V11AppStoresTests: XCTestCase {
    private func makeTempDir(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    func testSnippetLibraryViewModelSeedsAndPersistsCRUD() throws {
        let dir = try makeTempDir(prefix: "freekey-snippets-vm")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = SnippetStore(rootDirectory: dir)
        let vm = SnippetLibraryViewModel(store: store)
        XCTAssertEqual(vm.items.count, 4)

        vm.add(title: "会议链接", content: "https://meet.example.com/123", category: "工作")
        XCTAssertEqual(vm.items.count, 5)
        let added = try XCTUnwrap(vm.items.first { $0.title == "会议链接" })

        var edited = added
        edited.content = "https://meet.example.com/456"
        vm.update(edited)
        XCTAssertEqual(vm.items.first { $0.id == added.id }?.content, "https://meet.example.com/456")

        vm.delete(id: added.id)
        XCTAssertEqual(vm.items.count, 4)
        XCTAssertNil(vm.items.first { $0.id == added.id })

        // Verify persistence across a fresh ViewModel instance.
        let reloaded = SnippetLibraryViewModel(store: store)
        XCTAssertEqual(reloaded.items.count, 4)
    }

    @MainActor
    func testDictionaryManagerViewModelImportsActivatesSwitchesBackDeletesAndHandlesBadPack() async throws {
        let dir = try makeTempDir(prefix: "freekey-dict-vm")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = RimePackStore(rootDirectory: dir.appendingPathComponent("store", isDirectory: true))
        let vm = DictionaryManagerViewModel(store: store)
        XCTAssertNil(vm.activePackId)
        XCTAssertTrue(vm.packs.isEmpty)

        // 1. Valid single .dict.yaml import
        let dictURL = dir.appendingPathComponent("my_extra.dict.yaml")
        let dictContent = """
        ---
        name: my_extra
        version: "1.0"
        sort: by_weight
        ...
        啊\ta\t1000
        自建词\tzi jian ci\t8000
        """
        try Data(dictContent.utf8).write(to: dictURL)

        await vm.importPack(from: dictURL, displayName: "我的自建词库")
        XCTAssertNil(vm.lastErrorMessage)
        XCTAssertEqual(vm.packs.count, 1)
        let imported = try XCTUnwrap(vm.packs.first)
        XCTAssertEqual(imported.name, "我的自建词库")

        // 2. Activate external pack, then switch back to built-in (nil)
        vm.activate(id: imported.id)
        XCTAssertEqual(vm.activePackId, imported.id)

        vm.activate(id: nil)
        XCTAssertNil(vm.activePackId)

        // 3. Importing a corrupt/unsupported file records readable error without corrupting existing packs
        let badURL = dir.appendingPathComponent("corrupt.zip")
        try Data("not a zip".utf8).write(to: badURL)
        await vm.importPack(from: badURL, displayName: "坏包")
        XCTAssertNotNil(vm.lastErrorMessage)
        XCTAssertEqual(vm.packs.count, 1)

        // 4. Delete pack cleans index and directory
        vm.delete(id: imported.id)
        XCTAssertTrue(vm.packs.isEmpty)
        XCTAssertNil(vm.activePackId)
    }

    func testToolbarItemSpecMergedWithAllKindsPreservesLegacyFlagsAndCompletesTenItems() {
        let legacy: [ToolbarItemSpec] = [
            ToolbarItemSpec(kind: .switchPreset, title: "方案", systemImage: "square.stack.3d.up", isEnabled: false, action: .switchPreset),
            ToolbarItemSpec(kind: .toggleLanguage, title: "中/英", systemImage: "character.textbox", isEnabled: true, action: .toggleLanguage),
            ToolbarItemSpec(kind: .pasteClipboard, title: "粘贴", systemImage: "doc.on.clipboard", isEnabled: false, action: .pasteClipboard),
            ToolbarItemSpec(kind: .numbersLayer, title: "数字", systemImage: "textformat.123", isEnabled: true, action: .switchLayer(.numbers)),
            ToolbarItemSpec(kind: .dismissKeyboard, title: "收起", systemImage: "keyboard.chevron.compact.down", isEnabled: true, action: .dismissKeyboard),
        ]

        let merged = ToolbarItemSpec.mergedWithAllKinds(legacy)
        XCTAssertEqual(merged.count, ToolbarItemKind.allCases.count)
        XCTAssertEqual(merged.count, 13)
        XCTAssertEqual(merged.first { $0.kind == .switchPreset }?.isEnabled, false)
        XCTAssertEqual(merged.first { $0.kind == .pasteClipboard }?.isEnabled, false)
        XCTAssertEqual(merged.first { $0.kind == .toggleLanguage }?.isEnabled, true)
        XCTAssertTrue(merged.contains { $0.kind == .oneHandedMode })
        XCTAssertTrue(merged.contains { $0.kind == .snippets })
        XCTAssertTrue(merged.contains { $0.kind == .clipboardHistory })
        XCTAssertTrue(merged.contains { $0.kind == .trackpad })
    }
}
