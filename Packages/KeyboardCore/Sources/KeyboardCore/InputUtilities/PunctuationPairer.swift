import Foundation

/// Auto-pairs opening brackets and quotes so the keyboard can place the caret directly between them.
public enum PunctuationPairer {
    private static let pairs: [String: String] = [
        "(": ")",
        "[": "]",
        "{": "}",
        "\"": "\"",
        "（": "）",
        "【": "】",
        "「": "」",
        "《": "》",
        "“": "”",
    ]

    public static func closingPair(for opening: String) -> String? {
        pairs[opening]
    }
}
