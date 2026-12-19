import Foundation

/// Metadata describing one precompiled external Rime dictionary/schema pack in App Group storage.
public struct RimePackSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var schemaId: String
    public var compiledSizeBytes: Int64
    public var importedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        schemaId: String,
        compiledSizeBytes: Int64,
        importedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.schemaId = schemaId
        self.compiledSizeBytes = compiledSizeBytes
        self.importedAt = importedAt
    }
}

/// Built-in MIT Rime schemas sharing the single compiled `freekey_pinyin.table.bin`.
public enum BuiltinRimeSchema: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case pinyin = "freekey_pinyin"
    case xiaohe = "freekey_xiaohe"
    case ziranma = "freekey_ziranma"
    case t9 = "freekey_t9"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pinyin: return "自由全拼"
        case .xiaohe: return "小鹤双拼"
        case .ziranma: return "自然码双拼"
        case .t9: return "九宫格 9 键"
        }
    }

    public var subtitle: String {
        switch self {
        case .pinyin: return "6.5 万高频简体全拼（默认）"
        case .xiaohe: return "双拼 · 共享内置 6.5 万高频词库"
        case .ziranma: return "双拼 · 共享内置 6.5 万高频词库"
        case .t9: return "9 键数字拼音 · 适配九宫格模板"
        }
    }
}

/// One slot in the user's quick-cycle Rime schema bar (up to 3 slots).
public enum RimeSchemaSlot: Codable, Hashable, Sendable, Identifiable {
    case builtin(schemaId: String, name: String)
    case external(packId: UUID)

    public var id: String {
        switch self {
        case let .builtin(schemaId, _): return "builtin:\(schemaId)"
        case let .external(packId): return "external:\(packId.uuidString)"
        }
    }

    public static let defaultSlots: [RimeSchemaSlot] = [
        .builtin(schemaId: BuiltinRimeSchema.pinyin.rawValue, name: BuiltinRimeSchema.pinyin.displayName),
        .builtin(schemaId: BuiltinRimeSchema.xiaohe.rawValue, name: BuiltinRimeSchema.xiaohe.displayName),
        .builtin(schemaId: BuiltinRimeSchema.t9.rawValue, name: BuiltinRimeSchema.t9.displayName),
    ]
}

/// Atomic index stored at `AppGroup/rime_custom/rime_index.json`.
/// `activePackId == nil` selects `activeBuiltinSchemaId` from the built-in MIT schemas.
public struct RimePackIndex: Codable, Hashable, Sendable {
    public var activePackId: UUID?
    public var activeBuiltinSchemaId: String
    public var quickSlots: [RimeSchemaSlot]
    public var version: UInt64
    public var packs: [RimePackSummary]

    public init(
        activePackId: UUID? = nil,
        activeBuiltinSchemaId: String = BuiltinRimeSchema.pinyin.rawValue,
        quickSlots: [RimeSchemaSlot] = RimeSchemaSlot.defaultSlots,
        version: UInt64 = 0,
        packs: [RimePackSummary] = []
    ) {
        self.activePackId = activePackId
        self.activeBuiltinSchemaId = activeBuiltinSchemaId
        self.quickSlots = quickSlots
        self.version = version
        self.packs = packs
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.activePackId = try container.decodeIfPresent(UUID.self, forKey: .activePackId)
        let builtin = try container.decodeIfPresent(String.self, forKey: .activeBuiltinSchemaId)
        self.activeBuiltinSchemaId = (builtin?.isEmpty == false) ? builtin! : BuiltinRimeSchema.pinyin.rawValue
        let slots = try container.decodeIfPresent([RimeSchemaSlot].self, forKey: .quickSlots)
        self.quickSlots = (slots?.isEmpty == false) ? slots! : RimeSchemaSlot.defaultSlots
        self.version = try container.decodeIfPresent(UInt64.self, forKey: .version) ?? 0
        self.packs = try container.decodeIfPresent([RimePackSummary].self, forKey: .packs) ?? []
    }
}

/// App Group store for compiled external Rime packs (`rime_custom/`).
/// Main App writes atomically (index-first on delete); Keyboard Extension reads strictly read-only.
public final class RimePackStore: Sendable {
    public static let maxCompiledPackBytes: Int64 = 20 * 1024 * 1024

