import Foundation
import ZIPFoundation

/// Errors raised while exporting, inspecting, or restoring `.freekeybackup` archives.
public enum FullBackupError: Error, Equatable, Sendable {
    case corruptArchive
    case pathTraversalDetected
    case archiveTooLarge
    case assetTooLarge
    case rimePackTooLarge
    case missingManifest
    case unsupportedBackupVersion
    case unsupportedPresetSchema
}

/// Strategy when restoring a `.freekeybackup` archive into an existing workspace.
public enum RestoreMode: String, Sendable {
    case merge
    case replaceAll
}

/// Manifest stored at `backup_manifest.json` inside `.freekeybackup`.
public struct BackupManifest: Codable, Equatable, Sendable {
    public var backupVersion: Int
    public var appVersion: String
    public var createdAt: Date
    public var presetCount: Int
    public var snippetCount: Int
    public var customPhraseCount: Int
    public var rimePackCount: Int
    public var includesRimePacks: Bool

    public init(
        backupVersion: Int = 1,
        appVersion: String,
        createdAt: Date = Date(),
        presetCount: Int,
        snippetCount: Int,
        customPhraseCount: Int,
        rimePackCount: Int,
        includesRimePacks: Bool
    ) {
        self.backupVersion = backupVersion
        self.appVersion = appVersion
        self.createdAt = createdAt
        self.presetCount = presetCount
        self.snippetCount = snippetCount
        self.customPhraseCount = customPhraseCount
        self.rimePackCount = rimePackCount
        self.includesRimePacks = includesRimePacks
    }
}

/// Counts of items imported or restored by `FullBackupCodec.restoreBackup(...)`.
public struct RestoreSummary: Equatable, Sendable {
    public var importedPresets: Int
    public var importedSnippets: Int
    public var importedCustomPhrases: Int
    public var importedRimePacks: Int

    public init(
        importedPresets: Int,
        importedSnippets: Int,
        importedCustomPhrases: Int,
        importedRimePacks: Int
    ) {
        self.importedPresets = importedPresets
        self.importedSnippets = importedSnippets
        self.importedCustomPhrases = importedCustomPhrases
        self.importedRimePacks = importedRimePacks
    }
}

private struct BackupSchemaProbe: Decodable {
    let schemaVersion: Int
}

/// Offline full-workspace ZIP backup & restore codec (`.freekeybackup`).
/// Strictly excludes `clipboard_history.json` and `heatmap/`.
/// Validates 100% of archive contents in a temporary staging directory before mutating live App Group storage.
public enum FullBackupCodec: Sendable {
    public static let currentBackupVersion = 1
    public static let maxEntryCount = 10_000
    public static let maxBackupBytes: UInt64 = 60 * 1024 * 1024
    public static let maxAssetBytes: UInt64 = 1 * 1024 * 1024
    public static let maxRimePackBytes: UInt64 = 30 * 1024 * 1024

    // MARK: - Export

