import Foundation

/// Safe pure-Swift recursive-descent arithmetic evaluator for inline candidate calculation
/// (e.g. `=128*15` -> `"1920"`). Avoids `NSExpression` Objective-C exceptions completely.
public enum InlineCalculator {
    public static let maxLength = 64
    public static let maxNestingDepth = 16

    public static func isAllowedExpressionCharacter(_ ch: Character) -> Bool {
        ch.isASCII && (ch.isNumber || "+-*/.() ".contains(ch)) || ch == "×" || ch == "÷"
    }

    public static func evaluate(_ rawExpression: String) -> String? {
        let trimmed = rawExpression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return nil }

        let normalized = trimmed
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: " ", with: "")
        guard !normalized.isEmpty else { return nil }

        var parser = Parser(Array(normalized))
        guard let value = parser.parseExpression(),
              parser.isAtEnd,
              value.isFinite else {
            return nil
        }
        return format(value)
    }

    private static func format(_ value: Double) -> String? {
        guard value.isFinite, abs(value) < 1e15 else { return nil }
        let roundedInt = value.rounded()
        if abs(value - roundedInt) < 1e-9 {
            let cleanZero = (roundedInt == 0) ? 0.0 : roundedInt
            return String(Int64(cleanZero))
        }
        var formatted = String(format: "%.6f", value)
        while formatted.contains(".") && formatted.hasSuffix("0") {
            formatted.removeLast()
        }
        if formatted.hasSuffix(".") {
            formatted.removeLast()
        }
        if formatted == "-0" {
            return "0"
        }
        return formatted
    }

    private struct Parser {
        private let chars: [Character]
        private var index: Int = 0
        private var depth: Int = 0

        init(_ chars: [Character]) {
            self.chars = chars
        }

        var isAtEnd: Bool { index >= chars.count }

        private var current: Character? {
            index < chars.count ? chars[index] : nil
        }

        mutating func parseExpression() -> Double? {
            guard var left = parseTerm() else { return nil }
            while let op = current, op == "+" || op == "-" {
                index += 1
                guard let right = parseTerm() else { return nil }
                left = (op == "+") ? (left + right) : (left - right)
                guard left.isFinite else { return nil }
            }
            return left
        }

        private mutating func parseTerm() -> Double? {
            guard var left = parseUnary() else { return nil }
            while let op = current, op == "*" || op == "/" {
                index += 1
                guard let right = parseUnary() else { return nil }
                if op == "/" {
                    guard abs(right) > 1e-12 else { return nil }
                    left /= right
                } else {
                    left *= right
                }
                guard left.isFinite else { return nil }
            }
            return left
        }

        private mutating func parseUnary() -> Double? {
            if let ch = current, ch == "+" || ch == "-" {
                depth += 1
                defer { depth -= 1 }
                guard depth <= InlineCalculator.maxNestingDepth else { return nil }
                index += 1
                guard let val = parseUnary() else { return nil }
                return (ch == "-") ? -val : val
            }
            return parsePrimary()
        }

        private mutating func parsePrimary() -> Double? {
            guard let ch = current else { return nil }
            if ch == "(" {
                depth += 1
                defer { depth -= 1 }
                guard depth <= InlineCalculator.maxNestingDepth else { return nil }
                index += 1
                guard let inner = parseExpression(), current == ")" else { return nil }
                index += 1
                return inner
            }
            return parseNumber()
        }

        private mutating func parseNumber() -> Double? {
            let start = index
            var seenDot = false
            var seenDigit = false
            while let ch = current {
                if ch >= "0" && ch <= "9" {
                    seenDigit = true
                    index += 1
                } else if ch == "." && !seenDot {
                    seenDot = true
                    index += 1
                } else {
                    break
                }
            }
            guard seenDigit else { return nil }
            return Double(String(chars[start..<index]))
        }
    }
}