    public let rootDirectory: URL
    public let rimeCustomDirectory: URL
    public let indexFileURL: URL

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
        self.rimeCustomDirectory = rootDirectory.appendingPathComponent("rime_custom", isDirectory: true)
        self.indexFileURL = rimeCustomDirectory.appendingPathComponent("rime_index.json", isDirectory: false)
    }

    public func packDirectory(id: UUID) -> URL {
        rimeCustomDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func loadIndex() -> RimePackIndex {
        guard let data = try? Data(contentsOf: indexFileURL),
              let index = try? makeDecoder().decode(RimePackIndex.self, from: data) else {
            return RimePackIndex()
        }
        return index
    }

    /// Moves a verified precompiled staging directory into `rime_custom/<id>/` and updates `rime_index.json` atomically.
    @discardableResult
    public func registerCompiledPack(
        _ summary: RimePackSummary,
        stagingDirectory: URL
    ) throws -> RimePackIndex {
        let fm = FileManager.default
        try fm.createDirectory(at: rimeCustomDirectory, withIntermediateDirectories: true)

        let destination = packDirectory(id: summary.id)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: stagingDirectory, to: destination)

        var index = loadIndex()
        index.packs.removeAll { $0.id == summary.id }
        index.packs.insert(summary, at: 0)
        index.version &+= 1
        try writeIndex(index)
        return index
    }

    @discardableResult
    public func setActivePack(id: UUID?) throws -> RimePackIndex {
        var index = loadIndex()
        if let id, !index.packs.contains(where: { $0.id == id }) {
            index.activePackId = nil
        } else {
            index.activePackId = id
        }
        index.version &+= 1
        try writeIndex(index)
        return index
    }

    @discardableResult
    public func setActiveBuiltinSchema(_ schemaId: String) throws -> RimePackIndex {
        var index = loadIndex()
        let cleaned = schemaId.trimmingCharacters(in: .whitespacesAndNewlines)
        index.activePackId = nil
        index.activeBuiltinSchemaId = cleaned.isEmpty ? BuiltinRimeSchema.pinyin.rawValue : cleaned
        index.version &+= 1
        try writeIndex(index)
        return index
    }

    @discardableResult
    public func setQuickSlots(_ slots: [RimeSchemaSlot]) throws -> RimePackIndex {
        var index = loadIndex()
        var deduplicated: [RimeSchemaSlot] = []
        for slot in slots {
            if !deduplicated.contains(slot) {
                deduplicated.append(slot)
            }
            if deduplicated.count == 3 { break }
        }
        index.quickSlots = deduplicated.isEmpty ? RimeSchemaSlot.defaultSlots : deduplicated
        index.version &+= 1
        try writeIndex(index)
        return index
    }

    /// Updates `rime_index.json` atomically BEFORE removing pack files so read-only extensions never see dangling entries.
    @discardableResult
    public func deletePack(id: UUID) throws -> RimePackIndex {
        var index = loadIndex()
        index.packs.removeAll { $0.id == id }
        index.quickSlots.removeAll { slot in
            if case let .external(packId) = slot { return packId == id }
            return false
        }
        if index.quickSlots.isEmpty {
            index.quickSlots = RimeSchemaSlot.defaultSlots
        }
        if index.activePackId == id {
            index.activePackId = nil
        }
        index.version &+= 1
        try writeIndex(index)

        let fm = FileManager.default
        let targetDir = packDirectory(id: id)
        if fm.fileExists(atPath: targetDir.path) {
            try? fm.removeItem(at: targetDir)
        }
        sweepOrphanDirectories(keeping: Set(index.packs.map(\.id)))
        return index
    }

    public func directorySizeBytes(for id: UUID) -> Int64 {
        let dir = packDirectory(id: id)
        guard let enumerator = FileManager.default.enumerator(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else {
                continue
            }
            total += Int64(size)
        }
        return total
    }

    private func sweepOrphanDirectories(keeping validIDs: Set<UUID>) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: rimeCustomDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for url in items {
            guard let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory,
                  isDir,
                  let folderID = UUID(uuidString: url.lastPathComponent),
                  !validIDs.contains(folderID) else {
                continue
            }
            try? fm.removeItem(at: url)
        }
    }

    private func writeIndex(_ index: RimePackIndex) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: rimeCustomDirectory, withIntermediateDirectories: true)
        let data = try makeEncoder().encode(index)
        try data.write(to: indexFileURL, options: .atomic)
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
