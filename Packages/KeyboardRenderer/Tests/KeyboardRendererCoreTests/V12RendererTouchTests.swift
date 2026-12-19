import CoreGraphics
import Foundation
import Testing
import KeyboardCore
@testable import KeyboardRendererCore

@Test func backspaceSwipeLeftDeletesWordAndSwipeRightUndoesWithoutNormalTap() {
    let backspace = CanvasKeySpec(
        id: UUID(),
        frame: NormalizedRect(x: 0.85, y: 0.5, width: 0.14, height: 0.22),
        label: "⌫",
        primaryAction: .backspace
    )
    let canvasSize = CGSize(width: 393, height: 228)
    let startPoint = CGPoint(x: 360, y: 140)

    // 1. Swipe left past -28 pt emits .backspaceSwipeDeleteWord (and stepping another -28 pt emits again),
    //    and lifting finger does NOT emit a normal .backspace.
    let tracker = MultiTouchKeyTracker()
    _ = tracker.touchBegan(id: "t1", at: startPoint, in: canvasSize, keys: [backspace], snapGapRadius: 12)
    let step1 = tracker.touchMoved(id: "t1", to: CGPoint(x: startPoint.x - 30, y: startPoint.y))
    #expect(step1.contains(.backspaceSwipeDeleteWord))

    let step2 = tracker.touchMoved(id: "t1", to: CGPoint(x: startPoint.x - 62, y: startPoint.y))
    #expect(step2.contains(.backspaceSwipeDeleteWord))

    // Long-press tick after horizontal swipe must be ignored (no accidental repeat delete).
    let tickAfterSwipe = tracker.handleLongPressTick(id: "t1")
    #expect(tickAfterSwipe.isEmpty)

    // Reversing right past +28 pt from current anchor emits .backspaceSwipeUndo.
    let undoEvents = tracker.touchMoved(id: "t1", to: CGPoint(x: startPoint.x - 28, y: startPoint.y))
    #expect(undoEvents.contains(.backspaceSwipeUndo))

    let endEvents = tracker.touchEnded(id: "t1", at: CGPoint(x: startPoint.x - 28, y: startPoint.y))
    #expect(!endEvents.contains(.action(.backspace)))

    // 2. Normal tap without horizontal swipe still emits .backspace on touchEnded.
    _ = tracker.touchBegan(id: "t2", at: startPoint, in: canvasSize, keys: [backspace], snapGapRadius: 12)
    let normalEnd = tracker.touchEnded(id: "t2", at: CGPoint(x: startPoint.x - 5, y: startPoint.y))
    #expect(normalEnd.contains(.action(.backspace)))
}
