import CoreGraphics
import Foundation
import KeyboardCore

/// Output event produced by `MultiTouchKeyTracker` from raw multi-touch updates.
public enum TouchKeyEvent: Equatable, Sendable {
    case action(KeyAction)
    case cursorMove(delta: Int)
    case backspaceSwipeDeleteWord
    case backspaceSwipeUndo
    case previewChanged(keyID: UUID?, label: String?)
    case longPressCandidatesChanged(keyID: UUID?, candidates: [String], selectedIndex: Int?)
}

/// Pure-Swift multi-touch state machine supporting two-thumb roll-over,
/// 4-way swipe actions, long-press multi-candidate drag selection,
/// spacebar long-press cursor drag, and backspace repeat/swipe.
public final class MultiTouchKeyTracker {
    private struct ActiveTouch {
        let id: AnyHashable
        let key: CanvasKeySpec
        let startPoint: CGPoint
        var lastPoint: CGPoint
        var hasEmitted: Bool
        var isCursorMode: Bool
        var isRepeatingBackspace: Bool
        var isBackspaceSwiping: Bool
        var isLongPressCandidateMode: Bool
        var longPressCandidates: [String]
        var longPressSelectedIndex: Int
        var longPressAnchorX: CGFloat
        var backspaceAnchorX: CGFloat
        var cursorAccumulatorX: CGFloat
        var currentPreviewLabel: String?
    }

    public let swipeThresholdPt: CGFloat
    public let cursorStepPt: CGFloat
    public let backspaceSwipeStepPt: CGFloat
    public let candidateCellWidthPt: CGFloat

    private var activeTouches: [AnyHashable: ActiveTouch] = [:]
    private var pressOrder: [AnyHashable] = []

    public init(
        swipeThresholdPt: CGFloat = 22.0,
        cursorStepPt: CGFloat = 10.0,
        backspaceSwipeStepPt: CGFloat = 28.0,
        candidateCellWidthPt: CGFloat = 38.0
    ) {
        self.swipeThresholdPt = (swipeThresholdPt.isFinite && swipeThresholdPt > 0) ? swipeThresholdPt : 22.0
        self.cursorStepPt = (cursorStepPt.isFinite && cursorStepPt > 0) ? cursorStepPt : 10.0
        self.backspaceSwipeStepPt = (backspaceSwipeStepPt.isFinite && backspaceSwipeStepPt > 0) ? backspaceSwipeStepPt : 28.0
        self.candidateCellWidthPt = (candidateCellWidthPt.isFinite && candidateCellWidthPt > 0) ? candidateCellWidthPt : 38.0
    }

    /// IDs of keys currently held down by at least one active touch.
    public var pressedKeyIDs: Set<UUID> {
        Set(activeTouches.values.map { $0.key.id })
    }

    /// Returns the key spec bound to an active touch, if any.
    public func key(for id: AnyHashable) -> CanvasKeySpec? {
        activeTouches[id]?.key
    }

    /// Returns `true` while the specified touch is actively dragging the text cursor.
    public func isInCursorMode(id: AnyHashable) -> Bool {
        activeTouches[id]?.isCursorMode ?? false
    }

    /// Returns `true` while the specified touch is selecting from a long-press candidate bubble.
    public func isInLongPressCandidateMode(id: AnyHashable) -> Bool {
        activeTouches[id]?.isLongPressCandidateMode ?? false
    }

    /// Returns `true` if ending `id` at `point` would resolve as a clean primary tap (no swipe, cursor, or long-press).
    public func isCleanPrimaryTap(id: AnyHashable, at point: CGPoint) -> Bool {
        guard let touch = activeTouches[id],
              !touch.hasEmitted,
              !touch.isCursorMode,
              !touch.isRepeatingBackspace,
              !touch.isBackspaceSwiping,
              !touch.isLongPressCandidateMode else {
            return false
        }
        let endPoint = (point.x.isFinite && point.y.isFinite) ? point : touch.lastPoint
        let dx = endPoint.x - touch.startPoint.x
        let dy = endPoint.y - touch.startPoint.y
        return hypot(dx, dy) < swipeThresholdPt
    }

