import Foundation

internal extension Double {
    func clamped(to range: ClosedRange<Double>, fallback: Double) -> Double {
        guard isFinite else { return fallback }
        return Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}

/// Identifies a logical key layer on the free-form keyboard canvas.
public enum LayerId: String, Codable, Hashable, Sendable, CaseIterable, CodingKeyRepresentable {
    case main
    case symbols
    case numbers
}

/// Visual keycap geometry rendered inside the key's normalized frame.
public enum KeyShape: String, Codable, Hashable, Sendable, CaseIterable {
    case roundedRect
    case capsule
    case circle

    public var displayName: String {
        switch self {
        case .roundedRect: return "圆角矩形"
        case .capsule: return "胶囊"
        case .circle: return "正圆"
        }
    }
}

/// One atomic step in a multi-step macro key action.
public enum MacroStep: Codable, Hashable, Sendable {
    public static let maxStepCount = 16
    public static let maxSingleTextLength = 1_000
    public static let maxTotalTextLength = 4_000
    public static let maxCursorOffset = 200
    public static let maxDeleteCount = 50

    case insertText(String)
    case moveCursor(Int)
    case deleteBackward(Int)
    case enter

    /// Sanitizes an array of macro steps: caps step count, clamps offsets/deletes, and bounds total text length.
    public static func sanitizedSteps(_ steps: [MacroStep]) -> [MacroStep] {
        var result: [MacroStep] = []
        result.reserveCapacity(min(steps.count, maxStepCount))
        var remainingTextChars = maxTotalTextLength

        for step in steps {
            if result.count >= maxStepCount { break }
            switch step {
            case .insertText(let raw):
                guard !raw.isEmpty, remainingTextChars > 0 else { continue }
                let limit = min(maxSingleTextLength, remainingTextChars)
                let bounded = String(raw.prefix(limit))
                remainingTextChars -= bounded.count
                result.append(.insertText(bounded))
            case .moveCursor(let offset):
                guard offset != 0 else { continue }
                let clamped = min(max(offset, -maxCursorOffset), maxCursorOffset)
                result.append(.moveCursor(clamped))
            case .deleteBackward(let count):
                guard count > 0 else { continue }
                let clamped = min(max(count, 1), maxDeleteCount)
                result.append(.deleteBackward(clamped))
            case .enter:
                result.append(.enter)
            }
        }
        return result
    }
}

/// Action executed by a key on tap, swipe, or long press.
public enum KeyAction: Codable, Hashable, Sendable {
    case character(String)
    case insertText(String)
    case backspace
    case space
    case enter
    case shift
    case switchLayer(LayerId)
    case toggleLanguage
    case switchPreset
    case nextKeyboard
    case dismissKeyboard
    case moveCursor(Int)
    case pasteClipboard
    case toggleOneHanded
    case openSnippets
    case openClipboardHistory
    case openEmojiPanel
    case cycleInputSchema
    case toggleTrackpad
    case macro([MacroStep])
    case toggleTraditionalChinese
    case cycleUnicodeFontStyle
    case openTextEditPanel
    case toggleFloatingMode
    case openTranslationPanel
    case openAIAssistPanel

    public func sanitized() -> KeyAction {
        switch self {
        case .macro(let steps):
            return .macro(MacroStep.sanitizedSteps(steps))
        default:
            return self
        }
    }
}

/// Canvas rectangle in normalized coordinates `[0, 1]` relative to the key area.
public struct NormalizedRect: Codable, Hashable, Sendable {
    public static let minWidth: Double = 0.04
    public static let minHeight: Double = 0.08

    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = NormalizedRect(
            x: try container.decode(Double.self, forKey: .x),
            y: try container.decode(Double.self, forKey: .y),
            width: try container.decode(Double.self, forKey: .width),
            height: try container.decode(Double.self, forKey: .height)
        )
        self = raw.clamped()
    }

    /// Clamps dimensions to `[minWidth, 1]` / `[minHeight, 1]` and origin so the rect stays inside `[0, 1]`.
    public func clamped() -> NormalizedRect {
        let clampedWidth = width.clamped(to: Self.minWidth...1.0, fallback: Self.minWidth)
        let clampedHeight = height.clamped(to: Self.minHeight...1.0, fallback: Self.minHeight)
        let clampedX = x.clamped(to: 0.0...(1.0 - clampedWidth), fallback: 0.0)
        let clampedY = y.clamped(to: 0.0...(1.0 - clampedHeight), fallback: 0.0)
        return NormalizedRect(x: clampedX, y: clampedY, width: clampedWidth, height: clampedHeight)
    }
}

