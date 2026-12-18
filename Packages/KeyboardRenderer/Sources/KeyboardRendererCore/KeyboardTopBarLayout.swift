import CoreGraphics
import Foundation
import KeyboardCore

/// Pure-Swift layout calculations for the fixed top bar (default 56 pt = 18 pt preedit + 38 pt strip).
public enum KeyboardTopBarLayout {
    public static let defaultTopBarHeight: CGFloat = 56.0
    public static let preeditStripHeight: CGFloat = 18.0
    public static let contentStripHeight: CGFloat = 38.0

    /// Returns `true` when iOS requires an input mode switch button and the active canvas
    /// layer does not expose a primary `.nextKeyboard` key.
    public static func shouldInjectFallbackGlobe(
        needsInputModeSwitchKey: Bool,
        layerKeys: [CanvasKeySpec]
    ) -> Bool {
        guard needsInputModeSwitchKey else { return false }
        return !layerKeys.contains { $0.primaryAction == .nextKeyboard }
    }

    /// Splits total top-bar height into preedit strip height and toolbar/candidate strip height.
    public static func splitHeights(totalHeight: CGFloat) -> (preeditHeight: CGFloat, contentHeight: CGFloat) {
        let safeTotal = (totalHeight.isFinite && totalHeight > 0) ? totalHeight : defaultTopBarHeight
        let preedit = min(preeditStripHeight, safeTotal * 0.35)
        let content = max(0, safeTotal - preedit)
        return (preedit, content)
    }
}
