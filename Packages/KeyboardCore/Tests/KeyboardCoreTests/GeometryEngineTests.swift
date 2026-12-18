import CoreGraphics
import Foundation
import Testing
@testable import KeyboardCore

private extension CanvasKeySpec {
    static func mock(
        id: UUID = UUID(),
        frame: NormalizedRect,
        zIndex: Int = 0,
        label: String = "",
        primaryAction: KeyAction? = nil
    ) -> CanvasKeySpec {
        CanvasKeySpec(
            id: id,
            frame: frame,
            zIndex: zIndex,
            label: label,
            primaryAction: primaryAction ?? .character(label)
        )
    }
}

@Test func hitTestPrefersHigherZIndexWhenOverlapping() {
    let low = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3), zIndex: 1, label: "a")
    let high = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.2, y: 0.1, width: 0.3, height: 0.3), zIndex: 5, label: "b")
    let hit = HitTestEngine.hitKey(at: CGPoint(x: 100, y: 50), in: CGSize(width: 400, height: 200), keys: [low, high], snapGapRadius: 12)
    #expect(hit?.id == high.id)
}

@Test func hitTestSnapsAcrossGapWithinRadiusAndMissesOutside() {
    let left = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.0, y: 0.0, width: 0.2, height: 0.5), label: "q") // x: 0...80
    let right = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.3, y: 0.0, width: 0.2, height: 0.5), label: "w") // x: 120...200
    let size = CGSize(width: 400, height: 200)
    // x=88 距 left 边界 8pt <= 12pt -> 吸附 left
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 88, y: 50), in: size, keys: [left, right], snapGapRadius: 12)?.id == left.id)
    // x=100 距两侧均 20pt > 12pt -> 返回 nil
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 100, y: 50), in: size, keys: [left, right], snapGapRadius: 12) == nil)
    // snapGapRadius = 0 时 x=82 也不吸附
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 82, y: 50), in: size, keys: [left, right], snapGapRadius: 0) == nil)
}

@Test func alignmentEngineSnapsEdgesWithin4PtAndReportsOverlap() {
    let anchor = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), label: "a")
    let size = CGSize(width: 400, height: 200)
    // 左边缘偏 3pt (0.1 + 3/400 = 0.1075) 应吸附到 0.1
    let proposed = NormalizedRect(x: 0.1075, y: 0.15, width: 0.2, height: 0.2)
    let result = CanvasAlignmentEngine.evaluate(
        movingKeyID: UUID(),
        proposedFrame: proposed,
        otherKeys: [anchor],
        canvasSize: size,
        magneticSnapEnabled: true
    )
    #expect(abs(result.snappedFrame.x - 0.1) < 0.0001)
    #expect(result.guides.contains { $0.axis == .vertical && abs($0.position - 0.1) < 0.0001 })
    #expect(result.overlappingKeyIDs == [anchor.id])
}

@Test func hitTestBreaksEqualZIndexTieByCloserCenterDistance() {
    // Both have zIndex 2; point (110, 50) is inside both [0.1...0.4] (center x=100) and [0.2...0.5] (center x=140).
    let closer = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3), zIndex: 2, label: "a")
    let farther = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.2, y: 0.1, width: 0.3, height: 0.3), zIndex: 2, label: "b")
    let hit = HitTestEngine.hitKey(
        at: CGPoint(x: 110, y: 50),
        in: CGSize(width: 400, height: 200),
        keys: [farther, closer],
        snapGapRadius: 12
    )
    #expect(hit?.id == closer.id)
}

@Test func hitTestHandlesDegenerateInputsSafely() {
    let key = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5), label: "q")
    let validSize = CGSize(width: 400, height: 200)

    #expect(HitTestEngine.hitKey(at: CGPoint(x: 20, y: 20), in: CGSize(width: 0, height: 200), keys: [key], snapGapRadius: 12) == nil)
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 20, y: 20), in: CGSize(width: 400, height: -1), keys: [key], snapGapRadius: 12) == nil)
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 20, y: 20), in: CGSize(width: Double.nan, height: 200), keys: [key], snapGapRadius: 12) == nil)
    #expect(HitTestEngine.hitKey(at: CGPoint(x: Double.nan, y: 20), in: validSize, keys: [key], snapGapRadius: 12) == nil)
    #expect(HitTestEngine.hitKey(at: CGPoint(x: Double.infinity, y: 20), in: validSize, keys: [key], snapGapRadius: 12) == nil)
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 205, y: 20), in: validSize, keys: [key], snapGapRadius: -10) == nil)
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 20, y: 20), in: validSize, keys: [key], snapGapRadius: -10)?.id == key.id)
    #expect(HitTestEngine.hitKey(at: CGPoint(x: 20, y: 20), in: validSize, keys: [], snapGapRadius: 12) == nil)
}

@Test func alignmentEngineSnapsCenterAndVerticalEdgesAndRespectsSnapDisabled() {
    let anchor = CanvasKeySpec.mock(frame: NormalizedRect(x: 0.2, y: 0.1, width: 0.2, height: 0.2), label: "a") // midX=0.3, bottom=0.3
    let size = CGSize(width: 400, height: 200)
    // Moving key has centerX = 0.25 + 0.1/2 = 0.305 (2pt off from 0.3 on 400pt width)
    // and top = 0.3 + 2/200 = 0.31 (2pt off from anchor bottom 0.3 on 200pt height)
    let proposed = NormalizedRect(x: 0.255, y: 0.31, width: 0.1, height: 0.2)

    let snapped = CanvasAlignmentEngine.evaluate(
        movingKeyID: UUID(),
        proposedFrame: proposed,
        otherKeys: [anchor],
        canvasSize: size,
        magneticSnapEnabled: true
    )
    #expect(abs((snapped.snappedFrame.x + snapped.snappedFrame.width / 2) - 0.3) < 0.0001)
    #expect(abs(snapped.snappedFrame.y - 0.3) < 0.0001)
    #expect(snapped.guides.contains { $0.axis == .vertical && abs($0.position - 0.3) < 0.0001 })
    #expect(snapped.guides.contains { $0.axis == .horizontal && abs($0.position - 0.3) < 0.0001 })
    // Touching at y == 0.3 is adjacent, not overlapping (even with IEEE 754 0.1 + 0.2).
    #expect(snapped.overlappingKeyIDs.isEmpty)

    let unsnapped = CanvasAlignmentEngine.evaluate(
        movingKeyID: UUID(),
        proposedFrame: proposed,
        otherKeys: [anchor],
        canvasSize: size,
        magneticSnapEnabled: false
    )
    #expect(abs(unsnapped.snappedFrame.x - proposed.x) < 0.0001)
    #expect(abs(unsnapped.snappedFrame.y - proposed.y) < 0.0001)
    #expect(unsnapped.guides.isEmpty)
}

@Test func alignmentEngineExcludesMovingKeyAndHandlesDegenerateCanvas() {
    let movingID = UUID()
    let selfInList = CanvasKeySpec.mock(id: movingID, frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2), label: "a")
    let proposed = NormalizedRect(x: 1.2, y: -0.2, width: 0.2, height: 0.2)

    let result = CanvasAlignmentEngine.evaluate(
        movingKeyID: movingID,
        proposedFrame: proposed,
        otherKeys: [selfInList],
        canvasSize: CGSize(width: 0, height: 0),
        magneticSnapEnabled: true,
        snapThresholdPt: -4
    )
    #expect(result.snappedFrame == proposed.clamped())
    #expect(result.guides.isEmpty)
    #expect(result.overlappingKeyIDs.isEmpty)
}
