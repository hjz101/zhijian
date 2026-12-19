import Foundation

/// A geometrically adjacent letter key discovered from a free-canvas layer's `NormalizedRect` centers.
public struct KeyNeighbor: Hashable, Sendable {
    public let letter: String
    public let distance: Double
    /// Unit direction vector from the source key center toward this neighbor key center.
    public let unitDX: Double
    public let unitDY: Double

    public init(letter: String, distance: Double, unitDX: Double, unitDY: Double) {
        self.letter = letter
        self.distance = distance
        self.unitDX = unitDX
        self.unitDY = unitDY
    }
}

/// Precomputed nearest-neighbor map for ASCII letter keys on an arbitrary free-canvas layer.
/// Supports sub-millisecond directional error-correction candidate lookup without hardcoding QWERTY.
public struct KeyNeighborMap: Sendable {
    public static let defaultMaxNeighbors = 4
    public static let defaultOffsetThresholdRatio: Double = 0.35

    private let neighborTable: [String: [KeyNeighbor]]

    public init(keys: [CanvasKeySpec], maxNeighbors: Int = defaultMaxNeighbors) {
        let cap = max(1, min(maxNeighbors, 6))
        struct LetterCenter {
            let letter: String
            let cx: Double
            let cy: Double
        }

        var centers: [LetterCenter] = []
        centers.reserveCapacity(keys.count)

        for key in keys {
            guard case let .character(raw) = key.primaryAction else { continue }
            let lowered = raw.lowercased()
            guard lowered.count == 1,
                  let scalar = lowered.unicodeScalars.first,
                  scalar.value >= 97 && scalar.value <= 122 else {
                continue
            }
            let rect = key.frame.clamped()
            centers.append(
                LetterCenter(
                    letter: lowered,
                    cx: rect.x + rect.width * 0.5,
                    cy: rect.y + rect.height * 0.5
                )
            )
        }

        var table: [String: [KeyNeighbor]] = [:]
        table.reserveCapacity(centers.count)

        for source in centers {
            var candidates: [KeyNeighbor] = []
            candidates.reserveCapacity(centers.count)

            for target in centers where target.letter != source.letter {
                let dx = target.cx - source.cx
                let dy = target.cy - source.cy
                let dist = hypot(dx, dy)
                guard dist > 1e-6 else { continue }
                candidates.append(
                    KeyNeighbor(
                        letter: target.letter,
                        distance: dist,
                        unitDX: dx / dist,
                        unitDY: dy / dist
                    )
                )
            }

            candidates.sort { lhs, rhs in
                if abs(lhs.distance - rhs.distance) > 1e-9 {
                    return lhs.distance < rhs.distance
                }
                return lhs.letter < rhs.letter
            }

            // Keep nearest unique neighbor letters up to `cap`.
            var unique: [KeyNeighbor] = []
            var seen: Set<String> = []
            for item in candidates {
                if seen.insert(item.letter).inserted {
                    unique.append(item)
                    if unique.count >= cap { break }
                }
            }
            table[source.letter] = unique
        }

        self.neighborTable = table
    }

    /// Returns the precomputed nearest neighbor letter keys for `letter` (sorted by Euclidean distance).
    public func neighbors(for letter: String) -> [KeyNeighbor] {
        neighborTable[letter.lowercased()] ?? []
    }

    /// Returns ordered neighbor letter alternatives when a tap lands off-center beyond `thresholdRatio`.
    /// - Parameters:
    ///   - letter: Primary tapped letter (`a`...`z`).
    ///   - offsetRatioX: `(touchX - keyCenterX) / keyWidth` (typically in `-0.5...0.5`).
    ///   - offsetRatioY: `(touchY - keyCenterY) / keyHeight` (typically in `-0.5...0.5`).
    ///   - thresholdRatio: Minimum radial offset ratio required to activate neighbor suggestions (default `0.35`).
    /// - Returns: Neighbor letters ordered by directional alignment and proximity, or `[]` for accurate center taps.
    public func directionalNeighbors(
        for letter: String,
        offsetRatioX: Double,
        offsetRatioY: Double,
        thresholdRatio: Double = defaultOffsetThresholdRatio
    ) -> [String] {
        let radialOffset = hypot(offsetRatioX, offsetRatioY)
        guard radialOffset.isFinite, radialOffset > thresholdRatio else {
            return []
        }

        let candidates = neighbors(for: letter)
        guard !candidates.isEmpty else { return [] }

        let touchUnitX = offsetRatioX / radialOffset
        let touchUnitY = offsetRatioY / radialOffset

        // Prefer neighbors aligned with the off-center tap direction (positive dot product) and close in distance.
        let scored = candidates.map { neighbor -> (letter: String, score: Double, distance: Double) in
            let alignment = neighbor.unitDX * touchUnitX + neighbor.unitDY * touchUnitY
            // Normalize proximity bonus relative to the nearest neighbor distance.
            let minDist = max(candidates[0].distance, 1e-6)
            let proximity = minDist / max(neighbor.distance, 1e-6)
            let score = alignment * 0.72 + proximity * 0.28
            return (neighbor.letter, score, neighbor.distance)
        }

        return scored
            .sorted { lhs, rhs in
                if abs(lhs.score - rhs.score) > 1e-9 {
                    return lhs.score > rhs.score
                }
                return lhs.distance < rhs.distance
            }
            .map(\.letter)
    }
}
