import Foundation

/// Hex RGB/RGBA color string (for example `"#FFFFFF"` or `"#FFFFFFCC"`).
public typealias HexColor = String

/// Scaling mode for custom background images.
public enum BackgroundContentMode: String, Codable, Hashable, Sendable {
    case fill
    case fit
}

/// Keyboard backdrop appearance.
public enum BackgroundStyle: Codable, Hashable, Sendable {
    case solid(HexColor)
    case linearGradient(startHex: HexColor, endHex: HexColor, angle: Double)
    case image(assetName: String, contentMode: BackgroundContentMode, blurRadius: Double, dimOpacity: Double)

    public func sanitized() -> BackgroundStyle {
        switch self {
        case let .solid(hex):
            return .solid(hex)
        case let .linearGradient(startHex, endHex, angle):
            return .linearGradient(
                startHex: startHex,
                endHex: endHex,
                angle: angle.clamped(to: 0.0...360.0, fallback: 180.0)
            )
        case let .image(assetName, contentMode, blurRadius, dimOpacity):
            return .image(
                assetName: assetName,
                contentMode: contentMode,
                blurRadius: blurRadius.clamped(to: 0.0...40.0, fallback: 0.0),
                dimOpacity: dimOpacity.clamped(to: 0.0...0.95, fallback: 0.0)
            )
        }
    }
}

/// Visual styling for standard or special keys.
public struct KeyStyle: Codable, Hashable, Sendable {
    public var fillColor: HexColor
    public var pressedFillColor: HexColor
    public var textColor: HexColor
    public var subLabelColor: HexColor
    public var borderColor: HexColor
    public var borderWidth: Double
    public var cornerRadius: Double
    public var fontSize: Double
    public var subFontSize: Double
    public var shadowEnabled: Bool
    public var opacity: Double

    public init(
        fillColor: HexColor,
        pressedFillColor: HexColor,
        textColor: HexColor,
        subLabelColor: HexColor,
        borderColor: HexColor = "#00000000",
        borderWidth: Double = 0.0,
        cornerRadius: Double = 8.0,
        fontSize: Double = 19.0,
        subFontSize: Double = 10.0,
        shadowEnabled: Bool = true,
        opacity: Double = 1.0
    ) {
        self.fillColor = fillColor
        self.pressedFillColor = pressedFillColor
        self.textColor = textColor
        self.subLabelColor = subLabelColor
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.cornerRadius = cornerRadius
        self.fontSize = fontSize
        self.subFontSize = subFontSize
        self.shadowEnabled = shadowEnabled
        self.opacity = opacity
    }

    public func sanitized() -> KeyStyle {
        KeyStyle(
            fillColor: fillColor,
            pressedFillColor: pressedFillColor,
            textColor: textColor,
            subLabelColor: subLabelColor,
            borderColor: borderColor,
            borderWidth: borderWidth.clamped(to: 0.0...8.0, fallback: 0.0),
            cornerRadius: cornerRadius.clamped(to: 0.0...32.0, fallback: 8.0),
            fontSize: fontSize.clamped(to: 8.0...40.0, fallback: 19.0),
            subFontSize: subFontSize.clamped(to: 6.0...24.0, fallback: 10.0),
            shadowEnabled: shadowEnabled,
            opacity: opacity.clamped(to: 0.0...1.0, fallback: 1.0)
        )
    }
}

/// Visual styling for the fixed top bar (18 pt preedit strip + 38 pt toolbar/candidate strip).
public struct CandidateBarStyle: Codable, Hashable, Sendable {
    public var backgroundColor: HexColor
    public var textColor: HexColor
    public var highlightedTextColor: HexColor
    public var highlightedBackgroundColor: HexColor
    public var fontSize: Double
    public var preeditTextColor: HexColor
    public var preeditFontSize: Double

    public init(
        backgroundColor: HexColor,
        textColor: HexColor,
        highlightedTextColor: HexColor,
        highlightedBackgroundColor: HexColor,
        fontSize: Double = 17.0,
        preeditTextColor: HexColor,
        preeditFontSize: Double = 12.0
    ) {
        self.backgroundColor = backgroundColor
        self.textColor = textColor
        self.highlightedTextColor = highlightedTextColor
        self.highlightedBackgroundColor = highlightedBackgroundColor
        self.fontSize = fontSize
        self.preeditTextColor = preeditTextColor
        self.preeditFontSize = preeditFontSize
    }

