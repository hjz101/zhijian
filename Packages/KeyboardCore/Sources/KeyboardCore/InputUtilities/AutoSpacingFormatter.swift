import Foundation

/// Inserts a single ASCII space between adjacent Han (CJK) characters and ASCII alphanumerics
/// ("盘古之白"), while respecting ASCII-only fields, punctuation, and post-backspace suppression.
public enum AutoSpacingFormatter {
    /// Returns `true` when `inserting` should be prefixed with a single space given `beforeContext`.
    public static func needsLeadingSpace(beforeContext: String?, inserting: String) -> Bool {
        guard let before = beforeContext,
              let prevScalar = before.unicodeScalars.last,
              let nextScalar = inserting.unicodeScalars.first else {
            return false
        }
        return (isHan(prevScalar) && isASCIIAlphanumeric(nextScalar))
            || (isASCIIAlphanumeric(prevScalar) && isHan(nextScalar))
    }

    /// Formats `inserting` with an optional leading space when `enabled == true` and no exemption applies.
    public static func formatInsertion(
        beforeContext: String?,
        inserting: String,
        enabled: Bool,
        isAsciiContext: Bool,
        suppressedAfterBackspace: Bool
    ) -> String {
        guard enabled,
              !isAsciiContext,
              !suppressedAfterBackspace,
              !inserting.isEmpty else {
            return inserting
        }
        if needsLeadingSpace(beforeContext: beforeContext, inserting: inserting) {
            return " " + inserting
        }
        return inserting
    }

    public static func isHan(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)     // CJK Unified Ideographs
            || (0x3400...0x4DBF).contains(v)     // CJK Extension A
            || (0xF900...0xFAFF).contains(v)     // CJK Compatibility Ideographs
            || (0x20000...0x2A6DF).contains(v)   // CJK Extension B
    }

    public static func isASCIIAlphanumeric(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x30...0x39).contains(v)         // 0-9
            || (0x41...0x5A).contains(v)         // A-Z
            || (0x61...0x7A).contains(v)         // a-z
    }
}
