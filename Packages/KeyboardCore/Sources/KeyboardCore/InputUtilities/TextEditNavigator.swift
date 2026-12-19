import Foundation

/// Pure-Swift cursor movement and line-deletion helpers for the F09 quick text-edit overlay.
/// Operates strictly within iOS `UITextDocumentProxy` context boundaries (`documentContextBeforeInput` / `AfterInput`).
public enum TextEditNavigator: Sendable {
    public static let maxJumpCharacters = 500

    public static let sentenceBoundaryCharacters: Set<Character> = [
        "\n", "\r", "。", "！", "？", "；", ".", "!", "?", ";",
    ]

    /// Computes the negative character offset to jump to the start of the current sentence or line.
    /// Stops just after the nearest preceding newline or sentence punctuation; if the cursor is already
    /// right after a boundary, skips that boundary so repeated taps step back sentence-by-sentence.
    public static func offsetToLineOrSentenceStart(before contextBefore: String?) -> Int {
        guard let contextBefore, !contextBefore.isEmpty else { return 0 }
        let chars = Array(contextBefore)
        var index = chars.count - 1

        // If cursor sits right after whitespace/boundary, step past one immediate boundary block.
        while index >= 0 && (chars[index] == " " || chars[index] == "\t") {
            index -= 1
        }
        if index >= 0 && sentenceBoundaryCharacters.contains(chars[index]) {
            index -= 1
            while index >= 0 && (chars[index] == " " || chars[index] == "\t") {
                index -= 1
            }
        }

        // Scan backward until the next boundary character.
        while index >= 0 && !sentenceBoundaryCharacters.contains(chars[index]) {
            index -= 1
        }

        let targetIndex = index + 1
        let distance = min(chars.count - targetIndex, maxJumpCharacters)
        return distance > 0 ? -distance : 0
    }

    /// Computes the positive character offset to jump to the end of the current sentence or line.
    /// Stops right before a newline, or right after sentence-ending punctuation.
    public static func offsetToLineOrSentenceEnd(after contextAfter: String?) -> Int {
        guard let contextAfter, !contextAfter.isEmpty else { return 0 }
        let chars = Array(contextAfter)
        var index = 0

        // Skip leading spaces so repeated taps advance cleanly.
        while index < chars.count && (chars[index] == " " || chars[index] == "\t") {
            index += 1
        }
        if index < chars.count && (chars[index] == "\n" || chars[index] == "\r") {
            return min(index + 1, maxJumpCharacters)
        }

        while index < chars.count {
            let ch = chars[index]
            if ch == "\n" || ch == "\r" {
                break
            }
            index += 1
            if sentenceBoundaryCharacters.contains(ch) {
                break
            }
        }

        return min(index, maxJumpCharacters)
    }

    /// Computes how many characters to delete backward to clear the current line (up to, not including, `\n`).
    public static func deleteCurrentLineCount(before contextBefore: String?) -> Int {
        guard let contextBefore, !contextBefore.isEmpty else { return 0 }
        let chars = Array(contextBefore)
        var count = 0
        for ch in chars.reversed() {
            if ch == "\n" || ch == "\r" {
                break
            }
            count += 1
            if count >= maxJumpCharacters {
                break
            }
        }
        return count
    }

    /// Extracts the exact trailing substring that will be removed by `deleteCount` backward deletions,
    /// enabling one-tap undo in the quick text-edit overlay.
    public static func extractDeletedText(before contextBefore: String?, deleteCount: Int) -> String {
        guard let contextBefore, !contextBefore.isEmpty, deleteCount > 0 else { return "" }
        let actualCount = min(deleteCount, contextBefore.count)
        return String(contextBefore.suffix(actualCount))
    }
}
