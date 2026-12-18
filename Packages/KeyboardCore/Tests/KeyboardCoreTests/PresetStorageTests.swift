import Foundation
import Testing
import ZIPFoundation
@testable import KeyboardCore

@Test func testKBPackRoundTripPreservesPresetAndAssets() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-kbpack-roundtrip-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    var preset = StarterTemplates.translucentGlass()
    preset.name = "My Custom Glass"
    preset.skin.light.background = .image(
        assetName: "bg_light.jpg",
        contentMode: .fill,
        blurRadius: 8.0,
        dimOpacity: 0.25
    )

    let imageBytes = Data((0..<2048).map { UInt8($0 % 251) })
    let packageURL = tempDir.appendingPathComponent("custom.kbpack")

    try PresetPackageCodec.export(
        preset: preset,
        assets: ["bg_light.jpg": imageBytes],
        authorNote: "Test theme note",
        to: packageURL
    )

    let imported = try PresetPackageCodec.importPackage(from: packageURL)
    #expect(imported.manifest.packageVersion == 1)
    #expect(imported.manifest.authorNote == "Test theme note")
    #expect(imported.preset == preset)
    #expect(imported.assets == ["bg_light.jpg": imageBytes])

    // Verify same-volume atomic overwrite when destinationURL already exists.
    try PresetPackageCodec.export(
        preset: preset,
        assets: ["bg_light.jpg": imageBytes],
        authorNote: "Updated note",
        to: packageURL
    )
    let reimported = try PresetPackageCodec.importPackage(from: packageURL)
    #expect(reimported.manifest.authorNote == "Updated note")
    #expect(reimported.preset == preset)
}

@Test func testKBPackRejectsPathTraversal() throws {
    let sandboxDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-kbpack-traversal-\(UUID().uuidString)", isDirectory: true)
    let nestedDir = sandboxDir.appendingPathComponent("nested", isDirectory: true)
    try FileManager.default.createDirectory(at: nestedDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: sandboxDir) }

    let archiveURL = nestedDir.appendingPathComponent("evil.kbpack")
    let archive = try Archive(url: archiveURL, accessMode: .create)

    let manifestData = try JSONEncoder().encode(KBPackManifest(packageVersion: 1, createdAt: Date(), authorNote: nil))
    let presetData = try JSONEncoder().encode(StarterTemplates.standard26Key())
    let evilData = Data("pwned".utf8)

    try addRawEntry(to: archive, path: "manifest.json", data: manifestData)
    try addRawEntry(to: archive, path: "preset.json", data: presetData)
    try addRawEntry(to: archive, path: "../escape.txt", data: evilData)

    #expect(throws: KBPackError.pathTraversalDetected) {
        _ = try PresetPackageCodec.importPackage(from: archiveURL)
    }

    let escapedFileURL = sandboxDir.appendingPathComponent("escape.txt")
    #expect(!FileManager.default.fileExists(atPath: escapedFileURL.path))
}

@Test func testKBPackRejectsAbsoluteBackslashAndSymlinkEntries() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-kbpack-unsafe-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let manifestData = try JSONEncoder().encode(KBPackManifest(packageVersion: 1, createdAt: Date(), authorNote: nil))
    let presetData = try JSONEncoder().encode(StarterTemplates.standard26Key())

    let absoluteArchiveURL = tempDir.appendingPathComponent("abs.kbpack")
    let absArchive = try Archive(url: absoluteArchiveURL, accessMode: .create)
    try addRawEntry(to: absArchive, path: "manifest.json", data: manifestData)
    try addRawEntry(to: absArchive, path: "preset.json", data: presetData)
    try addRawEntry(to: absArchive, path: "/etc/passwd", data: Data("x".utf8))
    #expect(throws: KBPackError.pathTraversalDetected) {
        _ = try PresetPackageCodec.importPackage(from: absoluteArchiveURL)
    }

    let backslashArchiveURL = tempDir.appendingPathComponent("backslash.kbpack")
    let backslashArchive = try Archive(url: backslashArchiveURL, accessMode: .create)
    try addRawEntry(to: backslashArchive, path: "manifest.json", data: manifestData)
    try addRawEntry(to: backslashArchive, path: "preset.json", data: presetData)
    try addRawEntry(to: backslashArchive, path: "assets\\evil.jpg", data: Data("x".utf8))
    #expect(throws: KBPackError.pathTraversalDetected) {
        _ = try PresetPackageCodec.importPackage(from: backslashArchiveURL)
    }

    let symlinkArchiveURL = tempDir.appendingPathComponent("symlink.kbpack")
    let symlinkArchive = try Archive(url: symlinkArchiveURL, accessMode: .create)
    try addRawEntry(to: symlinkArchive, path: "manifest.json", data: manifestData)
    try addRawEntry(to: symlinkArchive, path: "preset.json", data: presetData)
    let linkTarget = Data("/etc/passwd".utf8)
    try symlinkArchive.addEntry(
        with: "assets/link",
        type: .symlink,
        uncompressedSize: Int64(linkTarget.count),
        compressionMethod: .none
    ) { position, size in
        let start = Int(position)
        let end = min(start + size, linkTarget.count)
        return linkTarget.subdata(in: start..<end)
    }
    #expect(throws: KBPackError.pathTraversalDetected) {
        _ = try PresetPackageCodec.importPackage(from: symlinkArchiveURL)
    }
}