    @discardableResult
    public static func exportBackup(
        rootDirectory: URL,
        includeRimePacks: Bool,
        appVersion: String,
        to destinationURL: URL
    ) throws -> BackupManifest {
        let fm = FileManager.default
        let presetStore = PresetLibraryStore(rootDirectory: rootDirectory)
        let snippetStore = SnippetStore(rootDirectory: rootDirectory)
        let phraseStore = CustomPhraseStore(rootDirectory: rootDirectory)
        let rimeStore = RimePackStore(rootDirectory: rootDirectory)

        let index = presetStore.loadIndex() ?? PresetLibraryIndex(appliedPresetId: UUID(), applySequence: 0, entries: [])
        var loadedPresets: [(preset: KeyboardPreset, assets: [String: Data])] = []
        var totalBytes: UInt64 = 0

        for summary in index.entries {
            guard let preset = presetStore.loadPreset(id: summary.id) else { continue }
            let cleanPreset = preset.sanitized()
            var assets: [String: Data] = [:]
            let referencedNames = referencedAssetNames(in: cleanPreset)
            let assetsDir = rootDirectory
                .appendingPathComponent("presets/\(summary.id.uuidString)/assets", isDirectory: true)
            for name in referencedNames.sorted() {
                guard PresetPackageCodec.isSafeAssetName(name) else { continue }
                let fileURL = assetsDir.appendingPathComponent(name, isDirectory: false)
                guard let isReg = (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile,
                      isReg,
                      let data = try? Data(contentsOf: fileURL) else {
                    continue
                }
                guard UInt64(data.count) <= maxAssetBytes else {
                    throw FullBackupError.assetTooLarge
                }
                try addBytes(&totalBytes, delta: UInt64(data.count), limit: maxBackupBytes)
                assets[name] = data
            }
            loadedPresets.append((preset: cleanPreset, assets: assets))
        }

        let snippets = snippetStore.loadAll()
        let customPhrases = phraseStore.loadAll()
        let rimeIndex = includeRimePacks ? rimeStore.loadIndex() : nil
        var rimePackFiles: [(packId: UUID, relativePath: String, data: Data)] = []
        var exportedRimePackCount = 0

        if includeRimePacks, let rimeIndex {
            for pack in rimeIndex.packs {
                let packDir = rimeStore.packDirectory(id: pack.id)
                guard fm.fileExists(atPath: packDir.path) else { continue }
                var packBytes: UInt64 = 0
                var collectedForPack: [(String, Data)] = []
                if let enumerator = fm.enumerator(
                    at: packDir,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles]
                ) {
                    let basePath = packDir.standardizedFileURL.path
                    while let fileURL = enumerator.nextObject() as? URL {
                        let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                        if vals?.isSymbolicLink == true { continue }
                        guard vals?.isRegularFile == true else { continue }
                        let fullPath = fileURL.standardizedFileURL.path
                        guard fullPath.hasPrefix(basePath + "/") else { continue }
                        let rel = String(fullPath.dropFirst(basePath.count + 1))
                        guard isSafeRelativeArchivePath(rel), let data = try? Data(contentsOf: fileURL) else { continue }
                        try addBytes(&packBytes, delta: UInt64(data.count), limit: maxRimePackBytes, error: .rimePackTooLarge)
                        try addBytes(&totalBytes, delta: UInt64(data.count), limit: maxBackupBytes)
                        collectedForPack.append((rel, data))
                    }
                }
                if !collectedForPack.isEmpty {
                    exportedRimePackCount += 1
                    for (rel, data) in collectedForPack.sorted(by: { $0.0 < $1.0 }) {
                        rimePackFiles.append((pack.id, rel, data))
                    }
                }
            }
        }

        let manifest = BackupManifest(
            backupVersion: currentBackupVersion,
            appVersion: appVersion,
            createdAt: Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970)),
            presetCount: loadedPresets.count,
            snippetCount: snippets.count,
            customPhraseCount: customPhrases.count,
            rimePackCount: exportedRimePackCount,
            includesRimePacks: includeRimePacks
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let isoEncoder = JSONEncoder()
        isoEncoder.outputFormatting = [.sortedKeys]
        isoEncoder.dateEncodingStrategy = .iso8601

        let manifestData = try isoEncoder.encode(manifest)
        let indexData = try encoder.encode(index)
        let snippetsData = try isoEncoder.encode(snippets)
        let phrasesData = try isoEncoder.encode(customPhrases)
        let rimeIndexData = try rimeIndex.map { try isoEncoder.encode($0) }

        try addBytes(&totalBytes, delta: UInt64(manifestData.count + indexData.count + snippetsData.count + phrasesData.count + (rimeIndexData?.count ?? 0)), limit: maxBackupBytes)

