import Foundation

/// Vertical navigation direction for full-canvas cursor trackpad mode.
public enum TrackpadVerticalDirection: Sendable {
    case up
    case down
}

/// Computes character offset deltas for vertical cursor movement using real `\n` line
/// boundaries when present, falling back to CJK/Latin visual-width line estimation on wrapped text.
public enum TrackpadLineNavigator {
    private static let targetVisualLineUnits: Double = 48.0
    private static let minWrappedCharJump = 12
    private static let maxWrappedCharJump = 48

    /// Returns a signed character offset suitable for `UITextDocumentProxy.adjustTextPosition(byCharacterOffset:)`.
    public static func characterOffset(
        direction: TrackpadVerticalDirection,
        beforeCursor: String,
        afterCursor: String
    ) -> Int {
        switch direction {
        case .up:
            return offsetMovingUp(beforeCursor: beforeCursor)
        case .down:
            return offsetMovingDown(beforeCursor: beforeCursor, afterCursor: afterCursor)
        }
    }

    private static func offsetMovingUp(beforeCursor: String) -> Int {
        guard !beforeCursor.isEmpty else { return 0 }
        let beforeChars = Array(beforeCursor)

        if let currentNewlineIdx = beforeChars.lastIndex(where: { $0.isNewline }) {
            let column = beforeChars.count - (currentNewlineIdx + 1)
            let prevLineStart: Int
            if currentNewlineIdx > 0,
               let prevNewlineIdx = beforeChars[0..<currentNewlineIdx].lastIndex(where: { $0.isNewline }) {
                prevLineStart = prevNewlineIdx + 1
            } else {
                prevLineStart = 0
            }
            let prevLineLength = currentNewlineIdx - prevLineStart
            let targetIndex = prevLineStart + min(column, prevLineLength)
            return targetIndex - beforeChars.count
        }

        let jump = estimatedWrappedCharCount(in: beforeChars.reversed())
        return -min(jump, beforeChars.count)
    }

    private static func offsetMovingDown(beforeCursor: String, afterCursor: String) -> Int {
        guard !afterCursor.isEmpty else { return 0 }
        let beforeChars = Array(beforeCursor)
        let afterChars = Array(afterCursor)

        if let nextNewlineIdx = afterChars.firstIndex(where: { $0.isNewline }) {
            let column: Int
            if let currentNewlineIdx = beforeChars.lastIndex(where: { $0.isNewline }) {
                column = beforeChars.count - (currentNewlineIdx + 1)
            } else {
                column = beforeChars.count
            }

            let nextLineStart = nextNewlineIdx + 1
            let nextLineEnd: Int
            if nextLineStart < afterChars.count,
               let followingNewlineIdx = afterChars[nextLineStart...].firstIndex(where: { $0.isNewline }) {
                nextLineEnd = followingNewlineIdx
            } else {
                nextLineEnd = afterChars.count
            }
            let nextLineLength = nextLineEnd - nextLineStart
            return nextLineStart + min(column, nextLineLength)
        }

        let jump = estimatedWrappedCharCount(in: afterChars)
        return min(jump, afterChars.count)
    }

    private static func estimatedWrappedCharCount<S: Sequence>(in chars: S) -> Int where S.Element == Character {
        var units = 0.0
        var count = 0
        for ch in chars {
            units += visualWidthUnits(for: ch)
            count += 1
            if units >= targetVisualLineUnits || count >= maxWrappedCharJump {
                break
            }
        }
        return min(max(count, minWrappedCharJump), maxWrappedCharJump)
    }

    private static func visualWidthUnits(for character: Character) -> Double {
        if character.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) {
            return 2.0
        }
        guard let scalar = character.unicodeScalars.first else { return 1.0 }
        if scalar.isASCII {
            return 1.0
        }
        // CJK Unified Ideographs, punctuation, fullwidth forms, Hiragana/Katakana, Hangul, Emoji.
        switch scalar.value {
        case 0x1100...0x115F,
             0x2E80...0x303E,
             0x3041...0x33FF,
             0x3400...0x4DBF,
             0x4E00...0x9FFF,
             0xAC00...0xD7A3,
             0xF900...0xFAFF,
             0xFE10...0xFE6F,
             0xFF01...0xFF60,
             0xFFE0...0xFFE6,
             0x1F300...0x1FAFF:
            return 2.0
        default:
            return 1.0
        }
    }
}