@Test func testKBPackRejectsDecompressedArchiveOver5MB() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-kbpack-bomb-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let bombURL = tempDir.appendingPathComponent("bomb.kbpack")
    let archive = try Archive(url: bombURL, accessMode: .create)

    let manifestData = try JSONEncoder().encode(KBPackManifest(packageVersion: 1, createdAt: Date(), authorNote: nil))
    let presetData = try JSONEncoder().encode(StarterTemplates.standard26Key())
    let sixMegabytesZeroes = Data(repeating: 0, count: 6 * 1024 * 1024)

    try addRawEntry(to: archive, path: "manifest.json", data: manifestData)
    try addRawEntry(to: archive, path: "preset.json", data: presetData)
    try addRawEntry(to: archive, path: "padding.bin", data: sixMegabytesZeroes, method: .deflate)

    #expect(throws: KBPackError.archiveTooLarge) {
        _ = try PresetPackageCodec.importPackage(from: bombURL)
    }
}

@Test func testKBPackRejectsOversizedAssetAndUnsupportedSchema() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-kbpack-limits-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let preset = StarterTemplates.standard26Key()
    let oversizedAsset = Data(repeating: 0xAA, count: 1 * 1024 * 1024 + 1)
    let exportURL = tempDir.appendingPathComponent("oversized.kbpack")

    #expect(throws: KBPackError.assetTooLarge) {
        try PresetPackageCodec.export(
            preset: preset,
            assets: ["bg_light.jpg": oversizedAsset],
            authorNote: nil,
            to: exportURL
        )
    }

    let badSchemaURL = tempDir.appendingPathComponent("badschema.kbpack")
    let badArchive = try Archive(url: badSchemaURL, accessMode: .create)
    let manifestData = try JSONEncoder().encode(KBPackManifest(packageVersion: 1, createdAt: Date(), authorNote: nil))
    var futurePreset = preset
    futurePreset.schemaVersion = 99
    let futurePresetData = try JSONEncoder().encode(futurePreset)
    try addRawEntry(to: badArchive, path: "manifest.json", data: manifestData)
    try addRawEntry(to: badArchive, path: "preset.json", data: futurePresetData)

    #expect(throws: KBPackError.unsupportedSchemaVersion) {
        _ = try PresetPackageCodec.importPackage(from: badSchemaURL)
    }
}

@Test func testPresetSelectionArbitrationRespectsApplySequenceAndDeletedFallback() {
    let idA = UUID()
    let idB = UUID()
    let idC = UUID()
    let now = Date()

    let summaryA = PresetSummary(id: idA, name: "A", updatedAt: now)
    let summaryB = PresetSummary(id: idB, name: "B", updatedAt: now)
    let summaryC = PresetSummary(id: idC, name: "C", updatedAt: now)

    // 1. 扩展选了 B（lastSeen = 1），主 App 未新应用（applySequence = 1）-> 保持 B
    let index1 = PresetLibraryIndex(
        appliedPresetId: idA,
        applySequence: 1,
        entries: [summaryA, summaryB, summaryC]
    )
    let res1 = PresetSelectionArbitrator.resolveActivePresetID(
        index: index1,
        extensionSelectedId: idB,
        lastSeenApplySequence: 1
    )
    #expect(res1.activeId == idB)
    #expect(res1.updatedSeenSequence == 1)

    // 2. 主 App 新应用了 C（applySequence = 2）-> 切至 C 且返回 updatedSeenSequence = 2
    let index2 = PresetLibraryIndex(
        appliedPresetId: idC,
        applySequence: 2,
        entries: [summaryA, summaryB, summaryC]
    )
    let res2 = PresetSelectionArbitrator.resolveActivePresetID(
        index: index2,
        extensionSelectedId: idB,
        lastSeenApplySequence: 1
    )
    #expect(res2.activeId == idC)
    #expect(res2.updatedSeenSequence == 2)

    // 3. 扩展选了 B（lastSeen = 2），主 App 删除 B（entries 不含 B，applySequence = 2）-> 安全回退至 appliedPresetId
    let index3 = PresetLibraryIndex(
        appliedPresetId: idC,
        applySequence: 2,
        entries: [summaryA, summaryC]
    )
    let res3 = PresetSelectionArbitrator.resolveActivePresetID(
        index: index3,
        extensionSelectedId: idB,
        lastSeenApplySequence: 2
    )
    #expect(res3.activeId == idC)
    #expect(res3.updatedSeenSequence == 2)

    // 4. 若 appliedPresetId 也不存在于 entries，则返回首个 entry
    let deletedAppliedID = UUID()
    let index4 = PresetLibraryIndex(
        appliedPresetId: deletedAppliedID,
        applySequence: 2,
        entries: [summaryA, summaryC]
    )
    let res4 = PresetSelectionArbitrator.resolveActivePresetID(
        index: index4,
        extensionSelectedId: idB,
        lastSeenApplySequence: 2
    )
    #expect(res4.activeId == idA)
    #expect(res4.updatedSeenSequence == 2)
}

