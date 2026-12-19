import Foundation

/// Edge or center axis for multi-key batch alignment on the normalized canvas.
public enum BatchAlignment: String, Hashable, Sendable, CaseIterable {
    case left
    case centerX
    case right
    case top
    case centerY
    case bottom
}

/// Distribution or size-matching mode for multi-key batch layout operations.
public enum BatchDistribution: String, Hashable, Sendable, CaseIterable {
    case horizontal
    case vertical
    case equalWidth
    case equalHeight
}

/// Pure normalized-geometry batch alignment and distribution engine for multi-selected keys.
public enum CanvasBatchLayoutEngine {
    /// Aligns all keys in `selectedIDs` (requires at least 2 matching keys) and clamps to `[0, 1]`.
    public static func align(
        _ keys: [CanvasKeySpec],
        selectedIDs: Set<UUID>,
        alignment: BatchAlignment
    ) -> [CanvasKeySpec] {
        let indices = keys.indices.filter { selectedIDs.contains(keys[$0].id) }
        guard indices.count >= 2 else { return keys }

        let frames = indices.map { keys[$0].frame.clamped() }
        var result = keys

        switch alignment {
        case .left:
            let minX = frames.map(\.x).min() ?? 0.0
            for idx in indices {
                var frame = result[idx].frame.clamped()
                frame.x = minX
                result[idx].frame = frame.clamped()
            }

        case .right:
            let maxRight = frames.map { $0.x + $0.width }.max() ?? 1.0
            for idx in indices {
                var frame = result[idx].frame.clamped()
                frame.x = maxRight - frame.width
                result[idx].frame = frame.clamped()
            }

        case .centerX:
            let minX = frames.map(\.x).min() ?? 0.0
            let maxRight = frames.map { $0.x + $0.width }.max() ?? 1.0
            let targetCenterX = (minX + maxRight) * 0.5
            for idx in indices {
                var frame = result[idx].frame.clamped()
                frame.x = targetCenterX - frame.width * 0.5
                result[idx].frame = frame.clamped()
            }

        case .top:
            let minY = frames.map(\.y).min() ?? 0.0
            for idx in indices {
                var frame = result[idx].frame.clamped()
                frame.y = minY
                result[idx].frame = frame.clamped()
            }

        case .bottom:
            let maxBottom = frames.map { $0.y + $0.height }.max() ?? 1.0
            for idx in indices {
                var frame = result[idx].frame.clamped()
                frame.y = maxBottom - frame.height
                result[idx].frame = frame.clamped()
            }

        case .centerY:
            let minY = frames.map(\.y).min() ?? 0.0
            let maxBottom = frames.map { $0.y + $0.height }.max() ?? 1.0
            let targetCenterY = (minY + maxBottom) * 0.5
            for idx in indices {
                var frame = result[idx].frame.clamped()
                frame.y = targetCenterY - frame.height * 0.5
                result[idx].frame = frame.clamped()
            }
        }

        return result
    }

    /// Evenly distributes spacing (requires ≥ 3 keys) or matches width/height (requires ≥ 2 keys).
    public static func distribute(
        _ keys: [CanvasKeySpec],
        selectedIDs: Set<UUID>,
        mode: BatchDistribution
    ) -> [CanvasKeySpec] {
        let indices = keys.indices.filter { selectedIDs.contains(keys[$0].id) }
        var result = keys

        switch mode {
        case .horizontal:
            guard indices.count >= 3 else { return keys }
            let sorted = indices.sorted {
                let lhs = result[$0].frame.clamped()
                let rhs = result[$1].frame.clamped()
                if lhs.x != rhs.x { return lhs.x < rhs.x }
                return lhs.y < rhs.y
            }
            let firstFrame = result[sorted.first!].frame.clamped()
            let maxRight = sorted.map {
                let f = result[$0].frame.clamped()
                return f.x + f.width
            }.max() ?? (firstFrame.x + firstFrame.width)
            let totalSpan = maxRight - firstFrame.x
            let sumWidths = sorted.reduce(0.0) { $0 + result[$1].frame.clamped().width }
            let gap = (totalSpan - sumWidths) / Double(sorted.count - 1)

            var cursorX = firstFrame.x + firstFrame.width + gap
            for position in 1..<(sorted.count - 1) {
                let idx = sorted[position]
                var frame = result[idx].frame.clamped()
                frame.x = cursorX
                result[idx].frame = frame.clamped()
                cursorX += frame.width + gap
            }

        case .vertical:
            guard indices.count >= 3 else { return keys }
            let sorted = indices.sorted {
                let lhs = result[$0].frame.clamped()
                let rhs = result[$1].frame.clamped()
                if lhs.y != rhs.y { return lhs.y < rhs.y }
                return lhs.x < rhs.x
            }
            let firstFrame = result[sorted.first!].frame.clamped()
            let maxBottom = sorted.map {
                let f = result[$0].frame.clamped()
                return f.y + f.height
            }.max() ?? (firstFrame.y + firstFrame.height)
            let totalSpan = maxBottom - firstFrame.y
            let sumHeights = sorted.reduce(0.0) { $0 + result[$1].frame.clamped().height }
            let gap = (totalSpan - sumHeights) / Double(sorted.count - 1)

            var cursorY = firstFrame.y + firstFrame.height + gap
            for position in 1..<(sorted.count - 1) {
                let idx = sorted[position]
                var frame = result[idx].frame.clamped()
                frame.y = cursorY
                result[idx].frame = frame.clamped()
                cursorY += frame.height + gap
            }

        case .equalWidth:
            guard indices.count >= 2 else { return keys }
            let avgWidth = indices.reduce(0.0) { $0 + result[$1].frame.clamped().width } / Double(indices.count)
            for idx in indices {
                var frame = result[idx].frame.clamped()
                let centerX = frame.x + frame.width * 0.5
                frame.width = avgWidth
                frame.x = centerX - avgWidth * 0.5
                result[idx].frame = frame.clamped()
            }

        case .equalHeight:
            guard indices.count >= 2 else { return keys }
            let avgHeight = indices.reduce(0.0) { $0 + result[$1].frame.clamped().height } / Double(indices.count)
            for idx in indices {
                var frame = result[idx].frame.clamped()
                let centerY = frame.y + frame.height * 0.5
                frame.height = avgHeight
                frame.y = centerY - avgHeight * 0.5
                result[idx].frame = frame.clamped()
            }
        }

        return result
    }
}
