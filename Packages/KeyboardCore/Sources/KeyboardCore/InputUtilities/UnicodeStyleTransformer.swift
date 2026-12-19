import Foundation

/// Fancy Unicode font styles for ASCII letters and digits (F06).
public enum UnicodeFontStyle: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case normal
    case mathBold
    case doubleStruck
    case monospace
    case script
    case circled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .normal: return "正常"
        case .mathBold: return "粗体 𝐀𝐁𝐂"
        case .doubleStruck: return "空心 𝔸𝔹ℂ"
        case .monospace: return "等宽 𝙰𝙱𝙲"
        case .script: return "手写 𝒜ℬ𝒞"
        case .circled: return "圆圈 ⒶⒷⒸ"
        }
    }

    public var shortBadge: String {
        switch self {
        case .normal: return "花字"
        case .mathBold: return "𝐀𝐁"
        case .doubleStruck: return "𝔸𝔹"
        case .monospace: return "𝙰𝙱"
        case .script: return "𝒜ℬ"
        case .circled: return "ⒶⒷ"
        }
    }

    public var nextCycled: UnicodeFontStyle {
        let all = Self.allCases
        guard let idx = all.firstIndex(of: self) else { return .normal }
        return all[(idx + 1) % all.count]
    }
}

/// Pure Unicode code-point mapper for ASCII letters/digits.
/// Strictly disabled inside ASCII-only fields (`isAsciiContext == true`, e.g., passwords, URLs, emails).
public enum UnicodeStyleTransformer {
    public static func transform(
        _ text: String,
        style: UnicodeFontStyle,
        isAsciiContext: Bool
    ) -> String {
        guard style != .normal, !isAsciiContext, !text.isEmpty else {
            return text
        }
        var output = String()
        output.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            output.unicodeScalars.append(mappedScalar(scalar, style: style))
        }
        return output
    }

    private static func mappedScalar(_ scalar: UnicodeScalar, style: UnicodeFontStyle) -> UnicodeScalar {
        let v = scalar.value
        let isUpper = (0x41...0x5A).contains(v)
        let isLower = (0x61...0x7A).contains(v)
        let isDigit = (0x30...0x39).contains(v)
        guard isUpper || isLower || isDigit else { return scalar }

        let target: UInt32
        switch style {
        case .normal:
            return scalar

        case .mathBold:
            if isUpper { target = 0x1D400 + (v - 0x41) }
            else if isLower { target = 0x1D41A + (v - 0x61) }
            else { target = 0x1D7CE + (v - 0x30) }

        case .doubleStruck:
            if isUpper {
                switch v {
                case 0x43: target = 0x2102 // ℂ
                case 0x48: target = 0x210D // ℍ
                case 0x4E: target = 0x2115 // ℕ
                case 0x50: target = 0x2119 // ℙ
                case 0x51: target = 0x211A // ℚ
                case 0x52: target = 0x211D // ℝ
                case 0x5A: target = 0x2124 // ℤ
                default: target = 0x1D538 + (v - 0x41)
                }
            } else if isLower {
                target = 0x1D552 + (v - 0x61)
            } else {
                target = 0x1D7D8 + (v - 0x30)
            }

        case .monospace:
            if isUpper { target = 0x1D670 + (v - 0x41) }
            else if isLower { target = 0x1D68A + (v - 0x61) }
            else { target = 0x1D7F6 + (v - 0x30) }

        case .script:
            if isUpper {
                switch v {
                case 0x42: target = 0x212C // ℬ
                case 0x45: target = 0x2130 // ℰ
                case 0x46: target = 0x2131 // ℱ
                case 0x48: target = 0x210B // ℋ
                case 0x49: target = 0x2110 // ℐ
                case 0x4C: target = 0x2112 // ℒ
                case 0x4D: target = 0x2133 // ℳ
                case 0x52: target = 0x211B // ℛ
                default: target = 0x1D49C + (v - 0x41)
                }
            } else if isLower {
                switch v {
                case 0x65: target = 0x212F // ℯ
                case 0x67: target = 0x210A // ℊ
                case 0x6F: target = 0x2134 // ℴ
                default: target = 0x1D4B6 + (v - 0x61)
                }
            } else {
                return scalar
            }

        case .circled:
            if isUpper { target = 0x24B6 + (v - 0x41) }
            else if isLower { target = 0x24D0 + (v - 0x61) }
            else if v == 0x30 { target = 0x24EA } // ⓪
            else { target = 0x2460 + (v - 0x31) } // ①-⑨
        }

        return UnicodeScalar(target) ?? scalar
    }
}
