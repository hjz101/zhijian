import Foundation
import KeyboardCore
import XCTest
@testable import FreeKeyApp

final class V12AppStoresTests: XCTestCase {
    private func makeTempDir(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @MainActor
    func testCustomPhrasesViewModelSeedsAndPersistsCRUD() throws {
        let dir = try makeTempDir(prefix: "freekey-customphrases-vm")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = CustomPhraseStore(rootDirectory: dir)
        let vm = CustomPhrasesViewModel(store: store)
        XCTAssertEqual(vm.items.count, 3)

        vm.add(code: "dz", text: "北京市朝阳区示例路 88 号", priority: 250)
        XCTAssertEqual(vm.items.count, 4)
        let added = try XCTUnwrap(vm.items.first { $0.code == "dz" })

        var edited = added
        edited.text = "上海市浦东新区示例路 99 号"
        vm.update(edited)
        XCTAssertEqual(vm.items.first { $0.id == added.id }?.text, "上海市浦东新区示例路 99 号")

        vm.delete(id: added.id)
        XCTAssertEqual(vm.items.count, 3)

        let reloaded = CustomPhrasesViewModel(store: store)
        XCTAssertEqual(reloaded.items.count, 3)
    }

    @MainActor
    func testDictionaryManagerViewModelSwitchesBuiltinSchemasAndManagesQuickSlots() throws {
        let dir = try makeTempDir(prefix: "freekey-v12-dict-vm")
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = RimePackStore(rootDirectory: dir)
        let vm = DictionaryManagerViewModel(store: store)
        XCTAssertNil(vm.activePackId)
        XCTAssertEqual(vm.activeBuiltinSchemaId, BuiltinRimeSchema.pinyin.rawValue)
        XCTAssertEqual(vm.quickSlots.count, 3)

        vm.activateBuiltinSchema(.xiaohe)
        XCTAssertNil(vm.activePackId)
        XCTAssertEqual(vm.activeBuiltinSchemaId, BuiltinRimeSchema.xiaohe.rawValue)

        let ziranmaSlot = RimeSchemaSlot.builtin(
            schemaId: BuiltinRimeSchema.ziranma.rawValue,
            name: BuiltinRimeSchema.ziranma.displayName
        )
        // Toggle off one existing slot, then add ziranmaSlot.
        vm.toggleQuickSlot(vm.quickSlots[2])
        XCTAssertEqual(vm.quickSlots.count, 2)
        vm.toggleQuickSlot(ziranmaSlot)
        XCTAssertEqual(vm.quickSlots.count, 3)
        XCTAssertTrue(vm.quickSlots.contains(ziranmaSlot))

        let reloaded = DictionaryManagerViewModel(store: store)
        XCTAssertEqual(reloaded.activeBuiltinSchemaId, BuiltinRimeSchema.xiaohe.rawValue)
        XCTAssertTrue(reloaded.quickSlots.contains(ziranmaSlot))
    }
}
