import Foundation

/// Lightweight metadata entry listed in `library_index.json`.
public struct PresetSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var updatedAt: Date

    public init(id: UUID, name: String, updatedAt: Date) {
        self.id = id
        self.name = name
        self.updatedAt = updatedAt
    }
}

/// Shared App Group index synchronized between the host app (writer) and keyboard extension (reader).
public struct PresetLibraryIndex: Codable, Hashable, Sendable {
    public var appliedPresetId: UUID
    public var applySequence: UInt64
    public var entries: [PresetSummary]

    public init(
        appliedPresetId: UUID,
        applySequence: UInt64 = 0,
        entries: [PresetSummary] = []
    ) {
        self.appliedPresetId = appliedPresetId
        self.applySequence = applySequence
        self.entries = entries
    }
}

/// Atomic file-system store managing `library_index.json`, `presets/<uuid>/preset.json`, and assets.
public struct PresetLibraryStore: Sendable {
    public let rootDirectory: URL

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
    }

    public func loadIndex() -> PresetLibraryIndex? {
        guard let data = try? Data(contentsOf: indexURL) else {
            return nil
        }
        return try? JSONDecoder().decode(PresetLibraryIndex.self, from: data)
    }

    public func loadPreset(id: UUID) -> KeyboardPreset? {
        let url = presetFileURL(for: id)
        guard let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(KeyboardPreset.self, from: data)
    }

    public func assetURL(presetId: UUID, assetName: String) -> URL {
        let safeName = PresetPackageCodec.isSafeAssetName(assetName) ? assetName : "_invalid_asset"
        return assetsDirectory(for: presetId).appendingPathComponent(safeName, isDirectory: false)
    }

    /// Saves a preset and any provided assets atomically, then updates `library_index.json`.
    public func savePreset(_ preset: KeyboardPreset, assets: [String: Data] = [:]) throws {
        for assetName in assets.keys {
            guard PresetPackageCodec.isSafeAssetName(assetName) else {
                throw KBPackError.pathTraversalDetected
            }
        }

        let cleanPreset = preset.sanitized()
        let fileManager = FileManager.default
        let assetsDir = assetsDirectory(for: cleanPreset.id)
        try fileManager.createDirectory(at: assetsDir, withIntermediateDirectories: true)

        for (assetName, assetData) in assets {
            let targetURL = assetURL(presetId: cleanPreset.id, assetName: assetName)
            try assetData.write(to: targetURL, options: .atomic)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let presetData = try encoder.encode(cleanPreset)
        try presetData.write(to: presetFileURL(for: cleanPreset.id), options: .atomic)

        let summary = PresetSummary(
            id: cleanPreset.id,
            name: cleanPreset.name,
            updatedAt: cleanPreset.updatedAt
        )

        var nextIndex: PresetLibraryIndex
        if var existing = loadIndex() {
            if let existingIdx = existing.entries.firstIndex(where: { $0.id == cleanPreset.id }) {
                existing.entries[existingIdx] = summary
            } else {
                existing.entries.append(summary)
            }
            if !existing.entries.contains(where: { $0.id == existing.appliedPresetId }) {
                existing.appliedPresetId = cleanPreset.id
            }
            nextIndex = existing
        } else {
            nextIndex = PresetLibraryIndex(
                appliedPresetId: cleanPreset.id,
                applySequence: 1,
                entries: [summary]
            )
        }

        try writeIndex(nextIndex, encoder: encoder)
    }

    /// Updates `library_index.json` atomically first, then removes the preset directory and any orphans.
    public func deletePreset(id: UUID) throws {
        let fileManager = FileManager.default
        let targetDir = presetDirectory(for: id)

        if var index = loadIndex() {
            index.entries.removeAll { $0.id == id }
            if index.appliedPresetId == id {
                index.appliedPresetId = index.entries.first?.id ?? id
            }
            // Write index before deleting files so readers never observe a missing preset directory.
            try writeIndex(index)
            if fileManager.fileExists(atPath: targetDir.path) {
                try fileManager.removeItem(at: targetDir)
            }
            removeOrphanDirectories(keeping: Set(index.entries.map { $0.id.uuidString }))
        } else if fileManager.fileExists(atPath: targetDir.path) {
            try fileManager.removeItem(at: targetDir)
        }
    }

    /// Marks `id` as the host app's applied preset, increments `applySequence`, and updates `library_index.json`.
    @discardableResult
    public func applyPreset(id: UUID) throws -> PresetLibraryIndex {
        guard let preset = loadPreset(id: id) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: presetFileURL(for: id).path])
        }

        var index = loadIndex() ?? PresetLibraryIndex(
            appliedPresetId: id,
            applySequence: 0,
            entries: [PresetSummary(id: preset.id, name: preset.name, updatedAt: preset.updatedAt)]
        )

        if !index.entries.contains(where: { $0.id == id }) {
            index.entries.append(PresetSummary(id: preset.id, name: preset.name, updatedAt: preset.updatedAt))
        }

        index.appliedPresetId = id
        index.applySequence &+= 1
        try writeIndex(index)
        return index
    }

    // MARK: - Paths & Persistence

    private var indexURL: URL {
        rootDirectory.appendingPathComponent("library_index.json", isDirectory: false)
    }

    private var presetsRootDirectory: URL {
        rootDirectory.appendingPathComponent("presets", isDirectory: true)
    }

    private func presetDirectory(for id: UUID) -> URL {
        presetsRootDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func presetFileURL(for id: UUID) -> URL {
        presetDirectory(for: id).appendingPathComponent("preset.json", isDirectory: false)
    }

    private func assetsDirectory(for id: UUID) -> URL {
        presetDirectory(for: id).appendingPathComponent("assets", isDirectory: true)
    }

    private func writeIndex(_ index: PresetLibraryIndex, encoder: JSONEncoder = JSONEncoder()) throws {
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        let data = try encoder.encode(index)
        try data.write(to: indexURL, options: .atomic)
    }

    private func removeOrphanDirectories(keeping validIDStrings: Set<String>) {
        let fileManager = FileManager.default
        guard let contents = try? fileManager.contentsOfDirectory(
            at: presetsRootDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for item in contents {
            let folderName = item.lastPathComponent
            guard UUID(uuidString: folderName) != nil, !validIDStrings.contains(folderName) else {
                continue
            }
            try? fileManager.removeItem(at: item)
        }
    }
}

/// Arbitrates between the host app's `applySequence` and the keyboard extension's local preset selection.
public enum PresetSelectionArbitrator: Sendable {
    public static func resolveActivePresetID(
        index: PresetLibraryIndex,
        extensionSelectedId: UUID?,
        lastSeenApplySequence: UInt64
    ) -> (activeId: UUID, updatedSeenSequence: UInt64) {
        let entryIDs = Set(index.entries.map(\.id))

        if index.applySequence > lastSeenApplySequence {
            let active = entryIDs.contains(index.appliedPresetId)
                ? index.appliedPresetId
                : (index.entries.first?.id ?? index.appliedPresetId)
            return (activeId: active, updatedSeenSequence: index.applySequence)
        }

        if let extensionSelectedId, entryIDs.contains(extensionSelectedId) {
            return (activeId: extensionSelectedId, updatedSeenSequence: lastSeenApplySequence)
        }

        let fallback = entryIDs.contains(index.appliedPresetId)
            ? index.appliedPresetId
            : (index.entries.first?.id ?? index.appliedPresetId)
        return (activeId: fallback, updatedSeenSequence: lastSeenApplySequence)
    }
}
