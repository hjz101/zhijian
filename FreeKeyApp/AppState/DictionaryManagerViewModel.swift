import Foundation
import InputEngine
import KeyboardCore
import Observation

/// Manages built-in and imported external Rime dictionary/schema packs in App Group storage.
@MainActor
@Observable
final class DictionaryManagerViewModel {
    private let store: RimePackStore

    private(set) var packs: [RimePackSummary] = []
    private(set) var activePackId: UUID?
    private(set) var activeBuiltinSchemaId: String = BuiltinRimeSchema.pinyin.rawValue
    private(set) var quickSlots: [RimeSchemaSlot] = RimeSchemaSlot.defaultSlots
    private(set) var isImporting: Bool = false
    var lastErrorMessage: String?
    var lastSuccessMessage: String?

    init(store: RimePackStore) {
        self.store = store
        reload()
    }

    convenience init() {
        self.init(store: RimePackStore(rootDirectory: PresetGalleryStore.defaultStorageRootURL()))
    }

    func reload() {
        let index = store.loadIndex()
        packs = index.packs
        activePackId = index.activePackId
        activeBuiltinSchemaId = index.activeBuiltinSchemaId
        quickSlots = index.quickSlots
    }

    func activate(id: UUID?) {
        do {
            lastErrorMessage = nil
            let index = try store.setActivePack(id: id)
            packs = index.packs
            activePackId = index.activePackId
            activeBuiltinSchemaId = index.activeBuiltinSchemaId
            quickSlots = index.quickSlots
        } catch {
            lastErrorMessage = "切换词库失败：\(error.localizedDescription)"
        }
    }

    func activateBuiltinSchema(_ schema: BuiltinRimeSchema) {
        do {
            lastErrorMessage = nil
            let index = try store.setActiveBuiltinSchema(schema.rawValue)
            packs = index.packs
            activePackId = index.activePackId
            activeBuiltinSchemaId = index.activeBuiltinSchemaId
            quickSlots = index.quickSlots
        } catch {
            lastErrorMessage = "切换内置方案失败：\(error.localizedDescription)"
        }
    }

    func toggleQuickSlot(_ slot: RimeSchemaSlot) {
        var updated = quickSlots
        if let existingIdx = updated.firstIndex(of: slot) {
            guard updated.count > 1 else {
                lastErrorMessage = "至少保留 1 个快捷轮切方案。"
                return
            }
            updated.remove(at: existingIdx)
        } else {
            guard updated.count < 3 else {
                lastErrorMessage = "快捷轮切槽位最多支持 3 个方案，请先取消一个再添加。"
                return
            }
            updated.append(slot)
        }
        do {
            lastErrorMessage = nil
            let index = try store.setQuickSlots(updated)
            quickSlots = index.quickSlots
        } catch {
            lastErrorMessage = "保存快捷槽位失败：\(error.localizedDescription)"
        }
    }

    func delete(id: UUID) {
        do {
            lastErrorMessage = nil
            let index = try store.deletePack(id: id)
            packs = index.packs
            activePackId = index.activePackId
            activeBuiltinSchemaId = index.activeBuiltinSchemaId
            quickSlots = index.quickSlots
        } catch {
            lastErrorMessage = "删除词库失败：\(error.localizedDescription)"
        }
    }

    func importPack(from sourceURL: URL, displayName: String? = nil) async {
        guard !isImporting else { return }
        isImporting = true
        lastErrorMessage = nil
        lastSuccessMessage = nil
        defer { isImporting = false }

        // Copy security-scoped file into a temporary staging URL immediately, then compile off main actor.
        let stagedFileURL: URL
        do {
            let didStart = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if didStart {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }
            let fm = FileManager.default
            if let fileSize = try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               Int64(fileSize) > RimePackImporter.maxUnzippedBytes {
                lastErrorMessage = Self.localizedMessage(for: RimePackImportError.archiveTooLarge)
                return
            }
            let tempDir = fm.temporaryDirectory
                .appendingPathComponent("freekey-import-copy-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let target = tempDir.appendingPathComponent(sourceURL.lastPathComponent)
            try fm.copyItem(at: sourceURL, to: target)
            stagedFileURL = target
        } catch {
            lastErrorMessage = "读取文件失败：\(error.localizedDescription)"
            return
        }

        let storeRef = store
        let baseDictURL = Self.bundledBasePinyinTableURL()
        do {
            let summary = try await Task.detached(priority: .userInitiated) {
                defer {
                    try? FileManager.default.removeItem(at: stagedFileURL.deletingLastPathComponent())
                }
                return try RimePackImporter.importPack(
                    from: stagedFileURL,
                    displayName: displayName,
                    baseDictURL: baseDictURL,
                    into: storeRef
                )
            }.value
            reload()
            lastSuccessMessage = "已导入并编译「\(summary.name)」（\(Self.formatBytes(summary.compiledSizeBytes))），点击即可启用。"
        } catch {
            reload()
            lastErrorMessage = Self.localizedMessage(for: error)
        }
    }

    static func bundledBasePinyinTableURL() -> URL? {
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else { return nil }
        let candidate = plugInsURL
            .appendingPathComponent("FreeKeyExtension.appex/RimeData/freekey_pinyin.table.bin", isDirectory: false)
        return FileManager.default.fileExists(atPath: candidate.path) ? candidate : nil
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576.0
        if mb >= 1.0 {
            return String(format: "%.2f MB", mb)
        }
        let kb = Double(bytes) / 1024.0
        return String(format: "%.0f KB", max(1.0, kb))
    }

    private static func localizedMessage(for error: Error) -> String {
        if let importError = error as? RimePackImportError {
            switch importError {
            case .archiveTooLarge:
                return "词库压缩包解压体积超过 30 MB 上限，请精简后再导入。"
            case .pathTraversalDetected:
                return "词库包包含不安全的路径或符号链接，已拒绝导入。"
            case .missingSchemaOrDict:
                return "未在文件中找到有效词条、.schema.yaml 或 .dict.yaml。"
            case let .compileFailed(detail):
                return "Rime 词库编译失败：\(detail)"
            case .compiledPackTooLarge:
                return "编译后的词库超过 20 MB 安全内存上限，请换用更精简的方案。"
            case .probeProducedNoCandidates:
                return "词库编译完成但未能产出任何候选词，已自动取消导入。"
            case .corruptArchive:
                return "仅支持合法的 .zip Rime 方案包、.dict.yaml 或 .txt 细胞词库文件。"
            }
        }
        return "导入词库失败：\(error.localizedDescription)"
    }
}