/// Optional per-key visual overrides on top of the active theme palette.
public struct KeyStyleOverride: Codable, Hashable, Sendable {
    public var fillColor: HexColor?
    public var pressedFillColor: HexColor?
    public var textColor: HexColor?
    public var subLabelColor: HexColor?
    public var borderColor: HexColor?
    public var borderWidth: Double?
    public var opacity: Double?
    public var cornerRadius: Double?
    public var fontSize: Double?
    public var subFontSize: Double?
    public var keyShape: KeyShape?
    public var textureAssetName: String?

    public init(
        fillColor: HexColor? = nil,
        pressedFillColor: HexColor? = nil,
        textColor: HexColor? = nil,
        subLabelColor: HexColor? = nil,
        borderColor: HexColor? = nil,
        borderWidth: Double? = nil,
        opacity: Double? = nil,
        cornerRadius: Double? = nil,
        fontSize: Double? = nil,
        subFontSize: Double? = nil,
        keyShape: KeyShape? = nil,
        textureAssetName: String? = nil
    ) {
        self.fillColor = fillColor
        self.pressedFillColor = pressedFillColor
        self.textColor = textColor
        self.subLabelColor = subLabelColor
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.opacity = opacity
        self.cornerRadius = cornerRadius
        self.fontSize = fontSize
        self.subFontSize = subFontSize
        self.keyShape = keyShape
        self.textureAssetName = textureAssetName
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.fillColor = try container.decodeIfPresent(HexColor.self, forKey: .fillColor)
        self.pressedFillColor = try container.decodeIfPresent(HexColor.self, forKey: .pressedFillColor)
        self.textColor = try container.decodeIfPresent(HexColor.self, forKey: .textColor)
        self.subLabelColor = try container.decodeIfPresent(HexColor.self, forKey: .subLabelColor)
        self.borderColor = try container.decodeIfPresent(HexColor.self, forKey: .borderColor)
        self.borderWidth = try container.decodeIfPresent(Double.self, forKey: .borderWidth)
        self.opacity = try container.decodeIfPresent(Double.self, forKey: .opacity)
        self.cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius)
        self.fontSize = try container.decodeIfPresent(Double.self, forKey: .fontSize)
        self.subFontSize = try container.decodeIfPresent(Double.self, forKey: .subFontSize)
        self.keyShape = try container.decodeIfPresent(KeyShape.self, forKey: .keyShape)
        self.textureAssetName = try container.decodeIfPresent(String.self, forKey: .textureAssetName)
    }

    public func sanitized() -> KeyStyleOverride {
        let safeTexture: String? = textureAssetName.flatMap { name in
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return PresetPackageCodec.isSafeAssetName(trimmed) ? trimmed : nil
        }
        return KeyStyleOverride(
            fillColor: fillColor,
            pressedFillColor: pressedFillColor,
            textColor: textColor,
            subLabelColor: subLabelColor,
            borderColor: borderColor,
            borderWidth: borderWidth.map { $0.clamped(to: 0.0...8.0, fallback: 0.0) },
            opacity: opacity.map { $0.clamped(to: 0.0...1.0, fallback: 1.0) },
            cornerRadius: cornerRadius.map { $0.clamped(to: 0.0...32.0, fallback: 8.0) },
            fontSize: fontSize.map { $0.clamped(to: 8.0...40.0, fallback: 18.0) },
            subFontSize: subFontSize.map { $0.clamped(to: 6.0...24.0, fallback: 10.0) },
            keyShape: keyShape,
            textureAssetName: safeTexture
        )
    }
}

/// A single key positioned freely on a canvas layer.
public struct CanvasKeySpec: Codable, Hashable, Sendable, Identifiable {
    public static let maxLongPressCandidates = 10
    public static let maxSymbolNameLength = 64

    public var id: UUID
    public var frame: NormalizedRect
    public var zIndex: Int
    public var label: String
    public var swipeUpLabel: String?
    public var swipeDownLabel: String?
    public var swipeLeftLabel: String?
    public var swipeRightLabel: String?
    public var primaryAction: KeyAction
    public var swipeUpAction: KeyAction?
    public var swipeDownAction: KeyAction?
    public var swipeLeftAction: KeyAction?
    public var swipeRightAction: KeyAction?
    public var longPressAction: KeyAction?
    public var longPressCandidates: [String]?
    public var symbolName: String?
    public var styleOverride: KeyStyleOverride?