        let parentDir = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let replacementDir = try fm.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: destinationURL,
            create: true
        )
        defer { try? fm.removeItem(at: replacementDir) }
        let tempURL = replacementDir.appendingPathComponent("workspace.freekeybackup", isDirectory: false)

        do {
            let archive = try Archive(url: tempURL, accessMode: .create)
            try writeEntry(path: "backup_manifest.json", data: manifestData, to: archive)
            try writeEntry(path: "library_index.json", data: indexData, to: archive)
            for item in loadedPresets {
                let presetData = try encoder.encode(item.preset)
                try addBytes(&totalBytes, delta: UInt64(presetData.count), limit: maxBackupBytes)
                try writeEntry(path: "presets/\(item.preset.id.uuidString)/preset.json", data: presetData, to: archive)
                for assetName in item.assets.keys.sorted() {
                    try writeEntry(path: "presets/\(item.preset.id.uuidString)/assets/\(assetName)", data: item.assets[assetName]!, to: archive)
                }
            }
            try writeEntry(path: "snippets.json", data: snippetsData, to: archive)
            try writeEntry(path: "custom_phrases.json", data: phrasesData, to: archive)
            if includeRimePacks, let rimeIndexData {
                try writeEntry(path: "rime_packs_index.json", data: rimeIndexData, to: archive)
                for file in rimePackFiles {
                    try writeEntry(path: "rime_packs/\(file.packId.uuidString)/\(file.relativePath)", data: file.data, to: archive)
                }
            }
        } catch let error as FullBackupError {
            throw error
        } catch {
            throw FullBackupError.corruptArchive
        }

        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: destinationURL)
        }

        return manifest
    }

    // MARK: - Inspect

    public static func inspectBackup(at sourceURL: URL) throws -> BackupManifest {
        let archive = try openValidatedArchive(at: sourceURL)
        guard let manifestEntry = archive["backup_manifest.json"], manifestEntry.type == .file else {
            throw FullBackupError.missingManifest
        }
        var data = Data()
        var total: UInt64 = 0
        do {
            _ = try archive.extract(manifestEntry, bufferSize: defaultReadChunkSize, skipCRC32: false) { chunk in
                try addBytes(&total, delta: UInt64(chunk.count), limit: 1 * 1024 * 1024)
                data.append(chunk)
            }
        } catch let error as FullBackupError {
            throw error
        } catch {
            throw FullBackupError.corruptArchive
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest: BackupManifest
        do {
            manifest = try decoder.decode(BackupManifest.self, from: data)
        } catch {
            throw FullBackupError.corruptArchive
        }
        guard manifest.backupVersion == currentBackupVersion else {
            throw FullBackupError.unsupportedBackupVersion
        }
        return manifest
    }

    // MARK: - Restore (Staged & Atomic)

    @discardableResult
    public static func restoreBackup(
        from sourceURL: URL,
        to rootDirectory: URL,
        mode: RestoreMode
    ) throws -> RestoreSummary {
        let archive = try openValidatedArchive(at: sourceURL)
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory
            .appendingPathComponent("freekey-backup-stage-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        var cumulativeBytes: UInt64 = 0
        var rimePackByteCounts: [UUID: UInt64] = [:]

        var manifestData: Data?
        var libraryIndexData: Data?
        var snippetsData: Data?
        var phrasesData: Data?
        var rimeIndexData: Data?
        var presetJSONByID: [UUID: Data] = [:]
        var stagedPresetAssetsByID: [UUID: [String: URL]] = [:]
        var stagedRimePackIDs: Set<UUID> = []

        for entry in archive where entry.type == .file {
            let path = entry.path
            // Privacy guard: ignore any unexpected heatmap or clipboard entries.
            if path.hasPrefix("heatmap/") || path == "clipboard_history.json" {
                continue
            }

            let components = path.split(separator: "/").map(String.init)
            let isPresetAsset = components.count == 4 && components[0] == "presets" && components[2] == "assets"
            let rimePackID: UUID? = (components.count >= 3 && components[0] == "rime_packs") ? UUID(uuidString: components[1]) : nil

            var entryData = Data()
            do {
                _ = try archive.extract(entry, bufferSize: defaultReadChunkSize, skipCRC32: false) { chunk in
                    let chunkLen = UInt64(chunk.count)
                    try addBytes(&cumulativeBytes, delta: chunkLen, limit: maxBackupBytes)

                    if isPresetAsset {
                        let (nextAssetLen, overflow) = UInt64(entryData.count).addingReportingOverflow(chunkLen)
                        if overflow || nextAssetLen > maxAssetBytes {
                            throw FullBackupError.assetTooLarge
                        }
                    }

                    if let packID = rimePackID {
                        var current = rimePackByteCounts[packID] ?? 0
                        try addBytes(&current, delta: chunkLen, limit: maxRimePackBytes, error: .rimePackTooLarge)
                        rimePackByteCounts[packID] = current
                    }

                    entryData.append(chunk)
                }
            } catch let error as FullBackupError {
                throw error
            } catch {
                throw FullBackupError.corruptArchive
            }

            if path == "backup_manifest.json" {
                manifestData = entryData
            } else if path == "library_index.json" {
                libraryIndexData = entryData
            } else if path == "snippets.json" {
                snippetsData = entryData
            } else if path == "custom_phrases.json" {
                phrasesData = entryData
            } else if path == "rime_packs_index.json" {
                rimeIndexData = entryData
            } else if components.count == 3, components[0] == "presets", components[2] == "preset.json",
                      let presetID = UUID(uuidString: components[1]) {
                presetJSONByID[presetID] = entryData
            } else if isPresetAsset,
                      let presetID = UUID(uuidString: components[1]),
                      PresetPackageCodec.isSafeAssetName(components[3]) {
                let assetFile = stagingDir
                    .appendingPathComponent("preset_assets/\(presetID.uuidString)", isDirectory: true)
                    .appendingPathComponent(components[3], isDirectory: false)
                try fm.createDirectory(at: assetFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try entryData.write(to: assetFile, options: .atomic)
                stagedPresetAssetsByID[presetID, default: [:]][components[3]] = assetFile
            } else if let packID = rimePackID {
                let relSubpath = components.dropFirst(2).joined(separator: "/")
                guard isSafeRelativeArchivePath(relSubpath) else {
                    throw FullBackupError.pathTraversalDetected
                }
                let stagedFile = stagingDir
                    .appendingPathComponent("rime_packs/\(packID.uuidString)", isDirectory: true)
                    .appendingPathComponent(relSubpath, isDirectory: false)
                try fm.createDirectory(at: stagedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try entryData.write(to: stagedFile, options: .atomic)
                stagedRimePackIDs.insert(packID)
            }
        }

        // Validate 100% of decoded payloads before touching live rootDirectory.
        guard let manifestData else { throw FullBackupError.missingManifest }
        let isoDecoder = JSONDecoder()
        isoDecoder.dateDecodingStrategy = .iso8601
        let decoder = JSONDecoder()

        let manifest: BackupManifest
        do {
            manifest = try isoDecoder.decode(BackupManifest.self, from: manifestData)
        } catch {
            throw FullBackupError.corruptArchive
        }
        guard manifest.backupVersion == currentBackupVersion else {
            throw FullBackupError.unsupportedBackupVersion
        }

        let backupIndex: PresetLibraryIndex?
        if let libraryIndexData {
            do {
                backupIndex = try decoder.decode(PresetLibraryIndex.self, from: libraryIndexData)
            } catch {
                throw FullBackupError.corruptArchive
            }
        } else {
            backupIndex = nil
        }

        var validatedPresets: [KeyboardPreset] = []
        let orderedPresetIDs: [UUID] = if let backupIndex {
            backupIndex.entries.map(\.id).filter { presetJSONByID[$0] != nil }
                + presetJSONByID.keys.filter { id in !backupIndex.entries.contains(where: { $0.id == id }) }
        } else {
            Array(presetJSONByID.keys)
        }

        for presetID in orderedPresetIDs {
            guard let data = presetJSONByID[presetID] else { continue }
            let probe: BackupSchemaProbe
            do {
                probe = try decoder.decode(BackupSchemaProbe.self, from: data)
            } catch {
                throw FullBackupError.corruptArchive
            }
            guard probe.schemaVersion == KeyboardPreset.currentSchemaVersion else {
                throw FullBackupError.unsupportedPresetSchema
            }
            let decoded: KeyboardPreset
            do {
                decoded = try decoder.decode(KeyboardPreset.self, from: data).sanitized()
            } catch {
                throw FullBackupError.corruptArchive
            }
            guard decoded.id == presetID else {
                throw FullBackupError.corruptArchive
            }
            validatedPresets.append(decoded)
        }

        let validatedSnippets: [SnippetItem]
        if let snippetsData {
            do {
                validatedSnippets = try isoDecoder.decode([SnippetItem].self, from: snippetsData)
            } catch {
                throw FullBackupError.corruptArchive
            }
        } else {
            validatedSnippets = []
        }

        let validatedPhrases: [CustomPhrase]
        if let phrasesData {
            do {
                validatedPhrases = try isoDecoder.decode([CustomPhrase].self, from: phrasesData)
            } catch {
                throw FullBackupError.corruptArchive
            }
        } else {
            validatedPhrases = []
        }

        let validatedRimeIndex: RimePackIndex?
        if let rimeIndexData {
            do {
                validatedRimeIndex = try isoDecoder.decode(RimePackIndex.self, from: rimeIndexData)
            } catch {
                throw FullBackupError.corruptArchive
            }
        } else if manifest.includesRimePacks {
            throw FullBackupError.corruptArchive
        } else {
            validatedRimeIndex = nil
        }

        // Apply validated staging payload to rootDirectory.
        try fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let presetStore = PresetLibraryStore(rootDirectory: rootDirectory)
        let snippetStore = SnippetStore(rootDirectory: rootDirectory)
        let phraseStore = CustomPhraseStore(rootDirectory: rootDirectory)
        let rimeStore = RimePackStore(rootDirectory: rootDirectory)

        switch mode {
        case .merge:
            var importedPresets = 0
            for preset in validatedPresets {
                let assets = try loadStagedAssets(stagedPresetAssetsByID[preset.id] ?? [:])
                if let existing = presetStore.loadPreset(id: preset.id) {
                    if existing == preset {
                        continue
                    }
                    var copy = preset
                    copy.id = UUID()
                    copy.name = "\(preset.name)（恢复）"
                    copy.updatedAt = Date()
                    try presetStore.savePreset(copy, assets: assets)
                    importedPresets += 1
                } else {
                    try presetStore.savePreset(preset, assets: assets)
                    importedPresets += 1
                }
            }

            var currentSnippets = snippetStore.loadAll()
            var snippetKeys = Set(currentSnippets.map { "\($0.title)\u{0000}\($0.content)" })
            var importedSnippets = 0
            for item in validatedSnippets {
                let key = "\(item.title)\u{0000}\(item.content)"
                if !snippetKeys.contains(key) {
                    snippetKeys.insert(key)
                    currentSnippets.append(item.sanitized())
                    importedSnippets += 1
                }
            }
            if importedSnippets > 0 {
                try snippetStore.saveAll(currentSnippets)
            }

            var currentPhrases = phraseStore.loadAll()
            var phraseKeys = Set(currentPhrases.map { "\($0.code)\u{0000}\($0.text)" })
            var importedPhrases = 0
            for item in validatedPhrases {
                let clean = item.sanitized()
                let key = "\(clean.code)\u{0000}\(clean.text)"
                if !clean.code.isEmpty, !clean.text.isEmpty, !phraseKeys.contains(key) {
                    phraseKeys.insert(key)
                    currentPhrases.append(clean)
                    importedPhrases += 1
                }
            }
            if importedPhrases > 0 {
                try phraseStore.saveAll(currentPhrases)
            }

            var importedRimePacks = 0
            if let validatedRimeIndex {
                let existingPackIDs = Set(rimeStore.loadIndex().packs.map(\.id))
                for summary in validatedRimeIndex.packs {
                    guard !existingPackIDs.contains(summary.id), stagedRimePackIDs.contains(summary.id) else {
                        continue
                    }
                    let stagedPackDir = stagingDir.appendingPathComponent("rime_packs/\(summary.id.uuidString)", isDirectory: true)
                    _ = try rimeStore.registerCompiledPack(summary, stagingDirectory: stagedPackDir)
                    importedRimePacks += 1
                }
            }

            return RestoreSummary(
                importedPresets: importedPresets,
                importedSnippets: importedSnippets,
                importedCustomPhrases: importedPhrases,
                importedRimePacks: importedRimePacks
            )

        case .replaceAll:
            let previousSequence = presetStore.loadIndex()?.applySequence ?? 0
            // Build complete replacement workspace on the same volume before touching live files.
            let nextStageDir = rootDirectory.appendingPathComponent(".restore-next-\(UUID().uuidString)", isDirectory: true)
            let rollbackDir = rootDirectory.appendingPathComponent(".restore-rollback-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: nextStageDir, withIntermediateDirectories: true)
            defer {
                try? fm.removeItem(at: nextStageDir)
                try? fm.removeItem(at: rollbackDir)
            }

            let stagedPresetStore = PresetLibraryStore(rootDirectory: nextStageDir)
            let stagedSnippetStore = SnippetStore(rootDirectory: nextStageDir)
            let stagedPhraseStore = CustomPhraseStore(rootDirectory: nextStageDir)
            let stagedRimeStore = RimePackStore(rootDirectory: nextStageDir)

            try fm.createDirectory(at: nextStageDir.appendingPathComponent("presets", isDirectory: true), withIntermediateDirectories: true)
            for preset in validatedPresets {
                let assets = try loadStagedAssets(stagedPresetAssetsByID[preset.id] ?? [:])
                try stagedPresetStore.savePreset(preset, assets: assets)
            }

            // Bump applySequence so Keyboard Extension detects the restored workspace immediately.
            let targetAppliedID: UUID = {
                if let wanted = backupIndex?.appliedPresetId, validatedPresets.contains(where: { $0.id == wanted }) {
                    return wanted
                }
                return validatedPresets.first?.id ?? UUID()
            }()
            let newIndex = PresetLibraryIndex(
                appliedPresetId: targetAppliedID,
                applySequence: max(previousSequence, backupIndex?.applySequence ?? 0) &+ 1,
                entries: validatedPresets.map { PresetSummary(id: $0.id, name: $0.name, updatedAt: $0.updatedAt) }
            )
            let indexEncoder = JSONEncoder()
            indexEncoder.outputFormatting = [.sortedKeys]
            let stagedIndexData = try indexEncoder.encode(newIndex)
            try stagedIndexData.write(
                to: nextStageDir.appendingPathComponent("library_index.json", isDirectory: false),
                options: .atomic
            )

            try stagedSnippetStore.saveAll(validatedSnippets)
            try stagedPhraseStore.saveAll(validatedPhrases)

            var importedRimePacks = 0
            if manifest.includesRimePacks, let validatedRimeIndex {
                try fm.createDirectory(at: stagedRimeStore.rimeCustomDirectory, withIntermediateDirectories: true)
                for summary in validatedRimeIndex.packs where stagedRimePackIDs.contains(summary.id) {
                    let stagedPackDir = stagingDir.appendingPathComponent("rime_packs/\(summary.id.uuidString)", isDirectory: true)
                    _ = try stagedRimeStore.registerCompiledPack(summary, stagingDirectory: stagedPackDir)
                    importedRimePacks += 1
                }
                if let activePack = validatedRimeIndex.activePackId, stagedRimePackIDs.contains(activePack) {
                    _ = try stagedRimeStore.setActivePack(id: activePack)
                } else {
                    _ = try stagedRimeStore.setActiveBuiltinSchema(validatedRimeIndex.activeBuiltinSchemaId)
                }
                let safeQuickSlots = validatedRimeIndex.quickSlots.filter { slot in
                    switch slot {
                    case .builtin:
                        return true
                    case .external(let packId):
                        return stagedRimePackIDs.contains(packId)
                    }
                }
                if !safeQuickSlots.isEmpty {
                    _ = try stagedRimeStore.setQuickSlots(safeQuickSlots)
                }
            }

            // Swap staged items into rootDirectory with rollback on any error.
            // Swap `presets` before `library_index.json` so concurrent readers never observe missing preset folders.
            var managedNames = ["presets", "library_index.json", "snippets.json", "custom_phrases.json"]
            if manifest.includesRimePacks {
                managedNames.append("rime_custom")
            }

            try fm.createDirectory(at: rollbackDir, withIntermediateDirectories: true)
            var swapped: [(name: String, hadOriginal: Bool)] = []
            do {
                for name in managedNames {
                    let liveURL = rootDirectory.appendingPathComponent(name)
                    let stagedURL = nextStageDir.appendingPathComponent(name)
                    let backupURL = rollbackDir.appendingPathComponent(name)
                    let hadOriginal = fm.fileExists(atPath: liveURL.path)
                    if hadOriginal {
                        try fm.moveItem(at: liveURL, to: backupURL)
                    }
                    swapped.append((name: name, hadOriginal: hadOriginal))
                    if fm.fileExists(atPath: stagedURL.path) {
                        try fm.moveItem(at: stagedURL, to: liveURL)
                    }
                }
            } catch {
                // Roll back in reverse order so live workspace remains intact.
                for entry in swapped.reversed() {
                    let liveURL = rootDirectory.appendingPathComponent(entry.name)
                    let backupURL = rollbackDir.appendingPathComponent(entry.name)
                    if fm.fileExists(atPath: liveURL.path) {
                        try? fm.removeItem(at: liveURL)
                    }
                    if entry.hadOriginal && fm.fileExists(atPath: backupURL.path) {
                        try? fm.moveItem(at: backupURL, to: liveURL)
                    }
                }
                throw error
            }

            return RestoreSummary(
                importedPresets: validatedPresets.count,
                importedSnippets: validatedSnippets.count,
                importedCustomPhrases: validatedPhrases.count,
                importedRimePacks: importedRimePacks
            )
        }
    }

    // MARK: - Validation & ZIP Helpers

    private static func openValidatedArchive(at sourceURL: URL) throws -> Archive {
        let archive: Archive
        do {
            archive = try Archive(url: sourceURL, accessMode: .read)
        } catch {
            throw FullBackupError.corruptArchive
        }
        var entryCount = 0
        for entry in archive {
            entryCount += 1
            if entryCount > maxEntryCount {
                throw FullBackupError.archiveTooLarge
            }
            guard isSafeRelativeArchivePath(entry.path) else {
                throw FullBackupError.pathTraversalDetected
            }
            if entry.type == .symlink {
                throw FullBackupError.pathTraversalDetected
            }
        }
        return archive
    }

    private static func isSafeRelativeArchivePath(_ path: String) -> Bool {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\\"),
              !path.contains("\0") else {
            return false
        }
        let normalized = path.hasSuffix("/") ? String(path.dropLast()) : path
        guard !normalized.isEmpty else { return false }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: false)
        return !components.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    private static func referencedAssetNames(in preset: KeyboardPreset) -> Set<String> {
        var names: Set<String> = []
        for palette in [preset.skin.light, preset.skin.dark] {
            if case let .image(assetName, _, _, _) = palette.background, !assetName.isEmpty {
                names.insert(assetName)
            }
            if let texture = palette.keyStyle.textureAssetName, !texture.isEmpty {
                names.insert(texture)
            }
            if let texture = palette.specialKeyStyle.textureAssetName, !texture.isEmpty {
                names.insert(texture)
            }
        }
        for layer in preset.layers.values {
            for key in layer.keys {
                if let texture = key.styleOverride?.textureAssetName, !texture.isEmpty {
                    names.insert(texture)
                }
            }
        }
        return names
    }

    private static func loadStagedAssets(_ map: [String: URL]) throws -> [String: Data] {
        var loaded: [String: Data] = [:]
        for (name, url) in map {
            loaded[name] = try Data(contentsOf: url)
        }
        return loaded
    }

    private static func addBytes(
        _ total: inout UInt64,
        delta: UInt64,
        limit: UInt64,
        error: FullBackupError = .archiveTooLarge
    ) throws {
        let (next, overflow) = total.addingReportingOverflow(delta)
        if overflow || next > limit {
            throw error
        }
        total = next
    }

    private static func writeEntry(path: String, data: Data, to archive: Archive) throws {
        try archive.addEntry(
            with: path,
            type: .file,
            uncompressedSize: Int64(data.count),
            compressionMethod: .deflate
        ) { position, size in
            let start = Int(position)
            let end = min(start + size, data.count)
            guard start < end else { return Data() }
            return data.subdata(in: start..<end)
        }
    }
}
