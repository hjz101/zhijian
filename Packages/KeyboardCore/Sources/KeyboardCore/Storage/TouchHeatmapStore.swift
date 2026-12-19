import Foundation

/// Privacy-preserving aggregate tap-offset statistics for a single key on a layer.
/// Never stores typed text, word sequences, or timestamps.
public struct KeyTouchOffsetStat: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID { keyId }
    public var keyId: UUID
    public var layerId: LayerId
    public var sampleCount: Int
    /// Mean horizontal landing offset relative to key width (`-0.5` = left edge, `+0.5` = right edge).
    public var meanDxNormalized: Double
    /// Mean vertical landing offset relative to key height (`-0.5` = top edge, `+0.5` = bottom edge).
    public var meanDyNormalized: Double

    public init(
        keyId: UUID,
        layerId: LayerId,
        sampleCount: Int,
        meanDxNormalized: Double,
        meanDyNormalized: Double
    ) {
        self.keyId = keyId
        self.layerId = layerId
        self.sampleCount = sampleCount
        self.meanDxNormalized = meanDxNormalized
        self.meanDyNormalized = meanDyNormalized
    }
}

/// Persisted local touch-offset summary for one preset (`<root>/heatmap/<presetId>.json`).
public struct PresetTouchHeatmap: Codable, Hashable, Sendable {
    public var presetId: UUID
    public var updatedAt: Date
    public var stats: [KeyTouchOffsetStat]

    public var totalSampleCount: Int {
        stats.reduce(0) { $0 + max(0, $1.sampleCount) }
    }

    public init(presetId: UUID, updatedAt: Date = Date(), stats: [KeyTouchOffsetStat] = []) {
        self.presetId = presetId
        self.updatedAt = updatedAt
        self.stats = stats
    }
}

/// Opt-in local storage for aggregate per-key touch-offset statistics.
public struct TouchHeatmapStore: Sendable {
    public static let maxEntriesPerPreset = 200
    public static let maxAbsOffset: Double = 0.75

    public let rootDirectory: URL

    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
    }

    public var heatmapDirectory: URL {
        rootDirectory.appendingPathComponent("heatmap", isDirectory: true)
    }

    public func fileURL(for presetId: UUID) -> URL {
        heatmapDirectory.appendingPathComponent("\(presetId.uuidString).json", isDirectory: false)
    }

    public func load(presetId: UUID) -> PresetTouchHeatmap {
        let url = fileURL(for: presetId)
        guard let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode(PresetTouchHeatmap.self, from: data) else {
            return PresetTouchHeatmap(presetId: presetId)
        }
        var seen: Set<String> = []
        decoded.stats = decoded.stats.compactMap { stat in
            guard stat.sampleCount > 0,
                  stat.meanDxNormalized.isFinite,
                  stat.meanDyNormalized.isFinite else {
                return nil
            }
            let composite = Self.compositeKey(stat.keyId, stat.layerId)
            guard seen.insert(composite).inserted else { return nil }
            return KeyTouchOffsetStat(
                keyId: stat.keyId,
                layerId: stat.layerId,
                sampleCount: stat.sampleCount,
                meanDxNormalized: min(max(stat.meanDxNormalized, -Self.maxAbsOffset), Self.maxAbsOffset),
                meanDyNormalized: min(max(stat.meanDyNormalized, -Self.maxAbsOffset), Self.maxAbsOffset)
            )
        }
        return decoded
    }

    /// Merges a batch of raw normalized touch-offset samples into the persisted heatmap atomically.
    @discardableResult
    public func recordBatch(
        presetId: UUID,
        samples: [(keyId: UUID, layerId: LayerId, dx: Double, dy: Double)]
    ) throws -> PresetTouchHeatmap {
        guard !samples.isEmpty else {
            return load(presetId: presetId)
        }

        var existing = load(presetId: presetId)
        var byKey: [String: KeyTouchOffsetStat] = [:]
        for stat in existing.stats {
            byKey[Self.compositeKey(stat.keyId, stat.layerId)] = stat
        }

        var didAcceptSample = false
        for sample in samples {
            guard sample.dx.isFinite, sample.dy.isFinite else { continue }
            let clampedDx = min(max(sample.dx, -Self.maxAbsOffset), Self.maxAbsOffset)
            let clampedDy = min(max(sample.dy, -Self.maxAbsOffset), Self.maxAbsOffset)
            let composite = Self.compositeKey(sample.keyId, sample.layerId)

            if var stat = byKey[composite], stat.sampleCount > 0, stat.meanDxNormalized.isFinite, stat.meanDyNormalized.isFinite {
                if stat.sampleCount < Int.max {
                    let nextCount = stat.sampleCount + 1
                    stat.meanDxNormalized += (clampedDx - stat.meanDxNormalized) / Double(nextCount)
                    stat.meanDyNormalized += (clampedDy - stat.meanDyNormalized) / Double(nextCount)
                    stat.sampleCount = nextCount
                } else {
                    stat.meanDxNormalized = stat.meanDxNormalized * 0.99 + clampedDx * 0.01
                    stat.meanDyNormalized = stat.meanDyNormalized * 0.99 + clampedDy * 0.01
                }
                byKey[composite] = stat
            } else {
                byKey[composite] = KeyTouchOffsetStat(
                    keyId: sample.keyId,
                    layerId: sample.layerId,
                    sampleCount: 1,
                    meanDxNormalized: clampedDx,
                    meanDyNormalized: clampedDy
                )
            }
            didAcceptSample = true
        }

        guard didAcceptSample else {
            return existing
        }

        var merged = Array(byKey.values)
        if merged.count > Self.maxEntriesPerPreset {
            merged.sort {
                if $0.sampleCount != $1.sampleCount { return $0.sampleCount > $1.sampleCount }
                return $0.keyId.uuidString < $1.keyId.uuidString
            }
            merged = Array(merged.prefix(Self.maxEntriesPerPreset))
        }

        existing.stats = merged
        existing.updatedAt = Date()

        let fm = FileManager.default
        try fm.createDirectory(at: heatmapDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(existing)
        try data.write(to: fileURL(for: presetId), options: .atomic)
        return existing
    }

    public func reset(presetId: UUID) throws {
        let url = fileURL(for: presetId)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private static func compositeKey(_ keyId: UUID, _ layerId: LayerId) -> String {
        "\(layerId.rawValue):\(keyId.uuidString)"
    }
}
