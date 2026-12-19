import Foundation
import KeyboardCore

/// Replaces redundant `.nextKeyboard` (🌐) keys on Face ID iPhones where iOS already draws
/// a system globe in the bottom safe area (`needsInputModeSwitchKey == false`).
public enum EffectiveKeyMapper {
    public static func effectiveKeys(
        for keys: [CanvasKeySpec],
        layer: LayerId,
        needsInputModeSwitchKey: Bool,
        autoHideRedundantGlobe: Bool,
        isChineseActive: Bool
    ) -> [CanvasKeySpec] {
        guard !needsInputModeSwitchKey, autoHideRedundantGlobe else {
            return keys
        }
        return keys.map { key in
            guard key.primaryAction == .nextKeyboard else { return key }
            var mapped = key
            switch layer {
            case .main:
                mapped.label = isChineseActive ? "，" : ","
                mapped.primaryAction = .character(",")
                mapped.swipeUpLabel = isChineseActive ? "。" : "."
                mapped.swipeUpAction = .character(".")
                mapped.swipeDownLabel = nil
                mapped.swipeDownAction = nil
                mapped.longPressAction = nil
            case .symbols:
                let punct = isChineseActive ? "、" : "/"
                mapped.label = punct
                mapped.primaryAction = .insertText(punct)
                mapped.swipeUpLabel = nil
                mapped.swipeUpAction = nil
                mapped.swipeDownLabel = nil
                mapped.swipeDownAction = nil
                mapped.longPressAction = nil
            case .numbers:
                mapped.label = "00"
                mapped.primaryAction = .insertText("00")
                mapped.swipeUpLabel = nil
                mapped.swipeUpAction = nil
                mapped.swipeDownLabel = nil
                mapped.swipeDownAction = nil
                mapped.longPressAction = nil
            }
            return mapped
        }
    }
}
