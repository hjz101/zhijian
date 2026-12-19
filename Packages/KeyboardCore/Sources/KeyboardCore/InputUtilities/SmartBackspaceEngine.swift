import Foundation

/// Computes a safe word/clause deletion span from `documentContextBeforeInput` for backspace swipe-left delete.
public enum SmartBackspaceEngine {
    public static let maxCharactersPerSwipe = 12

    public struct DeletionPlan: Equatable, Sendable {
        public var deleteCount: Int
        public var deletedText: String

        public init(deleteCount: Int, deletedText: String) {
            self.deleteCount = deleteCount
            self.deletedText = deletedText
        }
    }

    private static let clauseDelimiters: Set<Character> = [
        " ", "\t", "\n", "\r",
        ",", ".", "!", "?", ";", ":", "/", "\\", "-", "_", "(", ")", "[", "]", "{", "}", "\"", "'",
        "，", "。", "！", "？", "；", "：", "、", "（", "）", "【", "】", "「", "」", "《", "》", "“", "”", "—", "…",
    ]

    public static func wordDeletion(before context: String) -> DeletionPlan {
        guard !context.isEmpty else {
            return DeletionPlan(deleteCount: 0, deletedText: "")
        }

        let chars = Array(context)
        var end = chars.count
        var start = end

        // Consume trailing whitespace first (e.g. "hello world  ").
        while start > 0 && (chars[start - 1] == " " || chars[start - 1] == "\t") {
            start -= 1
            if end - start >= maxCharactersPerSwipe {
                let slice = String(chars[start..<end])
                return DeletionPlan(deleteCount: slice.count, deletedText: slice)
            }
        }

        if start == 0 {
            let slice = String(chars[start..<end])
            return DeletionPlan(deleteCount: slice.count, deletedText: slice)
        }

        let anchor = chars[start - 1]
        if clauseDelimiters.contains(anchor) {
            // If immediately preceded by punctuation/newline, delete that single delimiter (+ any trailing spaces).
            start -= 1
        } else if anchor.isASCII && (anchor.isLetter || anchor.isNumber || anchor == "'") {
            while start > 0 {
                let ch = chars[start - 1]
                guard ch.isASCII && (ch.isLetter || ch.isNumber || ch == "'") else { break }
                start -= 1
                if end - start >= maxCharactersPerSwipe { break }
            }
        } else {
            // Chinese/Unicode clause segment up to nearest delimiter or ASCII transition, capped at 12 chars.
            while start > 0 {
                let ch = chars[start - 1]
                if clauseDelimiters.contains(ch) { break }
                if ch.isASCII && (ch.isLetter || ch.isNumber) { break }
                start -= 1
                if end - start >= maxCharactersPerSwipe { break }
            }
        }

        end = chars.count
        let slice = String(chars[start..<end])
        return DeletionPlan(deleteCount: slice.count, deletedText: slice)
    }
}