    /// Registers a new touch down on the key canvas.
    /// Any earlier uncommitted non-cursor touches are flushed immediately in press order
    /// so rapid two-thumb roll-over never drops a keystroke.
    public func touchBegan(
        id: AnyHashable,
        at point: CGPoint,
        in canvasSize: CGSize,
        keys: [CanvasKeySpec],
        snapGapRadius: Double
    ) -> [TouchKeyEvent] {
        guard point.x.isFinite, point.y.isFinite else { return [] }

        if activeTouches.removeValue(forKey: id) != nil {
            pressOrder.removeAll { $0 == id }
        }

        guard let hitKey = HitTestEngine.hitKey(
            at: point,
            in: canvasSize,
            keys: keys,
            snapGapRadius: snapGapRadius
        ) else {
            return []
        }

        var events: [TouchKeyEvent] = []

        for earlierID in pressOrder {
            guard var earlier = activeTouches[earlierID],
                  !earlier.hasEmitted,
                  !earlier.isCursorMode,
                  !earlier.isLongPressCandidateMode else {
                continue
            }
            let resolved = resolve(key: earlier.key, start: earlier.startPoint, end: earlier.lastPoint)
            earlier.hasEmitted = true
            activeTouches[earlierID] = earlier
            events.append(.action(resolved.action))
        }

        let newTouch = ActiveTouch(
            id: id,
            key: hitKey,
            startPoint: point,
            lastPoint: point,
            hasEmitted: false,
            isCursorMode: false,
            isRepeatingBackspace: false,
            isBackspaceSwiping: false,
            isLongPressCandidateMode: false,
            longPressCandidates: [],
            longPressSelectedIndex: 0,
            longPressAnchorX: point.x,
            backspaceAnchorX: point.x,
            cursorAccumulatorX: 0,
            currentPreviewLabel: hitKey.label
        )
        activeTouches[id] = newTouch
        pressOrder.append(id)
        events.append(.previewChanged(keyID: hitKey.id, label: hitKey.label))
        return events
    }

    /// Updates touch location, emitting cursor deltas, candidate bubble selection updates,
    /// or updated 4-way swipe preview labels.
    public func touchMoved(id: AnyHashable, to point: CGPoint) -> [TouchKeyEvent] {
        guard point.x.isFinite, point.y.isFinite,
              var touch = activeTouches[id] else {
            return []
        }

        if touch.isLongPressCandidateMode {
            touch.lastPoint = point
            let count = touch.longPressCandidates.count
            guard count > 0 else {
                activeTouches[id] = touch
                return []
            }
            let offsetSteps = Int(floor((point.x - touch.longPressAnchorX) / candidateCellWidthPt))
            let nextIndex = min(max(0, offsetSteps), count - 1)
            if nextIndex != touch.longPressSelectedIndex {
                touch.longPressSelectedIndex = nextIndex
                activeTouches[id] = touch
                return [
                    .longPressCandidatesChanged(
                        keyID: touch.key.id,
                        candidates: touch.longPressCandidates,
                        selectedIndex: nextIndex
                    )
                ]
            }
            activeTouches[id] = touch
            return []
        }

        if touch.isCursorMode {
            let deltaX = point.x - touch.lastPoint.x
            touch.lastPoint = point
            touch.cursorAccumulatorX += deltaX
            let steps = Int(touch.cursorAccumulatorX / cursorStepPt)
            if steps != 0 {
                touch.cursorAccumulatorX -= CGFloat(steps) * cursorStepPt
                activeTouches[id] = touch
                return [.cursorMove(delta: steps)]
            }
            activeTouches[id] = touch
            return []
        }

        if touch.key.primaryAction == .backspace && !touch.isRepeatingBackspace {
            touch.lastPoint = point
            let dxFromAnchor = point.x - touch.backspaceAnchorX
            let horizontalDominant = touch.isBackspaceSwiping
                || abs(point.x - touch.startPoint.x) > abs(point.y - touch.startPoint.y)
            if horizontalDominant {
                if dxFromAnchor <= -backspaceSwipeStepPt {
                    touch.isBackspaceSwiping = true
                    touch.hasEmitted = true
                    touch.backspaceAnchorX = point.x
                    activeTouches[id] = touch
                    return [.backspaceSwipeDeleteWord]
                }
                if dxFromAnchor >= backspaceSwipeStepPt {
                    touch.isBackspaceSwiping = true
                    touch.hasEmitted = true
                    touch.backspaceAnchorX = point.x
                    activeTouches[id] = touch
                    return [.backspaceSwipeUndo]
                }
            }
            activeTouches[id] = touch
            return []
        }

        touch.lastPoint = point
        guard !touch.hasEmitted else {
            activeTouches[id] = touch
            return []
        }

        let resolved = resolve(key: touch.key, start: touch.startPoint, end: point)
        if resolved.label != touch.currentPreviewLabel {
            touch.currentPreviewLabel = resolved.label
            activeTouches[id] = touch
            return [.previewChanged(keyID: touch.key.id, label: resolved.label)]
        }

        activeTouches[id] = touch
        return []
    }

