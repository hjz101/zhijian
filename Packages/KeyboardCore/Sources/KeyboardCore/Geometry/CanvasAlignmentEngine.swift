import CoreGraphics
import Foundation

/// Axis of a magnetic alignment guide on the normalized keyboard canvas.
public enum AlignmentAxis: Hashable, Sendable {
    case vertical
    case horizontal
}

/// A single alignment guide line at a normalized `[0, 1]` coordinate on `axis`.
public struct AlignmentGuide: Hashable, Sendable {
    public var axis: AlignmentAxis
    public var position: Double

    public init(axis: AlignmentAxis, position: Double) {
        self.axis = axis
        self.position = position
    }
}

/// Output of evaluating magnetic alignment and overlap guardrails for a moving key.
public struct CanvasAlignmentResult: Hashable, Sendable {
    public var snappedFrame: NormalizedRect
    public var guides: [AlignmentGuide]
    public var overlappingKeyIDs: [UUID]

    public init(
        snappedFrame: NormalizedRect,
        guides: [AlignmentGuide],
        overlappingKeyIDs: [UUID]
    ) {
        self.snappedFrame = snappedFrame
        self.guides = guides
        self.overlappingKeyIDs = overlappingKeyIDs
    }
}

/// Computes magnetic edge/center snapping and overlap detection for free-canvas key dragging.
public enum CanvasAlignmentEngine {
    private static let overlapEpsilon = 1e-9
    private static let alignmentEpsilon = 1e-6
    private static let snapTieTolerance = 1e-12

    /// Evaluates alignment guides within `snapThresholdPt` and overlaps against `otherKeys`.
    public static func evaluate(
        movingKeyID: UUID,
        proposedFrame: NormalizedRect,
        otherKeys: [CanvasKeySpec],
        canvasSize: CGSize,
        magneticSnapEnabled: Bool,
        snapThresholdPt: Double = 4.0
    ) -> CanvasAlignmentResult {
        var frame = proposedFrame.clamped()
        let filteredOthers = otherKeys.filter { key in
            key.id != movingKeyID
                && key.frame.x.isFinite
                && key.frame.y.isFinite
                && key.frame.width.isFinite
                && key.frame.height.isFinite
                && key.frame.width > 0
                && key.frame.height > 0
        }

        var guides: [AlignmentGuide] = []

        if magneticSnapEnabled,
           snapThresholdPt.isFinite, snapThresholdPt > 0,
           canvasSize.width.isFinite, canvasSize.height.isFinite,
           canvasSize.width > 0, canvasSize.height > 0 {
            let thresholdX = snapThresholdPt / Double(canvasSize.width)
            let thresholdY = snapThresholdPt / Double(canvasSize.height)
            let targetX = filteredOthers.flatMap { anchors(start: $0.frame.x, span: $0.frame.width) }
            let targetY = filteredOthers.flatMap { anchors(start: $0.frame.y, span: $0.frame.height) }

            if let snapDeltaX = bestSnapDelta(
                movingStart: frame.x,
                movingSpan: frame.width,
                targets: targetX,
                threshold: thresholdX
            ) {
                frame.x += snapDeltaX
            }

            if let snapDeltaY = bestSnapDelta(
                movingStart: frame.y,
                movingSpan: frame.height,
                targets: targetY,
                threshold: thresholdY
            ) {
                frame.y += snapDeltaY
            }

            frame = frame.clamped()

            guides.append(contentsOf: matchingGuides(
                axis: .vertical,
                movingAnchors: anchors(start: frame.x, span: frame.width),
                targets: targetX
            ))
            guides.append(contentsOf: matchingGuides(
                axis: .horizontal,
                movingAnchors: anchors(start: frame.y, span: frame.height),
                targets: targetY
            ))
        }

        let overlappingIDs = filteredOthers.compactMap { other -> UUID? in
            let otherFrame = other.frame
            let overlapX = min(frame.x + frame.width, otherFrame.x + otherFrame.width) - max(frame.x, otherFrame.x)
            let overlapY = min(frame.y + frame.height, otherFrame.y + otherFrame.height) - max(frame.y, otherFrame.y)
            return (overlapX > overlapEpsilon && overlapY > overlapEpsilon) ? other.id : nil
        }

        return CanvasAlignmentResult(
            snappedFrame: frame,
            guides: guides,
            overlappingKeyIDs: overlappingIDs
        )
    }

    private static func anchors(start: Double, span: Double) -> [Double] {
        [start, start + span * 0.5, start + span]
    }

    private static func bestSnapDelta(
        movingStart: Double,
        movingSpan: Double,
        targets: [Double],
        threshold: Double
    ) -> Double? {
        let movingAnchors = anchors(start: movingStart, span: movingSpan)
        var best: (distance: Double, delta: Double)?

        for movingAnchor in movingAnchors {
            for target in targets {
                let delta = target - movingAnchor
                let distance = abs(delta)
                guard distance <= threshold else { continue }
                let candidateStart = movingStart + delta
                guard candidateStart >= -overlapEpsilon,
                      candidateStart <= (1.0 - movingSpan) + overlapEpsilon else {
                    continue
                }
                if let current = best {
                    if distance + snapTieTolerance < current.distance {
                        best = (distance, delta)
                    }
                } else {
                    best = (distance, delta)
                }
            }
        }

        return best?.delta
    }

    private static func matchingGuides(
        axis: AlignmentAxis,
        movingAnchors: [Double],
        targets: [Double]
    ) -> [AlignmentGuide] {
        var matchedPositions: [Double] = []
        for target in targets {
            guard movingAnchors.contains(where: { abs($0 - target) <= alignmentEpsilon }) else {
                continue
            }
            if !matchedPositions.contains(where: { abs($0 - target) <= alignmentEpsilon }) {
                matchedPositions.append(target)
            }
        }
        return matchedPositions.sorted().map { AlignmentGuide(axis: axis, position: $0) }
    }
}
