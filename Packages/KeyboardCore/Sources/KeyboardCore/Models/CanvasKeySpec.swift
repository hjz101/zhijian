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
        subFontSize: Double? = nil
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
    }

    public func sanitized() -> KeyStyleOverride {
        KeyStyleOverride(
            fillColor: fillColor,
            pressedFillColor: pressedFillColor,
            textColor: textColor,
            subLabelColor: subLabelColor,
            borderColor: borderColor,
            borderWidth: borderWidth.map { $0.clamped(to: 0.0...8.0, fallback: 0.0) },
            opacity: opacity.map { $0.clamped(to: 0.0...1.0, fallback: 1.0) },
            cornerRadius: cornerRadius.map { $0.clamped(to: 0.0...32.0, fallback: 8.0) },
            fontSize: fontSize.map { $0.clamped(to: 8.0...40.0, fallback: 18.0) },
            subFontSize: subFontSize.map { $0.clamped(to: 6.0...24.0, fallback: 10.0) }
        )
    }
}

/// A single key positioned freely on a canvas layer.
public struct CanvasKeySpec: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var frame: NormalizedRect
    public var zIndex: Int
    public var label: String
    public var swipeUpLabel: String?
    public var swipeDownLabel: String?
    public var primaryAction: KeyAction
    public var swipeUpAction: KeyAction?
    public var swipeDownAction: KeyAction?
    public var longPressAction: KeyAction?
    public var styleOverride: KeyStyleOverride?

    public init(
        id: UUID = UUID(),
        frame: NormalizedRect,
        zIndex: Int = 0,
        label: String,
        swipeUpLabel: String? = nil,
        swipeDownLabel: String? = nil,
        primaryAction: KeyAction,
        swipeUpAction: KeyAction? = nil,
        swipeDownAction: KeyAction? = nil,
        longPressAction: KeyAction? = nil,
        styleOverride: KeyStyleOverride? = nil
    ) {
        self.id = id
        self.frame = frame
        self.zIndex = zIndex
        self.label = label
        self.swipeUpLabel = swipeUpLabel
        self.swipeDownLabel = swipeDownLabel
        self.primaryAction = primaryAction
        self.swipeUpAction = swipeUpAction
        self.swipeDownAction = swipeDownAction
        self.longPressAction = longPressAction
        self.styleOverride = styleOverride
    }

    public func sanitized() -> CanvasKeySpec {
        CanvasKeySpec(
            id: id,
            frame: frame.clamped(),
            zIndex: zIndex,
            label: label,
            swipeUpLabel: swipeUpLabel,
            swipeDownLabel: swipeDownLabel,
            primaryAction: primaryAction,
            swipeUpAction: swipeUpAction,
            swipeDownAction: swipeDownAction,
            longPressAction: longPressAction,
            styleOverride: styleOverride?.sanitized()
        )
    }

    /// Convenience factory for geometry and renderer tests.
    public static func mock(
        id: UUID = UUID(),
        frame: NormalizedRect,
        zIndex: Int = 0,
        label: String = "",
        primaryAction: KeyAction? = nil
    ) -> CanvasKeySpec {
        CanvasKeySpec(
            id: id,
            frame: frame,
            zIndex: zIndex,
            label: label,
            primaryAction: primaryAction ?? .character(label)
        )
    }
}