    /// Handles a long-press timer tick for an active touch:
    /// backspace repeats deletion, spacebar enters cursor drag mode,
    /// keys with `longPressCandidates` open the candidate bubble,
    /// and keys with `longPressAction` emit that action once.
    public func handleLongPressTick(id: AnyHashable) -> [TouchKeyEvent] {
        guard var touch = activeTouches[id],
              !touch.isCursorMode,
              !touch.isLongPressCandidateMode else {
            return []
        }

        if touch.key.primaryAction == .backspace && !touch.isBackspaceSwiping && (!touch.hasEmitted || touch.isRepeatingBackspace) {
            touch.hasEmitted = true
            touch.isRepeatingBackspace = true
            activeTouches[id] = touch
            return [.action(.backspace)]
        }

        guard !touch.hasEmitted else { return [] }

        let distance = hypot(touch.lastPoint.x - touch.startPoint.x, touch.lastPoint.y - touch.startPoint.y)
        guard distance < swipeThresholdPt else { return [] }

        if touch.key.primaryAction == .space {
            touch.isCursorMode = true
            touch.hasEmitted = true
            touch.cursorAccumulatorX = 0
            touch.currentPreviewLabel = nil
            activeTouches[id] = touch
            return [.previewChanged(keyID: nil, label: nil)]
        }

        if let candidates = touch.key.longPressCandidates, !candidates.isEmpty {
            touch.isLongPressCandidateMode = true
            touch.hasEmitted = true
            touch.longPressCandidates = candidates
            touch.longPressSelectedIndex = 0
            touch.longPressAnchorX = touch.lastPoint.x
            touch.currentPreviewLabel = nil
            activeTouches[id] = touch
            return [
                .previewChanged(keyID: nil, label: nil),
                .longPressCandidatesChanged(keyID: touch.key.id, candidates: candidates, selectedIndex: 0),
            ]
        }

        if let longPressAction = touch.key.longPressAction {
            touch.hasEmitted = true
            touch.currentPreviewLabel = nil
            activeTouches[id] = touch
            return [
                .action(longPressAction),
                .previewChanged(keyID: touch.key.id, label: nil),
            ]
        }

        return []
    }

    /// Completes a touch, emitting its resolved tap/swipe/candidate action if not already fired.
    public func touchEnded(id: AnyHashable, at point: CGPoint) -> [TouchKeyEvent] {
        guard let touch = activeTouches.removeValue(forKey: id) else {
            return []
        }
        pressOrder.removeAll { $0 == id }

        var events: [TouchKeyEvent] = []
        if touch.isLongPressCandidateMode {
            let count = touch.longPressCandidates.count
            if count > 0 {
                let idx = min(max(0, touch.longPressSelectedIndex), count - 1)
                events.append(.action(.insertText(touch.longPressCandidates[idx])))
            }
            events.append(.longPressCandidatesChanged(keyID: nil, candidates: [], selectedIndex: nil))
        } else if touch.isCursorMode {
            if point.x.isFinite {
                let totalX = touch.cursorAccumulatorX + (point.x - touch.lastPoint.x)
                let steps = Int(totalX / cursorStepPt)
                if steps != 0 {
                    events.append(.cursorMove(delta: steps))
                }
            }
        } else if !touch.hasEmitted {
            let endPoint = (point.x.isFinite && point.y.isFinite) ? point : touch.lastPoint
            let resolved = resolve(key: touch.key, start: touch.startPoint, end: endPoint)
            events.append(.action(resolved.action))
        }

        events.append(currentPreviewEvent())
        return events
    }

    /// Cancels an active touch without emitting any key action.
    public func touchCancelled(id: AnyHashable) -> [TouchKeyEvent] {
        guard let touch = activeTouches.removeValue(forKey: id) else {
            return []
        }
        pressOrder.removeAll { $0 == id }
        var events: [TouchKeyEvent] = []
        if touch.isLongPressCandidateMode {
            events.append(.longPressCandidatesChanged(keyID: nil, candidates: [], selectedIndex: nil))
        }
        events.append(currentPreviewEvent())
        return events
    }

    /// Clears all tracked touches without emitting actions.
    public func reset() -> [TouchKeyEvent] {
        guard !activeTouches.isEmpty else { return [] }
        let hadCandidates = activeTouches.values.contains { $0.isLongPressCandidateMode }
        activeTouches.removeAll()
        pressOrder.removeAll()
        var events: [TouchKeyEvent] = [.previewChanged(keyID: nil, label: nil)]
        if hadCandidates {
            events.append(.longPressCandidatesChanged(keyID: nil, candidates: [], selectedIndex: nil))
        }
        return events
    }

    private func resolve(key: CanvasKeySpec, start: CGPoint, end: CGPoint) -> (action: KeyAction, label: String) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        if abs(dy) >= abs(dx) {
            if dy <= -swipeThresholdPt, let swipeUpAction = key.swipeUpAction {
                return (swipeUpAction, key.swipeUpLabel ?? key.label)
            }
            if dy >= swipeThresholdPt, let swipeDownAction = key.swipeDownAction {
                return (swipeDownAction, key.swipeDownLabel ?? key.label)
            }
        } else if key.primaryAction != .backspace {
            if dx <= -swipeThresholdPt, let swipeLeftAction = key.swipeLeftAction {
                return (swipeLeftAction, key.swipeLeftLabel ?? key.label)
            }
            if dx >= swipeThresholdPt, let swipeRightAction = key.swipeRightAction {
                return (swipeRightAction, key.swipeRightLabel ?? key.label)
            }
        }
        return (key.primaryAction, key.label)
    }

    private func currentPreviewEvent() -> TouchKeyEvent {
        for touchID in pressOrder.reversed() {
            if let touch = activeTouches[touchID],
               !touch.hasEmitted,
               !touch.isCursorMode,
               !touch.isLongPressCandidateMode {
                return .previewChanged(keyID: touch.key.id, label: touch.currentPreviewLabel)
            }
        }
        return .previewChanged(keyID: nil, label: nil)
    }
}
