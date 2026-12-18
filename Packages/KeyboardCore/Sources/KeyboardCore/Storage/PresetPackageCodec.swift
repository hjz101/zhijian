import Foundation
import ZIPFoundation

/// Errors raised while encoding, validating, or decoding `.kbpack` archives.
public enum KBPackError: Error, Equatable, Hashable, Sendable {
    case archiveTooLarge
    case pathTraversalDetected
    case missingManifestOrPreset
    case unsupportedSchemaVersion
    case assetTooLarge
    case corruptArchive
}

/// Metadata stored in `manifest.json` inside a `.kbpack` archive.
public struct KBPackManifest: Codable, Equatable, Hashable, Sendable {
    public var packageVersion: Int
    public var createdAt: Date
    public var authorNote: String?

    public init(
        packageVersion: Int = 1,
        createdAt: Date = Date(),
        authorNote: String? = nil
    ) {
        self.packageVersion = packageVersion
        self.createdAt = createdAt
        self.authorNote = authorNote
    }
}

/// Decoded contents of a validated `.kbpack` archive.
public struct ImportedPresetBundle: Equatable, Hashable, Sendable {
    public var manifest: KBPackManifest
    public var preset: KeyboardPreset
    public var assets: [String: Data]

    public init(manifest: KBPackManifest, preset: KeyboardPreset, assets: [String: Data]) {
        self.manifest = manifest
        self.preset = preset
        self.assets = assets
    }
}

private struct PresetSchemaProbe: Decodable {
    let schemaVersion: Int
}

/// Safe ZIP encoder and decoder for offline `.kbpack` keyboard preset packages.
public enum PresetPackageCodec: Sendable {
    public static let currentPackageVersion = 1
    public static let maxArchiveUncompressedBytes = 5 * 1024 * 1024
    public static let maxAssetBytes = 1 * 1024 * 1024

    /// Exports a preset, its image assets, and an optional author note into a `.kbpack` ZIP archive.
    public static func export(
        preset: KeyboardPreset,
        assets: [String: Data] = [:],
        authorNote: String? = nil,
        to destinationURL: URL
    ) throws {
        var totalPayloadBytes = 0
        let sortedAssets = assets.keys.sorted()
        for assetName in sortedAssets {
            guard isSafeAssetName(assetName) else {
                throw KBPackError.pathTraversalDetected
            }
            let assetData = assets[assetName]!
            guard assetData.count <= maxAssetBytes else {
                throw KBPackError.assetTooLarge
            }
            totalPayloadBytes += assetData.count
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        let manifest = KBPackManifest(
            packageVersion: currentPackageVersion,
            createdAt: Date(),
            authorNote: authorNote
        )
        let manifestData = try encoder.encode(manifest)
        let presetData = try encoder.encode(preset.sanitized())

        totalPayloadBytes += manifestData.count + presetData.count
        guard totalPayloadBytes <= maxArchiveUncompressedBytes else {
            throw KBPackError.archiveTooLarge
        }

        let fileManager = FileManager.default
        let parentDir = destinationURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let replacementDir = try fileManager.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: destinationURL,
            create: true
        )
        defer { try? fileManager.removeItem(at: replacementDir) }
        let tempURL = replacementDir.appendingPathComponent("package.kbpack", isDirectory: false)

        do {
            let archive = try Archive(url: tempURL, accessMode: .create)
            try writeEntry(path: "manifest.json", data: manifestData, to: archive)
            try writeEntry(path: "preset.json", data: presetData, to: archive)
            for assetName in sortedAssets {
                try writeEntry(path: "assets/\(assetName)", data: assets[assetName]!, to: archive)
            }
        } catch let error as KBPackError {
            throw error
        } catch {
            throw KBPackError.corruptArchive
        }

        if fileManager.fileExists(atPath: destinationURL.path) {
            _ = try fileManager.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fileManager.moveItem(at: tempURL, to: destinationURL)
        }
    }

    /// Imports and validates a `.kbpack` archive, enforcing path-traversal, symlink, and decompression limits.
    public static func importPackage(from sourceURL: URL) throws -> ImportedPresetBundle {
        let archive: Archive
        do {
            archive = try Archive(url: sourceURL, accessMode: .read)
        } catch {
            throw KBPackError.corruptArchive
        }

        let entries = Array(archive)

        // Pre-validate every entry path and type before decompressing anything.
        for entry in entries {
            try validateArchiveEntryPath(entry.path)
            if entry.type == .symlink {
                throw KBPackError.pathTraversalDetected
            }
        }

        var cumulativeBytes = 0
        var manifestData: Data?
        var presetData: Data?
        var assets: [String: Data] = [:]

        for entry in entries where entry.type == .file {
            let assetName: String? = if entry.path.hasPrefix("assets/") {
                String(entry.path.dropFirst("assets/".count))
            } else {
                nil
            }
            let isDirectAsset = assetName.map(isSafeAssetName) ?? false

            var entryData = Data()
            do {
                _ = try archive.extract(entry, bufferSize: defaultReadChunkSize, skipCRC32: false) { chunk in
                    let (nextTotal, totalOverflow) = cumulativeBytes.addingReportingOverflow(chunk.count)
                    if totalOverflow || nextTotal > maxArchiveUncompressedBytes {
                        throw KBPackError.archiveTooLarge
                    }
                    cumulativeBytes = nextTotal

                    if isDirectAsset {
                        let (nextAssetCount, assetOverflow) = entryData.count.addingReportingOverflow(chunk.count)
                        if assetOverflow || nextAssetCount > maxAssetBytes {
                            throw KBPackError.assetTooLarge
                        }
                    }

                    entryData.append(chunk)
                }
            } catch let error as KBPackError {
                throw error
            } catch {
                throw KBPackError.corruptArchive
            }

            if entry.path == "manifest.json" {
                manifestData = entryData
            } else if entry.path == "preset.json" {
                presetData = entryData
            } else if isDirectAsset, let assetName {
                assets[assetName] = entryData
            }
        }

        guard let manifestData, let presetData else {
            throw KBPackError.missingManifestOrPreset
        }

        let decoder = JSONDecoder()
        let manifest: KBPackManifest
        do {
            manifest = try decoder.decode(KBPackManifest.self, from: manifestData)
        } catch {
            throw KBPackError.corruptArchive
        }

        guard manifest.packageVersion == currentPackageVersion else {
            throw KBPackError.unsupportedSchemaVersion
        }

        // Probe schemaVersion before KeyboardPreset.init(from:) clamps <= 0 to 1.
        let schemaProbe: PresetSchemaProbe
        do {
            schemaProbe = try decoder.decode(PresetSchemaProbe.self, from: presetData)
        } catch {
            throw KBPackError.corruptArchive
        }

        guard schemaProbe.schemaVersion == KeyboardPreset.currentSchemaVersion else {
            throw KBPackError.unsupportedSchemaVersion
        }

        let preset: KeyboardPreset
        do {
            preset = try decoder.decode(KeyboardPreset.self, from: presetData).sanitized()
        } catch {
            throw KBPackError.corruptArchive
        }

        return ImportedPresetBundle(manifest: manifest, preset: preset, assets: assets)
    }

    // MARK: - Validation Helpers

    internal static func isSafeAssetName(_ name: String) -> Bool {
        guard !name.isEmpty, name != ".", name != ".." else {
            return false
        }
        return !name.contains("/") && !name.contains("\\") && !name.contains("\0")
    }

    private static func validateArchiveEntryPath(_ path: String) throws {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains("\0") else {
            throw KBPackError.pathTraversalDetected
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        if components.contains("..") {
            throw KBPackError.pathTraversalDetected
        }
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