@Test func testLibraryStoreDeletesOrphanDirectories() throws {
    let rootDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-library-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: rootDir) }

    let store = PresetLibraryStore(rootDirectory: rootDir)
    let first = StarterTemplates.standard26Key()
    let second = StarterTemplates.largeKeyAntiMistouch()
    let assetBytes = Data([0xFF, 0xD8, 0xFF, 0xE0])

    try store.savePreset(first, assets: ["bg_light.jpg": assetBytes])
    try store.savePreset(second, assets: [:])

    let applied = try store.applyPreset(id: first.id)
    #expect(applied.appliedPresetId == first.id)
    #expect(applied.applySequence >= 1)
    #expect(store.loadPreset(id: first.id) == first)
    #expect(FileManager.default.fileExists(atPath: store.assetURL(presetId: first.id, assetName: "bg_light.jpg").path))

    try store.deletePreset(id: first.id)

    let deletedPresetDir = rootDir.appendingPathComponent("presets/\(first.id.uuidString)", isDirectory: true)
    #expect(!FileManager.default.fileExists(atPath: deletedPresetDir.path))
    #expect(store.loadPreset(id: first.id) == nil)

    let updatedIndex = try #require(store.loadIndex())
    #expect(updatedIndex.entries.map(\.id) == [second.id])
    #expect(updatedIndex.appliedPresetId == second.id)
}

@Test func testKBPackRejectsCorruptAndMissingFilesAndSanitizesOutOfBoundsPreset() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-kbpack-edge-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let corruptURL = tempDir.appendingPathComponent("corrupt.kbpack")
    try Data("not a zip archive".utf8).write(to: corruptURL)
    #expect(throws: KBPackError.corruptArchive) {
        _ = try PresetPackageCodec.importPackage(from: corruptURL)
    }

    let missingPresetURL = tempDir.appendingPathComponent("missing.kbpack")
    let missingArchive = try Archive(url: missingPresetURL, accessMode: .create)
    let manifestData = try JSONEncoder().encode(KBPackManifest(packageVersion: 1, createdAt: Date(), authorNote: nil))
    try addRawEntry(to: missingArchive, path: "manifest.json", data: manifestData)
    #expect(throws: KBPackError.missingManifestOrPreset) {
        _ = try PresetPackageCodec.importPackage(from: missingPresetURL)
    }

    // Exported preset with out-of-bounds values is clamped on import.
    var raw = StarterTemplates.standard26Key()
    raw.canvas.portraitHeight = 999
    let clampedURL = tempDir.appendingPathComponent("clamped.kbpack")
    let clampedArchive = try Archive(url: clampedURL, accessMode: .create)
    try addRawEntry(to: clampedArchive, path: "manifest.json", data: manifestData)
    try addRawEntry(to: clampedArchive, path: "preset.json", data: try JSONEncoder().encode(raw))
    let imported = try PresetPackageCodec.importPackage(from: clampedURL)
    #expect(imported.preset.canvas.portraitHeight == 340)
}

@Test func testLibraryStoreSafeAssetPathsAndEmptyArbitration() throws {
    let rootDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-library-safe-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: rootDir) }

    let store = PresetLibraryStore(rootDirectory: rootDir)
    let preset = StarterTemplates.standard26Key()

    #expect(throws: KBPackError.pathTraversalDetected) {
        try store.savePreset(preset, assets: ["../evil.jpg": Data([1, 2, 3])])
    }

    let safeURL = store.assetURL(presetId: preset.id, assetName: "../../etc/passwd")
    let expectedAssetsDir = rootDir
        .appendingPathComponent("presets/\(preset.id.uuidString)/assets", isDirectory: true)
        .standardizedFileURL.path
    #expect(safeURL.standardizedFileURL.deletingLastPathComponent().path == expectedAssetsDir)

    let emptyIndex = PresetLibraryIndex(appliedPresetId: preset.id, applySequence: 3, entries: [])
    let emptyRes = PresetSelectionArbitrator.resolveActivePresetID(
        index: emptyIndex,
        extensionSelectedId: UUID(),
        lastSeenApplySequence: 1
    )
    #expect(emptyRes.activeId == preset.id)
    #expect(emptyRes.updatedSeenSequence == 3)
}

// MARK: - Helpers

private func addRawEntry(
    to archive: Archive,
    path: String,
    data: Data,
    method: CompressionMethod = .deflate
) throws {
    try archive.addEntry(
        with: path,
        type: .file,
        uncompressedSize: Int64(data.count),
        compressionMethod: method
    ) { position, size in
        let start = Int(position)
        let end = min(start + size, data.count)
        return data.subdata(in: start..<end)
    }
}
