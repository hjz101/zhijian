import CoreGraphics
import Foundation
import KeyboardCore
import Testing
@testable import KeyboardRendererCore

@Test func testFourWaySwipeResolutionLeftRightUpDown() {
    let key = CanvasKeySpec(
        frame: NormalizedRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2),
        label: "a",
        swipeUpLabel: "1",
        swipeDownLabel: "2",
        swipeLeftLabel: "!",
        swipeRightLabel: "?",
        primaryAction: .character("a"),
        swipeUpAction: .insertText("1"),
        swipeDownAction: .insertText("2"),
        swipeLeftAction: .insertText("!"),
        swipeRightAction: .insertText("?")
    )
    let canvas = CGSize(width: 400, height: 240)
    let center = CGPoint(x: 120, y: 72)

    func performSwipe(dx: CGFloat, dy: CGFloat) -> [TouchKeyEvent] {
        let tracker = MultiTouchKeyTracker(swipeThresholdPt: 22)
        _ = tracker.touchBegan(id: 1, at: center, in: canvas, keys: [key], snapGapRadius: 12)
        _ = tracker.touchMoved(id: 1, to: CGPoint(x: center.x + dx, y: center.y + dy))
        return tracker.touchEnded(id: 1, at: CGPoint(x: center.x + dx, y: center.y + dy))
    }

    #expect(performSwipe(dx: -30, dy: 0).contains(.action(.insertText("!"))))
    #expect(performSwipe(dx: 30, dy: 0).contains(.action(.insertText("?"))))
    #expect(performSwipe(dx: 0, dy: -30).contains(.action(.insertText("1"))))
    #expect(performSwipe(dx: 0, dy: 30).contains(.action(.insertText("2"))))
    #expect(performSwipe(dx: 4, dy: 4).contains(.action(.character("a"))))
}

@Test func testBackspaceSwipeStillPrioritizesWordDeleteAndUndoOverSwipeLeftRight() {
    let backspace = CanvasKeySpec(
        frame: NormalizedRect(x: 0.8, y: 0.5, width: 0.2, height: 0.2),
        label: "⌫",
        swipeLeftLabel: "L",
        swipeRightLabel: "R",
        primaryAction: .backspace,
        swipeLeftAction: .insertText("L"),
        swipeRightAction: .insertText("R")
    )
    let canvas = CGSize(width: 400, height: 240)
    let start = CGPoint(x: 360, y: 144)

    let tracker = MultiTouchKeyTracker(swipeThresholdPt: 22, backspaceSwipeStepPt: 28)
    _ = tracker.touchBegan(id: 1, at: start, in: canvas, keys: [backspace], snapGapRadius: 12)
    let leftEvents = tracker.touchMoved(id: 1, to: CGPoint(x: start.x - 32, y: start.y))
    #expect(leftEvents == [.backspaceSwipeDeleteWord])

    let rightEvents = tracker.touchMoved(id: 1, to: CGPoint(x: start.x + 10, y: start.y))
    #expect(rightEvents == [.backspaceSwipeUndo])

    let endEvents = tracker.touchEnded(id: 1, at: CGPoint(x: start.x + 10, y: start.y))
    #expect(!endEvents.contains(.action(.insertText("L"))))
    #expect(!endEvents.contains(.action(.insertText("R"))))
}

@Test func testLongPressCandidatesDragSelectionAndCommit() {
    let punctKey = CanvasKeySpec(
        frame: NormalizedRect(x: 0.3, y: 0.3, width: 0.2, height: 0.2),
        label: "，",
        primaryAction: .insertText("，"),
        longPressAction: .insertText("X"),
        longPressCandidates: ["。", "，", "？", "！"]
    )
    let canvas = CGSize(width: 400, height: 240)
    let start = CGPoint(x: 160, y: 96)

    let tracker = MultiTouchKeyTracker(candidateCellWidthPt: 38)
    _ = tracker.touchBegan(id: 1, at: start, in: canvas, keys: [punctKey], snapGapRadius: 12)

    let tickEvents = tracker.handleLongPressTick(id: 1)
    #expect(tickEvents.contains(.longPressCandidatesChanged(keyID: punctKey.id, candidates: ["。", "，", "？", "！"], selectedIndex: 0)))
    #expect(!tickEvents.contains(.action(.insertText("X"))))

    let moveEvents = tracker.touchMoved(id: 1, to: CGPoint(x: start.x + 40, y: start.y))
    #expect(moveEvents == [.longPressCandidatesChanged(keyID: punctKey.id, candidates: ["。", "，", "？", "！"], selectedIndex: 1)])

    let moveFurther = tracker.touchMoved(id: 1, to: CGPoint(x: start.x + 80, y: start.y))
    #expect(moveFurther == [.longPressCandidatesChanged(keyID: punctKey.id, candidates: ["。", "，", "？", "！"], selectedIndex: 2)])

    let endEvents = tracker.touchEnded(id: 1, at: CGPoint(x: start.x + 80, y: start.y))
    #expect(endEvents.contains(.action(.insertText("？"))))
    #expect(endEvents.contains(.longPressCandidatesChanged(keyID: nil, candidates: [], selectedIndex: nil)))
    #expect(!endEvents.contains(.action(.insertText("，"))))
    #expect(!endEvents.contains(.action(.insertText("X"))))
}

@Test func testTrackpadGestureCalculatorHorizontalAndVerticalStepsWithDamping() {
    let calc = TrackpadGestureCalculator(horizontalStepPt: 9.0, verticalStepPt: 22.0)

    let h = calc.update(deltaX: 27.0, deltaY: 3.0)
    #expect(h.horizontalSteps == 3)
    #expect(h.verticalSteps == 0)

    let v = calc.update(deltaX: 2.0, deltaY: -44.0)
    #expect(v.horizontalSteps == 0)
    #expect(v.verticalSteps == -2)

    calc.reset()
    let damped = calc.update(deltaX: 18.0, deltaY: 5.0)
    #expect(damped.horizontalSteps == 2)
    #expect(damped.verticalSteps == 0)
}
