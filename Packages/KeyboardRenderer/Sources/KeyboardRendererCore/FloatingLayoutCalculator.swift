import CoreGraphics
import Foundation

/// Persisted state for the F10 floating draggable keyboard mode.
public struct FloatingKeyboardState: Codable, Equatable, Hashable, Sendable {
    public static let minWidthFraction: Double = 0.65
    public static let maxWidthFraction: Double = 0.85
    public static let defaultWidthFraction: Double = 0.78

    public var isEnabled: Bool
    /// Floating keyboard width as a fraction of available container width (`0.65...0.85`).
    public var widthFraction: Double
    /// Normalized horizontal dock position (`0.0` = left edge, `0.5` = centered, `1.0` = right edge).
    public var normalizedOriginX: Double

    public init(
        isEnabled: Bool = false,
        widthFraction: Double = FloatingKeyboardState.defaultWidthFraction,
        normalizedOriginX: Double = 0.5
    ) {
        self.isEnabled = isEnabled
        self.widthFraction = widthFraction
        self.normalizedOriginX = normalizedOriginX
    }

    public func sanitized() -> FloatingKeyboardState {
        let safeWidth: Double
        if widthFraction.isFinite {
            safeWidth = min(max(widthFraction, Self.minWidthFraction), Self.maxWidthFraction)
        } else {
            safeWidth = Self.defaultWidthFraction
        }
        let safeOriginX: Double
        if normalizedOriginX.isFinite {
            safeOriginX = min(max(normalizedOriginX, 0.0), 1.0)
        } else {
            safeOriginX = 0.5
        }
        return FloatingKeyboardState(
            isEnabled: isEnabled,
            widthFraction: safeWidth,
            normalizedOriginX: safeOriginX
        )
    }

    /// Cycles floating width across 3 ergonomic presets (70% -> 78% -> 85% -> 70%).
    public func steppedWidth() -> FloatingKeyboardState {
        var copy = sanitized()
        if copy.widthFraction < 0.74 {
            copy.widthFraction = 0.78
        } else if copy.widthFraction < 0.82 {
            copy.widthFraction = 0.85
        } else {
            copy.widthFraction = 0.70
        }
        return copy
    }
}

/// Computed layout rectangles for the keyboard when floating mode is enabled or disabled.
public struct FloatingLayoutResult: Equatable, Sendable {
    public let isFloatingActive: Bool
    public let containerFrame: CGRect
    public let dragBarFrame: CGRect?
    public let topBarFrame: CGRect
    public let keyAreaFrame: CGRect

    public init(
        isFloatingActive: Bool,
        containerFrame: CGRect,
        dragBarFrame: CGRect?,
        topBarFrame: CGRect,
        keyAreaFrame: CGRect
    ) {
        self.isFloatingActive = isFloatingActive
        self.containerFrame = containerFrame
        self.dragBarFrame = dragBarFrame
        self.topBarFrame = topBarFrame
        self.keyAreaFrame = keyAreaFrame
    }
}

/// Pure-Swift geometry calculator for F10 floating draggable keyboard mode with rotation-safe clamping.
public enum FloatingLayoutCalculator: Sendable {
    public static let minContainerWidthPt: CGFloat = 320.0
    public static let minFloatingWidthPt: CGFloat = 240.0
    public static let dragBarHeightPt: CGFloat = 26.0
    public static let edgePaddingPt: CGFloat = 6.0

    public static func layout(
        bounds: CGRect,
        topBarHeight: CGFloat,
        state: FloatingKeyboardState
    ) -> FloatingLayoutResult {
        let clampedTop = min(max(0, topBarHeight), max(0, bounds.height))
        let cleanState = state.sanitized()

        guard cleanState.isEnabled,
              bounds.width.isFinite,
              bounds.height.isFinite,
              bounds.width >= minContainerWidthPt,
              bounds.height >= clampedTop + dragBarHeightPt + 80 else {
            return FloatingLayoutResult(
                isFloatingActive: false,
                containerFrame: bounds,
                dragBarFrame: nil,
                topBarFrame: CGRect(x: 0, y: 0, width: bounds.width, height: clampedTop),
                keyAreaFrame: CGRect(
                    x: 0,
                    y: clampedTop,
                    width: bounds.width,
                    height: max(0, bounds.height - clampedTop)
                )
            )
        }

        let maxUsableWidth = max(minFloatingWidthPt, bounds.width - edgePaddingPt * 2)
        let desiredWidth = bounds.width * CGFloat(cleanState.widthFraction)
        let floatingWidth = min(maxUsableWidth, max(minFloatingWidthPt, desiredWidth))
        let travelSpan = max(0, bounds.width - floatingWidth - edgePaddingPt * 2)
        let originX = edgePaddingPt + CGFloat(cleanState.normalizedOriginX) * travelSpan

        let container = CGRect(x: originX, y: 0, width: floatingWidth, height: bounds.height)
        let dragBar = CGRect(x: originX, y: 0, width: floatingWidth, height: dragBarHeightPt)
        let topBar = CGRect(x: originX, y: dragBarHeightPt, width: floatingWidth, height: clampedTop)
        let keyArea = CGRect(
            x: originX,
            y: dragBarHeightPt + clampedTop,
            width: floatingWidth,
            height: max(0, bounds.height - dragBarHeightPt - clampedTop)
        )
        return FloatingLayoutResult(
            isFloatingActive: true,
            containerFrame: container,
            dragBarFrame: dragBar,
            topBarFrame: topBar,
            keyAreaFrame: keyArea
        )
    }

    /// Updates `normalizedOriginX` from a horizontal drag delta, clamped safely to `[0.0, 1.0]`.
    public static func updatedNormalizedOriginX(
        currentNormalizedX: Double,
        dragDeltaX: CGFloat,
        boundsWidth: CGFloat,
        widthFraction: Double
    ) -> Double {
        guard dragDeltaX.isFinite, boundsWidth.isFinite, boundsWidth >= minContainerWidthPt else {
            return min(max(currentNormalizedX.isFinite ? currentNormalizedX : 0.5, 0.0), 1.0)
        }
        let clampedFraction = min(max(widthFraction, FloatingKeyboardState.minWidthFraction), FloatingKeyboardState.maxWidthFraction)
        let maxUsableWidth = max(minFloatingWidthPt, boundsWidth - edgePaddingPt * 2)
        let floatingWidth = min(maxUsableWidth, max(minFloatingWidthPt, boundsWidth * CGFloat(clampedFraction)))
        let travelSpan = boundsWidth - floatingWidth - edgePaddingPt * 2
        guard travelSpan > 1 else { return 0.5 }
        let base = min(max(currentNormalizedX.isFinite ? currentNormalizedX : 0.5, 0.0), 1.0)
        let next = base + Double(dragDeltaX / travelSpan)
        return min(max(next, 0.0), 1.0)
    }
}
