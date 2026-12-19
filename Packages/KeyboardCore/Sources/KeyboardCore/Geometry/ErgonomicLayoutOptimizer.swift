import CoreGraphics
import Foundation

/// Collision-safe ergonomic layout micro-adjuster driven by local touch-offset statistics.
public enum ErgonomicLayoutOptimizer {
    public static let minSamples = 5
    public static let minBiasMagnitude: Double = 0.08
    public static let damping: Double = 0.5
    public static let maxNormalizedShift: Double = 0.025

    /// Shifts keys toward their statistically observed touch centers without introducing new overlaps.
    public static func optimize(
        keys: [CanvasKeySpec],
        layerId: LayerId,
        heatmap: PresetTouchHeatmap
    ) -> (keys: [CanvasKeySpec], adjustedCount: Int) {
        let statsByKey = Dictionary(
            heatmap.stats
                .filter { $0.layerId == layerId }
                .map { ($0.keyId, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        guard !statsByKey.isEmpty else {
            return (keys, 0)
        }

        var result = keys
        var adjustedCount = 0
        let referenceCanvas = CGSize(width: 390, height: 228)

        for idx in result.indices {
            let key = result[idx]
            guard let stat = statsByKey[key.id],
                  stat.sampleCount >= minSamples,
                  stat.meanDxNormalized.isFinite,
                  stat.meanDyNormalized.isFinite else {
                continue
            }

            let magnitude = hypot(stat.meanDxNormalized, stat.meanDyNormalized)
            guard magnitude >= minBiasMagnitude else { continue }

            let originalFrame = key.frame.clamped()
            let rawShiftX = stat.meanDxNormalized * originalFrame.width * damping
            let rawShiftY = stat.meanDyNormalized * originalFrame.height * damping
            let cappedShiftX = min(max(rawShiftX, -maxNormalizedShift), maxNormalizedShift)
            let cappedShiftY = min(max(rawShiftY, -maxNormalizedShift), maxNormalizedShift)

            let baselineOverlapSet = Set(CanvasAlignmentEngine.evaluate(
                movingKeyID: key.id,
                proposedFrame: originalFrame,
                otherKeys: result,
                canvasSize: referenceCanvas,
                magneticSnapEnabled: false
            ).overlappingKeyIDs)

            var scale = 1.0
            var acceptedFrame: NormalizedRect?

            for _ in 0..<4 {
                let candidate = NormalizedRect(
                    x: originalFrame.x + cappedShiftX * scale,
                    y: originalFrame.y + cappedShiftY * scale,
                    width: originalFrame.width,
                    height: originalFrame.height
                ).clamped()

                let movedDist = hypot(candidate.x - originalFrame.x, candidate.y - originalFrame.y)
                if movedDist < 1e-6 {
                    break
                }

                let newOverlapSet = Set(CanvasAlignmentEngine.evaluate(
                    movingKeyID: key.id,
                    proposedFrame: candidate,
                    otherKeys: result,
                    canvasSize: referenceCanvas,
                    magneticSnapEnabled: false
                ).overlappingKeyIDs)

                if newOverlapSet.isSubset(of: baselineOverlapSet) {
                    acceptedFrame = candidate
                    break
                }
                scale *= 0.5
            }

            if let acceptedFrame {
                result[idx].frame = acceptedFrame
                adjustedCount += 1
            }
        }

        return (result, adjustedCount)
    }
}
