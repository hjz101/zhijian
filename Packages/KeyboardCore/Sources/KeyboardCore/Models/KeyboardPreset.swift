import Foundation

/// A single layer of keys (`.main`, `.symbols`, or `.numbers`) on the free canvas.
public struct KeyLayer: Codable, Hashable, Sendable {
    public var id: LayerId
    public var keys: [CanvasKeySpec]

    public init(id: LayerId, keys: [CanvasKeySpec]) {
        self.id = id
        self.keys = keys
    }

    public func sanitized() -> KeyLayer {
        KeyLayer(id: id, keys: keys.map { $0.sanitized() })
    }
}

/// Built-in quick button roles available in the fixed top toolbar.
public enum ToolbarItemKind: String, Codable, Hashable, Sendable, CaseIterable {
    case switchPreset
    case toggleLanguage
    case symbolsLayer
    case numbersLayer
    case pasteClipboard
    case dismissKeyboard
    case nextKeyboard
}

/// Configuration for a shortcut button shown on the idle top bar.
public struct ToolbarItemSpec: Codable, Hashable, Sendable, Identifiable {
    public var id: String { kind.rawValue }
    public var kind: ToolbarItemKind
    public var title: String
    public var systemImage: String
    public var isEnabled: Bool
    public var action: KeyAction

    public init(
        kind: ToolbarItemKind,
        title: String,
        systemImage: String,
        isEnabled: Bool = true,
        action: KeyAction
    ) {
        self.kind = kind
        self.title = title
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.action = action
    }

    public static let defaultItems: [ToolbarItemSpec] = [
        ToolbarItemSpec(
            kind: .switchPreset,
            title: "方案",
            systemImage: "square.stack.3d.up",
            isEnabled: true,
            action: .switchPreset
        ),
        ToolbarItemSpec(
            kind: .toggleLanguage,
            title: "中/英",
            systemImage: "character.textbox",
            isEnabled: true,
            action: .toggleLanguage
        ),
        ToolbarItemSpec(
            kind: .symbolsLayer,
            title: "符号",
            systemImage: "sparkles",
            isEnabled: true,
            action: .switchLayer(.symbols)
        ),
        ToolbarItemSpec(
            kind: .pasteClipboard,
            title: "粘贴",
            systemImage: "doc.on.clipboard",
            isEnabled: true,
            action: .pasteClipboard
        ),
        ToolbarItemSpec(
            kind: .dismissKeyboard,
            title: "收起",
            systemImage: "keyboard.chevron.compact.down",
            isEnabled: true,
            action: .dismissKeyboard
        ),
    ]
}

/// Canvas dimensions, hit-testing gap snap radius, and top toolbar settings.
public struct CanvasConfig: Codable, Hashable, Sendable {
    public static let portraitHeightRange: ClosedRange<Double> = 180.0...340.0
    public static let landscapeHeightRange: ClosedRange<Double> = 140.0...220.0
    public static let topBarHeightRange: ClosedRange<Double> = 48.0...72.0
    public static let snapGapRadiusRange: ClosedRange<Double> = 0.0...24.0

    public var portraitHeight: Double
    public var landscapeHeight: Double
    public var topBarHeight: Double
    public var snapGapRadius: Double
    public var toolbarItems: [ToolbarItemSpec]

    public init(
        portraitHeight: Double = 228.0,
        landscapeHeight: Double = 168.0,
        topBarHeight: Double = 56.0,
        snapGapRadius: Double = 12.0,
        toolbarItems: [ToolbarItemSpec] = ToolbarItemSpec.defaultItems
    ) {
        self.portraitHeight = portraitHeight
        self.landscapeHeight = landscapeHeight
        self.topBarHeight = topBarHeight
        self.snapGapRadius = snapGapRadius
        self.toolbarItems = toolbarItems
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = CanvasConfig(
            portraitHeight: try container.decode(Double.self, forKey: .portraitHeight),
            landscapeHeight: try container.decode(Double.self, forKey: .landscapeHeight),
            topBarHeight: try container.decode(Double.self, forKey: .topBarHeight),
            snapGapRadius: try container.decode(Double.self, forKey: .snapGapRadius),
            toolbarItems: try container.decode([ToolbarItemSpec].self, forKey: .toolbarItems)
        )
        self = raw.sanitized()
    }

    public func sanitized() -> CanvasConfig {
        CanvasConfig(
            portraitHeight: portraitHeight.clamped(to: Self.portraitHeightRange, fallback: 228.0),
            landscapeHeight: landscapeHeight.clamped(to: Self.landscapeHeightRange, fallback: 168.0),
            topBarHeight: topBarHeight.clamped(to: Self.topBarHeightRange, fallback: 56.0),
            snapGapRadius: snapGapRadius.clamped(to: Self.snapGapRadiusRange, fallback: 12.0),
            toolbarItems: toolbarItems
        )
    }
}

/// Versioned root configuration for a user-customizable FreeKey keyboard preset.
public struct KeyboardPreset: Codable, Hashable, Sendable, Identifiable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var updatedAt: Date
    public var inputModeId: String
    public var canvas: CanvasConfig
    public var layers: [LayerId: KeyLayer]
    public var skin: SkinSpec

    public init(
        schemaVersion: Int = KeyboardPreset.currentSchemaVersion,
        id: UUID = UUID(),
        name: String,
        updatedAt: Date = Date(),
        inputModeId: String = "zh_pinyin_26",
        canvas: CanvasConfig = CanvasConfig(),
        layers: [LayerId: KeyLayer],
        skin: SkinSpec
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.name = name
        self.updatedAt = updatedAt
        self.inputModeId = inputModeId
        self.canvas = canvas
        self.layers = layers
        self.skin = skin
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = KeyboardPreset(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            updatedAt: try container.decode(Date.self, forKey: .updatedAt),
            inputModeId: try container.decode(String.self, forKey: .inputModeId),
            canvas: try container.decode(CanvasConfig.self, forKey: .canvas),
            layers: try container.decode([LayerId: KeyLayer].self, forKey: .layers),
            skin: try container.decode(SkinSpec.self, forKey: .skin)
        )
        self = raw.sanitized()
    }

    /// Returns a copy with all geometry, dimensions, and skin scalars clamped into safe bounds.
    public func sanitized() -> KeyboardPreset {
        var sanitizedLayers: [LayerId: KeyLayer] = [:]
        for (layerID, layer) in layers {
            var cleanLayer = layer.sanitized()
            cleanLayer.id = layerID
            sanitizedLayers[layerID] = cleanLayer
        }

        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "FreeKey" : name
        let cleanInputMode = inputModeId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "zh_pinyin_26"
            : inputModeId

        return KeyboardPreset(
            schemaVersion: max(1, schemaVersion),
            id: id,
            name: cleanName,
            updatedAt: updatedAt,
            inputModeId: cleanInputMode,
            canvas: canvas.sanitized(),
            layers: sanitizedLayers,
            skin: skin.sanitized()
        )
    }
}
