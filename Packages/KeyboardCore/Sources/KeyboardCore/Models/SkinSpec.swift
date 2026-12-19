import Foundation

/// Hex RGB/RGBA color string (for example `"#FFFFFF"` or `"#FFFFFFCC"`).
public typealias HexColor = String

/// Scaling mode for custom background images.
public enum BackgroundContentMode: String, Codable, Hashable, Sendable {
    case fill
    case fit
}

/// Surface material rendered on keycaps using lightweight CALayer sheen/rim passes.
public enum KeySurfaceMaterial: String, Codable, Hashable, Sendable, CaseIterable {
    case solid
    case frostedGlass
    case liquidGlass

    public var displayName: String {
        switch self {
        case .solid: return "纯色"
        case .frostedGlass: return "磨砂玻璃"
        case .liquidGlass: return "液态玻璃"
        }
    }
}

/// Native iOS system font design used for keycap typography (zero bundled binary size).
public enum KeyFontFamily: String, Codable, Hashable, Sendable, CaseIterable {
    case system
    case rounded
    case serif
    case monospaced

    public var displayName: String {
        switch self {
        case .system: return "系统默认"
        case .rounded: return "圆润体"
        case .serif: return "衬线体"
        case .monospaced: return "等宽体"
        }
    }
}

/// Lightweight keycap animation played on key press/release.
public enum KeyPressAnimation: String, Codable, Hashable, Sendable, CaseIterable {
    case none
    case scaleBounce
    case glowPulse

    public var displayName: String {
        switch self {
        case .none: return "无"
        case .scaleBounce: return "按压回弹"
        case .glowPulse: return "边缘微光"
        }
    }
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
            let safeAssetName = (assetName.isEmpty || PresetPackageCodec.isSafeAssetName(assetName)) ? assetName : ""
            return .image(
                assetName: safeAssetName,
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
    public var keyShape: KeyShape
    public var textureAssetName: String?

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
        opacity: Double = 1.0,
        keyShape: KeyShape = .roundedRect,
        textureAssetName: String? = nil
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
        self.keyShape = keyShape
        self.textureAssetName = textureAssetName
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.fillColor = try container.decode(HexColor.self, forKey: .fillColor)
        self.pressedFillColor = try container.decode(HexColor.self, forKey: .pressedFillColor)
        self.textColor = try container.decode(HexColor.self, forKey: .textColor)
        self.subLabelColor = try container.decode(HexColor.self, forKey: .subLabelColor)
        self.borderColor = try container.decodeIfPresent(HexColor.self, forKey: .borderColor) ?? "#00000000"
        self.borderWidth = try container.decodeIfPresent(Double.self, forKey: .borderWidth) ?? 0.0
        self.cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius) ?? 8.0
        self.fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize) ?? 19.0
        self.subFontSize = try container.decodeIfPresent(Double.self, forKey: .subFontSize) ?? 10.0
        self.shadowEnabled = try container.decodeIfPresent(Bool.self, forKey: .shadowEnabled) ?? true
        self.opacity = try container.decodeIfPresent(Double.self, forKey: .opacity) ?? 1.0
        self.keyShape = try container.decodeIfPresent(KeyShape.self, forKey: .keyShape) ?? .roundedRect
        self.textureAssetName = try container.decodeIfPresent(String.self, forKey: .textureAssetName)
    }

    public func sanitized() -> KeyStyle {
        let safeTexture: String? = textureAssetName.flatMap { name in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return PresetPackageCodec.isSafeAssetName(trimmed) ? trimmed : nil
        }
        return KeyStyle(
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
            opacity: opacity.clamped(to: 0.0...1.0, fallback: 1.0),
            keyShape: keyShape,
            textureAssetName: safeTexture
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
    public var keySurfaceMaterial: KeySurfaceMaterial
    public var backdropGlassEnabled: Bool
    public var fontFamily: KeyFontFamily
    public var pressAnimation: KeyPressAnimation
    public var englishAccentColor: HexColor?
    public var layerAccentColors: [LayerId: HexColor]?

    public init(
        background: BackgroundStyle,
        keyStyle: KeyStyle,
        specialKeyStyle: KeyStyle,
        candidateBarStyle: CandidateBarStyle,
        showSwipeSubLabels: Bool = true,
        keySurfaceMaterial: KeySurfaceMaterial = .solid,
        backdropGlassEnabled: Bool = false,
        fontFamily: KeyFontFamily = .system,
        pressAnimation: KeyPressAnimation = .none,
        englishAccentColor: HexColor? = nil,
        layerAccentColors: [LayerId: HexColor]? = nil
    ) {
        self.background = background
        self.keyStyle = keyStyle
        self.specialKeyStyle = specialKeyStyle
        self.candidateBarStyle = candidateBarStyle
        self.showSwipeSubLabels = showSwipeSubLabels
        self.keySurfaceMaterial = keySurfaceMaterial
        self.backdropGlassEnabled = backdropGlassEnabled
        self.fontFamily = fontFamily
        self.pressAnimation = pressAnimation
        self.englishAccentColor = englishAccentColor
        self.layerAccentColors = layerAccentColors
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.background = try container.decode(BackgroundStyle.self, forKey: .background)
        self.keyStyle = try container.decode(KeyStyle.self, forKey: .keyStyle)
        self.specialKeyStyle = try container.decode(KeyStyle.self, forKey: .specialKeyStyle)
        self.candidateBarStyle = try container.decode(CandidateBarStyle.self, forKey: .candidateBarStyle)
        self.showSwipeSubLabels = try container.decodeIfPresent(Bool.self, forKey: .showSwipeSubLabels) ?? true
        self.keySurfaceMaterial = try container.decodeIfPresent(KeySurfaceMaterial.self, forKey: .keySurfaceMaterial) ?? .solid
        self.backdropGlassEnabled = try container.decodeIfPresent(Bool.self, forKey: .backdropGlassEnabled) ?? false
        self.fontFamily = try container.decodeIfPresent(KeyFontFamily.self, forKey: .fontFamily) ?? .system
        self.pressAnimation = try container.decodeIfPresent(KeyPressAnimation.self, forKey: .pressAnimation) ?? .none
        self.englishAccentColor = try container.decodeIfPresent(HexColor.self, forKey: .englishAccentColor)
        self.layerAccentColors = try container.decodeIfPresent([LayerId: HexColor].self, forKey: .layerAccentColors)
    }

    public func sanitized() -> ThemePalette {
        let cleanLayerAccents: [LayerId: HexColor]? = layerAccentColors.flatMap { map in
            let filtered = map.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            return filtered.isEmpty ? nil : filtered
        }
        let cleanEnglishAccent: HexColor? = englishAccentColor.flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return ThemePalette(
            background: background.sanitized(),
            keyStyle: keyStyle.sanitized(),
            specialKeyStyle: specialKeyStyle.sanitized(),
            candidateBarStyle: candidateBarStyle.sanitized(),
            showSwipeSubLabels: showSwipeSubLabels,
            keySurfaceMaterial: keySurfaceMaterial,
            backdropGlassEnabled: backdropGlassEnabled,
            fontFamily: fontFamily,
            pressAnimation: pressAnimation,
            englishAccentColor: cleanEnglishAccent,
            layerAccentColors: cleanLayerAccents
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
