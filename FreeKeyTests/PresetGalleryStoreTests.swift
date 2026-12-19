import Foundation
import KeyboardCore
import XCTest
@testable import FreeKeyApp

@MainActor
final class PresetGalleryStoreTests: XCTestCase {
    func testInitialSeedPopulatesFourStarterTemplatesAndAppliesStandard26Key() throws {
        let rootDir = try makeTempDirectory()
        let libraryStore = PresetLibraryStore(rootDirectory: rootDir)

        let gallery = PresetGalleryStore(libraryStore: libraryStore)

        XCTAssertEqual(gallery.presets.count, StarterTemplates.all.count)
        XCTAssertEqual(Set(gallery.presets.map(\.id)), Set(StarterTemplates.all.map(\.id)))
        XCTAssertEqual(gallery.appliedPresetId, StarterTemplates.standard26Key().id)

        let index = try XCTUnwrap(libraryStore.loadIndex())
        XCTAssertEqual(index.appliedPresetId, StarterTemplates.standard26Key().id)
        XCTAssertGreaterThanOrEqual(index.applySequence, 1)

        // Subsequent launch with populated index must not duplicate or re-seed.
        let reloadedGallery = PresetGalleryStore(libraryStore: libraryStore)
        XCTAssertEqual(reloadedGallery.presets.count, StarterTemplates.all.count)
        XCTAssertEqual(reloadedGallery.appliedPresetId, StarterTemplates.standard26Key().id)
    }

    func testDuplicateAndApplyIncrementApplySequence() throws {
        let rootDir = try makeTempDirectory()
        let libraryStore = PresetLibraryStore(rootDirectory: rootDir)
        let gallery = PresetGalleryStore(libraryStore: libraryStore)

        let initialIndex = try XCTUnwrap(libraryStore.loadIndex())
        let standardId = StarterTemplates.standard26Key().id

        let duplicated = try XCTUnwrap(gallery.duplicate(id: standardId))
        XCTAssertNotEqual(duplicated.id, standardId)
        XCTAssertEqual(gallery.presets.count, StarterTemplates.all.count + 1)
        XCTAssertEqual(gallery.appliedPresetId, standardId)
        XCTAssertEqual(libraryStore.loadIndex()?.applySequence, initialIndex.applySequence)

        gallery.apply(id: duplicated.id)

        XCTAssertEqual(gallery.appliedPresetId, duplicated.id)
        let updatedIndex = try XCTUnwrap(libraryStore.loadIndex())
        XCTAssertEqual(updatedIndex.appliedPresetId, duplicated.id)
        XCTAssertEqual(updatedIndex.applySequence, initialIndex.applySequence + 1)
    }

    func testImportKBPackAddsDraftWithNewUUIDWithoutOverwritingAppliedPreset() throws {
        let rootDir = try makeTempDirectory()
        let libraryStore = PresetLibraryStore(rootDirectory: rootDir)
        let gallery = PresetGalleryStore(libraryStore: libraryStore)

        let activeId = StarterTemplates.standard26Key().id
        gallery.apply(id: activeId)
        let sequenceBefore = try XCTUnwrap(libraryStore.loadIndex()).applySequence

        // Prepare a preset with the SAME UUID as an existing preset + a background image asset
        // to prove import always assigns a fresh UUID and never overwrites existing presets.
        var sharedPreset = StarterTemplates.translucentGlass()
        sharedPreset.id = activeId
        sharedPreset.name = "朋友分享的相册皮肤"
        sharedPreset.skin.light.background = .image(
            assetName: "bg_light.jpg",
            contentMode: .fill,
            blurRadius: 6,
            dimOpacity: 0.2
        )
        let imageData = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        let packageURL = rootDir.appendingPathComponent("shared.kbpack")
        try PresetPackageCodec.export(
            preset: sharedPreset,
            assets: ["bg_light.jpg": imageData],
            authorNote: "Shared pack",
            to: packageURL
        )

        let imported = try gallery.importKBPack(from: packageURL)

        XCTAssertNotEqual(imported.id, activeId)
        XCTAssertEqual(imported.name, "朋友分享的相册皮肤")
        XCTAssertEqual(gallery.appliedPresetId, activeId)
        XCTAssertEqual(libraryStore.loadIndex()?.appliedPresetId, activeId)
        XCTAssertEqual(libraryStore.loadIndex()?.applySequence, sequenceBefore)
        XCTAssertEqual(gallery.presets.count, StarterTemplates.all.count + 1)
        XCTAssertEqual(libraryStore.loadPreset(id: activeId)?.name, StarterTemplates.standard26Key().name)

        let importedAssetURL = gallery.assetURL(presetId: imported.id, assetName: "bg_light.jpg")
        XCTAssertEqual(try Data(contentsOf: importedAssetURL), imageData)
        XCTAssertNil(gallery.lastErrorMessage)
    }

