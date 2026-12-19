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

/// Atomic index stored at `AppGroup/rime_custom/rime_index.json`.
/// `activePackId == nil` selects the built-in MIT Simplified Chinese dictionary.
public struct RimePackIndex: Codable, Hashable, Sendable {
    public var activePackId: UUID?
    public var version: UInt64
    public var packs: [RimePackSummary]

    public init(activePackId: UUID? = nil, version: UInt64 = 0, packs: [RimePackSummary] = []) {
        self.activePackId = activePackId
        self.version = version
        self.packs = packs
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

    /// Updates `rime_index.json` atomically BEFORE removing pack files so read-only extensions never see dangling entries.
    @discardableResult
    public func deletePack(id: UUID) throws -> RimePackIndex {
        var index = loadIndex()
        index.packs.removeAll { $0.id == id }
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
