import CoreGraphics
import Foundation
import KeyboardCore
import Testing
@testable import KeyboardRendererCore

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

private func actions(from events: [TouchKeyEvent]) -> [KeyAction] {
    events.compactMap { event in
        if case let .action(action) = event {
            return action
        }
        return nil
    }
}

private func cursorDeltas(from events: [TouchKeyEvent]) -> [Int] {
    events.compactMap { event in
        if case let .cursorMove(delta) = event {
            return delta
        }
        return nil
    }
}

@Test func twoThumbRolloverEmitsInPressOrderWithoutDropping() {
    let canvasSize = CGSize(width: 400, height: 200)
    let keyN = CanvasKeySpec.mock(
        frame: NormalizedRect(x: 0.0, y: 0.0, width: 0.2, height: 0.5),
        label: "n"
    )
    let keyI = CanvasKeySpec.mock(
        frame: NormalizedRect(x: 0.5, y: 0.0, width: 0.2, height: 0.5),
        label: "i"
    )
    let keys = [keyN, keyI]
    let tracker = MultiTouchKeyTracker()

    var emitted: [KeyAction] = []
    emitted += actions(from: tracker.touchBegan(id: 1, at: CGPoint(x: 40, y: 50), in: canvasSize, keys: keys, snapGapRadius: 12))
    #expect(emitted.isEmpty)

    emitted += actions(from: tracker.touchBegan(id: 2, at: CGPoint(x: 240, y: 50), in: canvasSize, keys: keys, snapGapRadius: 12))
    #expect(emitted == [.character("n")])

    emitted += actions(from: tracker.touchEnded(id: 1, at: CGPoint(x: 40, y: 50)))
    #expect(emitted == [.character("n")])

    emitted += actions(from: tracker.touchEnded(id: 2, at: CGPoint(x: 240, y: 50)))
    #expect(emitted == [.character("n"), .character("i")])
}

@Test func verticalSwipeTriggersSwipeUpAndSwipeDownAt22Pt() {
    let canvasSize = CGSize(width: 400, height: 200)
    let keyQ = CanvasKeySpec(
        frame: NormalizedRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4),
        label: "q",
        swipeUpLabel: "1",
        swipeDownLabel: "!",
        primaryAction: .character("q"),
        swipeUpAction: .insertText("1"),
        swipeDownAction: .insertText("!")
    )
    let keys = [keyQ]
    let start = CGPoint(x: 100, y: 80)
    let tracker = MultiTouchKeyTracker()

    // Upward -25 pt -> swipeUpAction
    _ = tracker.touchBegan(id: 1, at: start, in: canvasSize, keys: keys, snapGapRadius: 12)
    let upEvents = tracker.touchEnded(id: 1, at: CGPoint(x: start.x, y: start.y - 25))
    #expect(actions(from: upEvents) == [.insertText("1")])

    // Downward +25 pt -> swipeDownAction
    _ = tracker.touchBegan(id: 2, at: start, in: canvasSize, keys: keys, snapGapRadius: 12)
    let downEvents = tracker.touchEnded(id: 2, at: CGPoint(x: start.x, y: start.y + 25))
    #expect(actions(from: downEvents) == [.insertText("!")])

    // Short drag +10 pt -> primaryAction
    _ = tracker.touchBegan(id: 3, at: start, in: canvasSize, keys: keys, snapGapRadius: 12)
    let tapEvents = tracker.touchEnded(id: 3, at: CGPoint(x: start.x, y: start.y + 10))
    #expect(actions(from: tapEvents) == [.character("q")])
}