    func testImportInvalidOrOversizedKBPackSetsErrorMessageWithoutCorruptingLibrary() throws {
        let rootDir = try makeTempDirectory()
        let libraryStore = PresetLibraryStore(rootDirectory: rootDir)
        let gallery = PresetGalleryStore(libraryStore: libraryStore)

        let presetsBefore = gallery.presets
        let appliedBefore = gallery.appliedPresetId
        let indexBefore = libraryStore.loadIndex()

        // 1. Corrupt archive
        let corruptURL = rootDir.appendingPathComponent("corrupt.kbpack")
        try Data("not a valid zip".utf8).write(to: corruptURL)

        XCTAssertThrowsError(try gallery.importKBPack(from: corruptURL))
        let corruptError = try XCTUnwrap(gallery.lastErrorMessage)
        XCTAssertFalse(corruptError.isEmpty)

        // 2. Archive exceeding 5 MB uncompressed limit
        let manifestData = try JSONEncoder().encode(KBPackManifest(packageVersion: 1))
        let presetData = try JSONEncoder().encode(StarterTemplates.standard26Key())
        let oversizedPayload = Data(repeating: 0x41, count: 5 * 1024 * 1024 + 1024)
        let oversizedZip = makeStoredZip(entries: [
            ("manifest.json", manifestData),
            ("preset.json", presetData),
            ("padding.bin", oversizedPayload),
        ])
        let oversizedURL = rootDir.appendingPathComponent("oversized.kbpack")
        try oversizedZip.write(to: oversizedURL)

        XCTAssertThrowsError(try gallery.importKBPack(from: oversizedURL)) { error in
            XCTAssertEqual(error as? KBPackError, .archiveTooLarge)
        }
        let oversizedError = try XCTUnwrap(gallery.lastErrorMessage)
        XCTAssertFalse(oversizedError.isEmpty)

        XCTAssertEqual(gallery.presets, presetsBefore)
        XCTAssertEqual(gallery.appliedPresetId, appliedBefore)
        XCTAssertEqual(libraryStore.loadIndex(), indexBefore)
    }

    func testExportCreateRenameSaveAndDeleteFlow() throws {
        let rootDir = try makeTempDirectory()
        let libraryStore = PresetLibraryStore(rootDirectory: rootDir)
        let gallery = PresetGalleryStore(libraryStore: libraryStore)

        var created = gallery.createFromTemplate(StarterTemplates.oneHandedRight())
        XCTAssertEqual(gallery.presets.count, StarterTemplates.all.count + 1)
        XCTAssertNotEqual(created.id, StarterTemplates.oneHandedRight().id)

        gallery.rename(id: created.id, to: "右手自定义")
        XCTAssertEqual(gallery.presets.first(where: { $0.id == created.id })?.name, "右手自定义")

        created = try XCTUnwrap(gallery.presets.first(where: { $0.id == created.id }))
        created.skin.light.background = .image(
            assetName: "bg_light.png",
            contentMode: .fill,
            blurRadius: 4,
            dimOpacity: 0.1
        )
        let pngBytes = Data([0x89, 0x50, 0x4E, 0x47])
        gallery.saveAndSync(created, assets: ["bg_light.png": pngBytes])

        let exportedURL = try gallery.exportKBPack(id: created.id)
        let bundle = try PresetPackageCodec.importPackage(from: exportedURL)
        XCTAssertEqual(bundle.preset.name, "右手自定义")
        XCTAssertEqual(bundle.assets["bg_light.png"], pngBytes)

        gallery.delete(id: created.id)
        XCTAssertFalse(gallery.presets.contains(where: { $0.id == created.id }))
        XCTAssertNil(libraryStore.loadPreset(id: created.id))
    }

    // MARK: - Helpers

    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-gallery-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    private func makeStoredZip(entries: [(name: String, data: Data)]) -> Data {
        var archiveData = Data()
        var centralDirectory = Data()

        for (name, payload) in entries {
            let nameData = Data(name.utf8)
            let crc = crc32(payload)
            let size = UInt32(payload.count)
            let localHeaderOffset = UInt32(archiveData.count)

            archiveData.appendLE(UInt32(0x04034B50))
            archiveData.appendLE(UInt16(20))
            archiveData.appendLE(UInt16(0))
            archiveData.appendLE(UInt16(0)) // stored
            archiveData.appendLE(UInt16(0))
            archiveData.appendLE(UInt16(0))
            archiveData.appendLE(crc)
            archiveData.appendLE(size)
            archiveData.appendLE(size)
            archiveData.appendLE(UInt16(nameData.count))
            archiveData.appendLE(UInt16(0))
            archiveData.append(nameData)
            archiveData.append(payload)

            centralDirectory.appendLE(UInt32(0x02014B50))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(20))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt16(0))
            centralDirectory.appendLE(UInt32(0))
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archiveData.count)
        let cdSize = UInt32(centralDirectory.count)
        archiveData.append(centralDirectory)

        archiveData.appendLE(UInt32(0x06054B50))
        archiveData.appendLE(UInt16(0))
        archiveData.appendLE(UInt16(0))
        archiveData.appendLE(UInt16(entries.count))
        archiveData.appendLE(UInt16(entries.count))
        archiveData.appendLE(cdSize)
        archiveData.appendLE(cdOffset)
        archiveData.appendLE(UInt16(0))
        return archiveData
    }

    private static let crc32Table: [UInt32] = (0..<256).map { entry in
        var c = UInt32(entry)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    private func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = Self.crc32Table[idx] ^ (crc >> 8)
        }
        return ~crc
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
