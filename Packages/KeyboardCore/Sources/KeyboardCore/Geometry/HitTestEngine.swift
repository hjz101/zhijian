import CoreGraphics
import Foundation

/// Resolves touch points on the keyboard canvas to the best matching key.
public enum HitTestEngine {
    /// Returns the topmost key containing `point`, or the nearest key within `snapGapRadius` points if none contains it.
    public static func hitKey(
        at point: CGPoint,
        in canvasSize: CGSize,
        keys: [CanvasKeySpec],
        snapGapRadius: Double
    ) -> CanvasKeySpec? {
        guard point.x.isFinite, point.y.isFinite,
              canvasSize.width.isFinite, canvasSize.height.isFinite,
              canvasSize.width > 0, canvasSize.height > 0,
              !keys.isEmpty else {
            return nil
        }

        let px = Double(point.x)
        let py = Double(point.y)
        let width = Double(canvasSize.width)
        let height = Double(canvasSize.height)
        let effectiveRadius = (snapGapRadius.isFinite && snapGapRadius > 0) ? snapGapRadius : 0

        var bestDirect: (key: CanvasKeySpec, zIndex: Int, centerDistSq: Double)?
        var bestGap: (key: CanvasKeySpec, edgeDist: Double, zIndex: Int, centerDistSq: Double)?

        for key in keys {
            let f = key.frame
            guard f.x.isFinite, f.y.isFinite, f.width.isFinite, f.height.isFinite,
                  f.width > 0, f.height > 0 else {
                continue
            }

            let minX = f.x * width
            let maxX = (f.x + f.width) * width
            let minY = f.y * height
            let maxY = (f.y + f.height) * height

            let centerX = (minX + maxX) * 0.5
            let centerY = (minY + maxY) * 0.5
            let cdx = px - centerX
            let cdy = py - centerY
            let centerDistSq = cdx * cdx + cdy * cdy

            if px >= minX, px <= maxX, py >= minY, py <= maxY {
                let isBetter: Bool
                if let current = bestDirect {
                    isBetter = key.zIndex > current.zIndex
                        || (key.zIndex == current.zIndex && centerDistSq < current.centerDistSq)
                } else {
                    isBetter = true
                }
                if isBetter {
                    bestDirect = (key, key.zIndex, centerDistSq)
                }
            } else if bestDirect == nil, effectiveRadius > 0 {
                let dx = max(0.0, max(minX - px, px - maxX))
                let dy = max(0.0, max(minY - py, py - maxY))
                let edgeDist = hypot(dx, dy)
                guard edgeDist <= effectiveRadius else { continue }

                let isBetter: Bool
                if let current = bestGap {
                    isBetter = edgeDist < current.edgeDist
                        || (edgeDist == current.edgeDist && (
                            key.zIndex > current.zIndex
                            || (key.zIndex == current.zIndex && centerDistSq < current.centerDistSq)
                        ))
                } else {
                    isBetter = true
                }
                if isBetter {
                    bestGap = (key, edgeDist, key.zIndex, centerDistSq)
                }
            }
        }

        if let direct = bestDirect {
            return direct.key
        }
        return bestGap?.key
    }
}