@Test func diagonalSlideDoesNotTriggerVerticalSwipe() {
    let canvasSize = CGSize(width: 400, height: 200)
    let keyQ = CanvasKeySpec(
        frame: NormalizedRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4),
        label: "q",
        swipeUpLabel: "1",
        swipeDownLabel: "!",
        primaryAction: .character("q"),
        swipeUpAction: .insertText("1"),
        swipeDownAction: .insertText("!")
    )
    let start = CGPoint(x: 100, y: 80)
    let tracker = MultiTouchKeyTracker()

    // Diagonal upward (dx=40, dy=-25): horizontal dominates -> primaryAction
    _ = tracker.touchBegan(id: 1, at: start, in: canvasSize, keys: [keyQ], snapGapRadius: 12)
    let diagonalUp = tracker.touchEnded(id: 1, at: CGPoint(x: start.x + 40, y: start.y - 25))
    #expect(actions(from: diagonalUp) == [.character("q")])

    // Diagonal downward (dx=40, dy=25): horizontal dominates -> primaryAction
    _ = tracker.touchBegan(id: 2, at: start, in: canvasSize, keys: [keyQ], snapGapRadius: 12)
    let diagonalDown = tracker.touchEnded(id: 2, at: CGPoint(x: start.x + 40, y: start.y + 25))
    #expect(actions(from: diagonalDown) == [.character("q")])

    // Vertical upward (dx=8, dy=-25): vertical dominates -> swipeUpAction
    _ = tracker.touchBegan(id: 3, at: start, in: canvasSize, keys: [keyQ], snapGapRadius: 12)
    let verticalUp = tracker.touchEnded(id: 3, at: CGPoint(x: start.x + 8, y: start.y - 25))
    #expect(actions(from: verticalUp) == [.insertText("1")])
}

@Test func spacebarLongPressDragEmitsCursorDeltasWithoutSpaceOutput() {
    let canvasSize = CGSize(width: 400, height: 200)
    let spaceKey = CanvasKeySpec.mock(
        frame: NormalizedRect(x: 0.2, y: 0.7, width: 0.6, height: 0.25),
        label: "空格",
        primaryAction: .space
    )
    let start = CGPoint(x: 200, y: 165)
    let tracker = MultiTouchKeyTracker()

    _ = tracker.touchBegan(id: 10, at: start, in: canvasSize, keys: [spaceKey], snapGapRadius: 12)
    _ = tracker.handleLongPressTick(id: 10)

    let moveRight = tracker.touchMoved(id: 10, to: CGPoint(x: start.x + 25, y: start.y))
    let moveLeft = tracker.touchMoved(id: 10, to: CGPoint(x: start.x - 5, y: start.y))
    let endEvents = tracker.touchEnded(id: 10, at: CGPoint(x: start.x - 5, y: start.y))

    let deltas = cursorDeltas(from: moveRight + moveLeft + endEvents)
    #expect(deltas.first.map { $0 > 0 } == true)
    #expect(deltas.contains { $0 < 0 })
    #expect(actions(from: moveRight + moveLeft + endEvents).isEmpty)
}

@Test func fallbackGlobeInjectionRequiredWhenCanvasMissingNextKeyboard() {
    let keysWithoutGlobe = [
        CanvasKeySpec.mock(frame: NormalizedRect(x: 0.0, y: 0.0, width: 0.2, height: 0.5), label: "q"),
        CanvasKeySpec.mock(frame: NormalizedRect(x: 0.2, y: 0.7, width: 0.6, height: 0.25), label: "空格", primaryAction: .space),
    ]
    let keysWithGlobe = keysWithoutGlobe + [
        CanvasKeySpec.mock(frame: NormalizedRect(x: 0.0, y: 0.7, width: 0.15, height: 0.25), label: "🌐", primaryAction: .nextKeyboard),
    ]

    #expect(KeyboardTopBarLayout.shouldInjectFallbackGlobe(needsInputModeSwitchKey: true, layerKeys: keysWithoutGlobe) == true)
    #expect(KeyboardTopBarLayout.shouldInjectFallbackGlobe(needsInputModeSwitchKey: true, layerKeys: keysWithGlobe) == false)
    #expect(KeyboardTopBarLayout.shouldInjectFallbackGlobe(needsInputModeSwitchKey: false, layerKeys: keysWithoutGlobe) == false)
}