    public init(
        id: UUID = UUID(),
        frame: NormalizedRect,
        zIndex: Int = 0,
        label: String,
        swipeUpLabel: String? = nil,
        swipeDownLabel: String? = nil,
        swipeLeftLabel: String? = nil,
        swipeRightLabel: String? = nil,
        primaryAction: KeyAction,
        swipeUpAction: KeyAction? = nil,
        swipeDownAction: KeyAction? = nil,
        swipeLeftAction: KeyAction? = nil,
        swipeRightAction: KeyAction? = nil,
        longPressAction: KeyAction? = nil,
        longPressCandidates: [String]? = nil,
        symbolName: String? = nil,
        styleOverride: KeyStyleOverride? = nil
    ) {
        self.id = id
        self.frame = frame
        self.zIndex = zIndex
        self.label = label
        self.swipeUpLabel = swipeUpLabel
        self.swipeDownLabel = swipeDownLabel
        self.swipeLeftLabel = swipeLeftLabel
        self.swipeRightLabel = swipeRightLabel
        self.primaryAction = primaryAction
        self.swipeUpAction = swipeUpAction
        self.swipeDownAction = swipeDownAction
        self.swipeLeftAction = swipeLeftAction
        self.swipeRightAction = swipeRightAction
        self.longPressAction = longPressAction
        self.longPressCandidates = longPressCandidates
        self.symbolName = symbolName
        self.styleOverride = styleOverride
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.frame = try container.decode(NormalizedRect.self, forKey: .frame)
        self.zIndex = try container.decodeIfPresent(Int.self, forKey: .zIndex) ?? 0
        self.label = try container.decode(String.self, forKey: .label)
        self.swipeUpLabel = try container.decodeIfPresent(String.self, forKey: .swipeUpLabel)
        self.swipeDownLabel = try container.decodeIfPresent(String.self, forKey: .swipeDownLabel)
        self.swipeLeftLabel = try container.decodeIfPresent(String.self, forKey: .swipeLeftLabel)
        self.swipeRightLabel = try container.decodeIfPresent(String.self, forKey: .swipeRightLabel)
        self.primaryAction = try container.decode(KeyAction.self, forKey: .primaryAction)
        self.swipeUpAction = try container.decodeIfPresent(KeyAction.self, forKey: .swipeUpAction)
        self.swipeDownAction = try container.decodeIfPresent(KeyAction.self, forKey: .swipeDownAction)
        self.swipeLeftAction = try container.decodeIfPresent(KeyAction.self, forKey: .swipeLeftAction)
        self.swipeRightAction = try container.decodeIfPresent(KeyAction.self, forKey: .swipeRightAction)
        self.longPressAction = try container.decodeIfPresent(KeyAction.self, forKey: .longPressAction)
        self.longPressCandidates = try container.decodeIfPresent([String].self, forKey: .longPressCandidates)
        self.symbolName = try container.decodeIfPresent(String.self, forKey: .symbolName)
        self.styleOverride = try container.decodeIfPresent(KeyStyleOverride.self, forKey: .styleOverride)
    }

    public func sanitized() -> CanvasKeySpec {
        let cleanCandidates: [String]? = longPressCandidates.flatMap { list in
            let trimmed = list
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let capped = Array(trimmed.prefix(Self.maxLongPressCandidates))
            return capped.isEmpty ? nil : capped
        }

        let cleanSymbol: String? = symbolName.flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return String(trimmed.prefix(Self.maxSymbolNameLength))
        }

        return CanvasKeySpec(
            id: id,
            frame: frame.clamped(),
            zIndex: zIndex,
            label: label,
            swipeUpLabel: swipeUpLabel,
            swipeDownLabel: swipeDownLabel,
            swipeLeftLabel: swipeLeftLabel,
            swipeRightLabel: swipeRightLabel,
            primaryAction: primaryAction.sanitized(),
            swipeUpAction: swipeUpAction?.sanitized(),
            swipeDownAction: swipeDownAction?.sanitized(),
            swipeLeftAction: swipeLeftAction?.sanitized(),
            swipeRightAction: swipeRightAction?.sanitized(),
            longPressAction: longPressAction?.sanitized(),
            longPressCandidates: cleanCandidates,
            symbolName: cleanSymbol,
            styleOverride: styleOverride?.sanitized()
        )
    }
}
