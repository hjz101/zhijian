import Foundation
import KeyboardCore
import Observation
import UniformTypeIdentifiers

extension UTType {
    static let kbpack = UTType(exportedAs: "com.freekey.kbpack")
}

/// Manages the user's keyboard preset library, App Group sync, and `.kbpack` sharing/import.
@MainActor
@Observable
final class PresetGalleryStore {
    static let appGroupIdentifier = "group.com.freekey.app"

    private let libraryStore: PresetLibraryStore

    private(set) var presets: [KeyboardPreset] = []
    private(set) var appliedPresetId: UUID?
    var lastErrorMessage: String?
    var lastImportedPresetName: String?

    init(libraryStore: PresetLibraryStore) {
        self.libraryStore = libraryStore
        seedIfNeededAndReload()
    }

    convenience init() {
        self.init(libraryStore: PresetLibraryStore(rootDirectory: Self.defaultStorageRootURL()))
    }

    static func defaultStorageRootURL() -> URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupIdentifier
        ) {
            return groupURL
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("FreeKeyPresets", isDirectory: true)
    }

    private func seedIfNeededAndReload() {
        let existingIndex = libraryStore.loadIndex()
        if existingIndex == nil || existingIndex?.entries.isEmpty == true {
            do {
                for template in StarterTemplates.all {
                    try libraryStore.savePreset(template)
                }
                try libraryStore.applyPreset(id: StarterTemplates.standard26Key().id)
            } catch {
                lastErrorMessage = Self.localizedErrorMessage(for: error)
            }
        }
        reloadFromStore()
    }

    func reloadFromStore() {
        guard let index = libraryStore.loadIndex() else {
            presets = []
            appliedPresetId = nil
            return
        }
        let loaded = index.entries.compactMap { libraryStore.loadPreset(id: $0.id) }
        presets = loaded
        if loaded.contains(where: { $0.id == index.appliedPresetId }) {
            appliedPresetId = index.appliedPresetId
        } else {
            appliedPresetId = loaded.first?.id
        }
    }

    @discardableResult
    func createFromTemplate(_ template: KeyboardPreset) -> KeyboardPreset {
        var draft = template
        draft.id = UUID()
        draft.name = uniqueCopyName(baseName: template.name)
        draft.updatedAt = Date()
        let assets = collectReferencedAssets(for: template)
        saveAndSync(draft, assets: assets)
        return presets.first(where: { $0.id == draft.id }) ?? draft
    }

    @discardableResult
    func duplicate(id: UUID) -> KeyboardPreset? {
        guard let source = presets.first(where: { $0.id == id }) ?? libraryStore.loadPreset(id: id) else {
            return nil
        }
        var copy = source
        copy.id = UUID()
        copy.name = uniqueCopyName(baseName: source.name)
        copy.updatedAt = Date()
        let assets = collectReferencedAssets(for: source)
        saveAndSync(copy, assets: assets)
        return presets.first(where: { $0.id == copy.id }) ?? copy
    }

    func rename(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var target = presets.first(where: { $0.id == id }) ?? libraryStore.loadPreset(id: id) else {
            return
        }
        target.name = trimmed
        target.updatedAt = Date()
        saveAndSync(target)
    }

    func delete(id: UUID) {
        do {
            lastErrorMessage = nil
            try libraryStore.deletePreset(id: id)
            reloadFromStore()
        } catch {
            lastErrorMessage = "删除方案失败：\(error.localizedDescription)"
        }
    }

    func saveAndSync(_ preset: KeyboardPreset, assets: [String: Data] = [:]) {
        do {
            lastErrorMessage = nil
            var updated = preset
            updated.updatedAt = Date()
            try libraryStore.savePreset(updated, assets: assets)
            reloadFromStore()
        } catch {
            lastErrorMessage = Self.localizedErrorMessage(for: error)
        }
    }

    func apply(id: UUID) {
        do {
            lastErrorMessage = nil
            _ = try libraryStore.applyPreset(id: id)
            reloadFromStore()
        } catch {
            lastErrorMessage = "应用方案失败：\(error.localizedDescription)"
        }
    }

    func exportKBPack(id: UUID) throws -> URL {
        lastErrorMessage = nil
        guard let preset = presets.first(where: { $0.id == id }) ?? libraryStore.loadPreset(id: id) else {
            let error = CocoaError(.fileNoSuchFile)
            lastErrorMessage = "找不到要导出的方案。"
            throw error
        }

        let assets = collectReferencedAssets(for: preset)
        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FreeKeyExports", isDirectory: true)
        let destinationURL = exportDir
            .appendingPathComponent("\(sanitizedFileStem(from: preset.name)).kbpack", isDirectory: false)

        do {
            try PresetPackageCodec.export(preset: preset, assets: assets, to: destinationURL)
            return destinationURL
        } catch {
            lastErrorMessage = Self.localizedErrorMessage(for: error)
            throw error
        }
    }

    @discardableResult
    func importKBPack(from url: URL) throws -> KeyboardPreset {
        lastErrorMessage = nil
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let bundle = try PresetPackageCodec.importPackage(from: url)
            var imported = bundle.preset
            // Always assign a fresh UUID so importing a shared pack never overwrites an existing preset.
            imported.id = UUID()
            imported.updatedAt = Date()
            try libraryStore.savePreset(imported, assets: bundle.assets)
            reloadFromStore()
            let saved = presets.first(where: { $0.id == imported.id }) ?? imported
            lastImportedPresetName = saved.name
            return saved
        } catch {
            lastErrorMessage = Self.localizedErrorMessage(for: error)
            throw error
        }
    }

    func assetURL(presetId: UUID, assetName: String) -> URL {
        libraryStore.assetURL(presetId: presetId, assetName: assetName)
    }

    // MARK: - Helpers

    private func collectReferencedAssets(for preset: KeyboardPreset) -> [String: Data] {
        var assetNames = Set<String>()
        for palette in [preset.skin.light, preset.skin.dark] {
            if case let .image(assetName, _, _, _) = palette.background, !assetName.isEmpty {
                assetNames.insert(assetName)
            }
            if let normalTex = palette.keyStyle.textureAssetName, !normalTex.isEmpty {
                assetNames.insert(normalTex)
            }
            if let specialTex = palette.specialKeyStyle.textureAssetName, !specialTex.isEmpty {
                assetNames.insert(specialTex)
            }
        }
        for layer in preset.layers.values {
            for key in layer.keys {
                if let keyTex = key.styleOverride?.textureAssetName, !keyTex.isEmpty {
                    assetNames.insert(keyTex)
                }
            }
        }
        var collected: [String: Data] = [:]
        for assetName in assetNames {
            let url = libraryStore.assetURL(presetId: preset.id, assetName: assetName)
            if let data = try? Data(contentsOf: url) {
                collected[assetName] = data
            }
        }
        return collected
    }

    private func uniqueCopyName(baseName: String) -> String {
        let existingNames = Set(presets.map(\.name))
        let candidate = "\(baseName) 副本"
        if !existingNames.contains(candidate) {
            return candidate
        }
        var suffix = 2
        while existingNames.contains("\(candidate) \(suffix)") {
            suffix += 1
        }
        return "\(candidate) \(suffix)"
    }

    private func sanitizedFileStem(from name: String) -> String {
        let invalidCharacters = CharacterSet(charactersIn: "/\\:\0")
        let cleaned = name
            .components(separatedBy: invalidCharacters)
            .joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "FreeKeyPreset" : cleaned
    }

    private static func localizedErrorMessage(for error: Error) -> String {
        if let kbError = error as? KBPackError {
            switch kbError {
            case .archiveTooLarge:
                return "方案包解压后超过 5 MB 上限，无法导入。"
            case .assetTooLarge:
                return "方案包内的背景图片超过 1 MB 上限，无法导入或导出。"
            case .pathTraversalDetected:
                return "方案包包含不安全的路径或符号链接，已拒绝操作。"
            case .missingManifestOrPreset:
                return "方案包缺少必要配置文件（manifest.json 或 preset.json），无法识别。"
            case .unsupportedSchemaVersion:
                return "该方案包版本不受当前 FreeKey 支持，请更新应用后重试。"
            case .corruptArchive:
                return "方案包文件已损坏或格式不正确，无法读取。"
            }
        }
        return "处理方案包失败：\(error.localizedDescription)"
    }
}
