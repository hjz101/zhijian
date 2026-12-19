import CoreGraphics
import Foundation
import KeyboardCore

/// Computed geometry for the key canvas area and optional one-handed side rail.
public struct OneHandedLayoutGeometry: Equatable, Sendable {
    public var keyAreaFrame: CGRect
    public var sideRailFrame: CGRect?
    public var effectiveMode: OneHandedMode

    public init(
        keyAreaFrame: CGRect,
        sideRailFrame: CGRect?,
        effectiveMode: OneHandedMode
    ) {
        self.keyAreaFrame = keyAreaFrame
        self.sideRailFrame = sideRailFrame
        self.effectiveMode = effectiveMode
    }
}

/// Pure-Swift layout calculator for universal 82% portrait one-handed mode.
/// Automatically disables one-handed narrowing in landscape (`bounds.width > 500`).
public enum OneHandedLayoutCalculator {
    public static let widthRatio: CGFloat = 0.82
    public static let maxPortraitWidth: CGFloat = 500.0

    public static func layout(
        bounds: CGRect,
        topBarHeight: CGFloat,
        requestedMode: OneHandedMode
    ) -> OneHandedLayoutGeometry {
        let clampedTop = min(max(0, topBarHeight), max(0, bounds.height))
        let areaHeight = max(0, bounds.height - clampedTop)
        let fullFrame = CGRect(x: 0, y: clampedTop, width: max(0, bounds.width), height: areaHeight)

        guard requestedMode != .off,
              bounds.width > 0,
              bounds.width <= maxPortraitWidth else {
            return OneHandedLayoutGeometry(
                keyAreaFrame: fullFrame,
                sideRailFrame: nil,
                effectiveMode: .off
            )
        }

        let keyWidth = floor(bounds.width * widthRatio)
        let railWidth = max(0, bounds.width - keyWidth)

        switch requestedMode {
        case .right:
            return OneHandedLayoutGeometry(
                keyAreaFrame: CGRect(x: railWidth, y: clampedTop, width: keyWidth, height: areaHeight),
                sideRailFrame: CGRect(x: 0, y: clampedTop, width: railWidth, height: areaHeight),
                effectiveMode: .right
            )
        case .left:
            return OneHandedLayoutGeometry(
                keyAreaFrame: CGRect(x: 0, y: clampedTop, width: keyWidth, height: areaHeight),
                sideRailFrame: CGRect(x: keyWidth, y: clampedTop, width: railWidth, height: areaHeight),
                effectiveMode: .left
            )
        case .off:
            return OneHandedLayoutGeometry(
                keyAreaFrame: fullFrame,
                sideRailFrame: nil,
                effectiveMode: .off
            )
        }
    }
}