    public func sanitized() -> CandidateBarStyle {
        CandidateBarStyle(
            backgroundColor: backgroundColor,
            textColor: textColor,
            highlightedTextColor: highlightedTextColor,
            highlightedBackgroundColor: highlightedBackgroundColor,
            fontSize: fontSize.clamped(to: 10.0...32.0, fallback: 17.0),
            preeditTextColor: preeditTextColor,
            preeditFontSize: preeditFontSize.clamped(to: 9.0...24.0, fallback: 12.0)
        )
    }
}

/// Complete color and key appearance palette for one system appearance (light or dark).
public struct ThemePalette: Codable, Hashable, Sendable {
    public var background: BackgroundStyle
    public var keyStyle: KeyStyle
    public var specialKeyStyle: KeyStyle
    public var candidateBarStyle: CandidateBarStyle
    public var showSwipeSubLabels: Bool

    public init(
        background: BackgroundStyle,
        keyStyle: KeyStyle,
        specialKeyStyle: KeyStyle,
        candidateBarStyle: CandidateBarStyle,
        showSwipeSubLabels: Bool = true
    ) {
        self.background = background
        self.keyStyle = keyStyle
        self.specialKeyStyle = specialKeyStyle
        self.candidateBarStyle = candidateBarStyle
        self.showSwipeSubLabels = showSwipeSubLabels
    }

    public func sanitized() -> ThemePalette {
        ThemePalette(
            background: background.sanitized(),
            keyStyle: keyStyle.sanitized(),
            specialKeyStyle: specialKeyStyle.sanitized(),
            candidateBarStyle: candidateBarStyle.sanitized(),
            showSwipeSubLabels: showSwipeSubLabels
        )
    }
}

/// Haptic and audio feedback preferences (active when Open Access is enabled).
public struct FeedbackConfig: Codable, Hashable, Sendable {
    public enum HapticStrength: String, Codable, Hashable, Sendable {
        case light
        case medium
        case heavy
    }

    public enum SoundProfile: String, Codable, Hashable, Sendable, CaseIterable {
        case system
        case mechanicalClick
        case mechanicalThock
        case typewriter
        case softPop

        public var displayName: String {
            switch self {
            case .system: return "系统默认"
            case .mechanicalClick: return "清脆青轴"
            case .mechanicalThock: return "麻将闷轴"
            case .typewriter: return "复古打字机"
            case .softPop: return "轻柔气泡"
            }
        }
    }

    public var hapticEnabled: Bool
    public var hapticStrength: HapticStrength
    public var soundEnabled: Bool
    public var soundProfile: SoundProfile

    public init(
        hapticEnabled: Bool = true,
        hapticStrength: HapticStrength = .light,
        soundEnabled: Bool = false,
        soundProfile: SoundProfile = .system
    ) {
        self.hapticEnabled = hapticEnabled
        self.hapticStrength = hapticStrength
        self.soundEnabled = soundEnabled
        self.soundProfile = soundProfile
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.hapticEnabled = try container.decodeIfPresent(Bool.self, forKey: .hapticEnabled) ?? true
        self.hapticStrength = try container.decodeIfPresent(HapticStrength.self, forKey: .hapticStrength) ?? .light
        self.soundEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? false
        self.soundProfile = try container.decodeIfPresent(SoundProfile.self, forKey: .soundProfile) ?? .system
    }
}

/// Full skin specification containing light and dark palettes plus feedback options.
public struct SkinSpec: Codable, Hashable, Sendable {
    public var light: ThemePalette
    public var dark: ThemePalette
    public var feedback: FeedbackConfig

    public init(light: ThemePalette, dark: ThemePalette, feedback: FeedbackConfig = FeedbackConfig()) {
        self.light = light
        self.dark = dark
        self.feedback = feedback
    }

    public func sanitized() -> SkinSpec {
        SkinSpec(
            light: light.sanitized(),
            dark: dark.sanitized(),
            feedback: feedback
        )
    }
}
