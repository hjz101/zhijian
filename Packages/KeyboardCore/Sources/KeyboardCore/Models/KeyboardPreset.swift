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

/// Universal one-handed keyboard docking mode persisted in the extension.
public enum OneHandedMode: String, Codable, Hashable, Sendable, CaseIterable {
    case off
    case left
    case right

    public var nextCycled: OneHandedMode {
        switch self {
        case .off: return .right
        case .right: return .left
        case .left: return .off
        }
    }
}

/// Built-in quick button roles available in the fixed top toolbar.
public enum ToolbarItemKind: String, Codable, Hashable, Sendable, CaseIterable {
    case switchPreset
    case emoji
    case snippets
    case clipboardHistory
    case oneHandedMode
    case toggleLanguage
    case cycleSchema
    case symbolsLayer
    case numbersLayer
    case pasteClipboard
    case dismissKeyboard
    case nextKeyboard
    case trackpad
    case traditionalChinese
    case unicodeFont
    case textEdit
    case floatingMode
    case translation
    case aiAssist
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

    /// All 19 supported toolbar items (7 enabled by default, 12 disabled by default).
    public static let defaultItems: [ToolbarItemSpec] = [
        ToolbarItemSpec(
            kind: .switchPreset,
            title: "方案",
            systemImage: "square.stack.3d.up",
            isEnabled: true,
            action: .switchPreset
        ),
        ToolbarItemSpec(
            kind: .emoji,
            title: "表情",
            systemImage: "face.smiling",
            isEnabled: true,
            action: .openEmojiPanel
        ),
        ToolbarItemSpec(
            kind: .snippets,
            title: "常用语",
            systemImage: "text.quote",
            isEnabled: true,
            action: .openSnippets
        ),
        ToolbarItemSpec(
            kind: .clipboardHistory,
            title: "剪贴板",
            systemImage: "list.clipboard",
            isEnabled: true,
            action: .openClipboardHistory
        ),
        ToolbarItemSpec(
            kind: .oneHandedMode,
            title: "单手",
            systemImage: "hand.point.up.left",
            isEnabled: true,
            action: .toggleOneHanded
        ),
        ToolbarItemSpec(
            kind: .toggleLanguage,
            title: "中/英",
            systemImage: "character.textbox",
            isEnabled: true,
            action: .toggleLanguage
        ),
        ToolbarItemSpec(
            kind: .dismissKeyboard,
            title: "收起",
            systemImage: "keyboard.chevron.compact.down",
            isEnabled: true,
            action: .dismissKeyboard
        ),
        ToolbarItemSpec(
            kind: .cycleSchema,
            title: "切方案",
            systemImage: "arrow.triangle.2.circlepath",
            isEnabled: false,
            action: .cycleInputSchema
        ),
        ToolbarItemSpec(
            kind: .symbolsLayer,
            title: "符号",
            systemImage: "sparkles",
            isEnabled: false,
            action: .switchLayer(.symbols)
        ),
        ToolbarItemSpec(
            kind: .numbersLayer,
            title: "数字",
            systemImage: "textformat.123",
            isEnabled: false,
            action: .switchLayer(.numbers)
        ),
        ToolbarItemSpec(
            kind: .pasteClipboard,
            title: "粘贴",
            systemImage: "doc.on.clipboard",
            isEnabled: false,
            action: .pasteClipboard
        ),
        ToolbarItemSpec(
            kind: .nextKeyboard,
            title: "输入法",
            systemImage: "globe",
            isEnabled: false,
            action: .nextKeyboard
        ),
        ToolbarItemSpec(
            kind: .trackpad,
            title: "触控板",
            systemImage: "hand.draw",
            isEnabled: false,
            action: .toggleTrackpad
        ),
        ToolbarItemSpec(
            kind: .traditionalChinese,
            title: "繁",
            systemImage: "character.book.closed",
            isEnabled: false,
            action: .toggleTraditionalChinese
        ),
        ToolbarItemSpec(
            kind: .unicodeFont,
            title: "花字",
            systemImage: "textformat.abc",
            isEnabled: false,
            action: .cycleUnicodeFontStyle
        ),
        ToolbarItemSpec(
            kind: .textEdit,
            title: "编辑",
            systemImage: "text.cursor",
            isEnabled: false,
            action: .openTextEditPanel
        ),
        ToolbarItemSpec(
            kind: .floatingMode,
            title: "悬浮",
            systemImage: "rectangle.on.rectangle",
            isEnabled: false,
            action: .toggleFloatingMode
        ),
        ToolbarItemSpec(
            kind: .translation,
            title: "翻译",
            systemImage: "translate",
            isEnabled: false,
            action: .openTranslationPanel
        ),
        ToolbarItemSpec(
            kind: .aiAssist,
            title: "AI",
            systemImage: "sparkles.rectangle.stack",
            isEnabled: false,
            action: .openAIAssistPanel
        ),
    ]

    /// Returns a list preserving existing toolbar items and appending any missing `ToolbarItemKind`s as disabled.
    public static func mergedWithAllKinds(_ existing: [ToolbarItemSpec]) -> [ToolbarItemSpec] {
        var result = existing
        let presentKinds = Set(existing.map(\.kind))
        for item in defaultItems where !presentKinds.contains(item.kind) {
            var disabled = item
            disabled.isEnabled = false
            result.append(disabled)
        }
        return result
    }

    internal static let v11MigratedKinds: [ToolbarItemKind] = [.snippets, .clipboardHistory, .oneHandedMode]

    /// One-time migration for v1.0 presets: appends the 3 new v1.1 toolbar items only if all 3 are absent.
    internal static func migratingLegacyV10ItemsIfNeeded(_ existing: [ToolbarItemSpec]) -> [ToolbarItemSpec] {
        let presentKinds = Set(existing.map(\.kind))
        let hasAnyV11 = v11MigratedKinds.contains { presentKinds.contains($0) }
        guard !hasAnyV11 else { return existing }

        var result = existing
        for kind in v11MigratedKinds {
            if let spec = defaultItems.first(where: { $0.kind == kind }) {
                result.append(spec)
            }
        }
        return result
    }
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
    public var autoHideRedundantGlobe: Bool
    public var autoPairPunctuation: Bool
    public var enableEmojiCandidates: Bool
    public var defaultSchemaId: String?
    public var touchHeatmapEnabled: Bool
    public var fuzzyPinyin: FuzzyPinyinConfig
    public var autoSpaceBetweenCJKAndASCII: Bool
    public var traditionalChineseEnabled: Bool
    public var unicodeFontStyle: UnicodeFontStyle
    public var geometricErrorCorrectionEnabled: Bool

    public init(
        portraitHeight: Double = 228.0,
        landscapeHeight: Double = 168.0,
        topBarHeight: Double = 56.0,
        snapGapRadius: Double = 12.0,
        toolbarItems: [ToolbarItemSpec] = ToolbarItemSpec.defaultItems,
        autoHideRedundantGlobe: Bool = true,
        autoPairPunctuation: Bool = true,
        enableEmojiCandidates: Bool = true,
        defaultSchemaId: String? = nil,
        touchHeatmapEnabled: Bool = false,
        fuzzyPinyin: FuzzyPinyinConfig = FuzzyPinyinConfig(),
        autoSpaceBetweenCJKAndASCII: Bool = false,
        traditionalChineseEnabled: Bool = false,
        unicodeFontStyle: UnicodeFontStyle = .normal,
        geometricErrorCorrectionEnabled: Bool = false
    ) {
        self.portraitHeight = portraitHeight
        self.landscapeHeight = landscapeHeight
        self.topBarHeight = topBarHeight
        self.snapGapRadius = snapGapRadius
        self.toolbarItems = toolbarItems
        self.autoHideRedundantGlobe = autoHideRedundantGlobe
        self.autoPairPunctuation = autoPairPunctuation
        self.enableEmojiCandidates = enableEmojiCandidates
        self.defaultSchemaId = defaultSchemaId
        self.touchHeatmapEnabled = touchHeatmapEnabled
        self.fuzzyPinyin = fuzzyPinyin
        self.autoSpaceBetweenCJKAndASCII = autoSpaceBetweenCJKAndASCII
        self.traditionalChineseEnabled = traditionalChineseEnabled
        self.unicodeFontStyle = unicodeFontStyle
        self.geometricErrorCorrectionEnabled = geometricErrorCorrectionEnabled
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedItems = try container.decode([ToolbarItemSpec].self, forKey: .toolbarItems)
        let migratedItems = ToolbarItemSpec.migratingLegacyV10ItemsIfNeeded(decodedItems)
        let raw = CanvasConfig(
            portraitHeight: try container.decode(Double.self, forKey: .portraitHeight),
            landscapeHeight: try container.decode(Double.self, forKey: .landscapeHeight),
            topBarHeight: try container.decode(Double.self, forKey: .topBarHeight),
            snapGapRadius: try container.decode(Double.self, forKey: .snapGapRadius),
            toolbarItems: migratedItems,
            autoHideRedundantGlobe: try container.decodeIfPresent(Bool.self, forKey: .autoHideRedundantGlobe) ?? true,
            autoPairPunctuation: try container.decodeIfPresent(Bool.self, forKey: .autoPairPunctuation) ?? true,
            enableEmojiCandidates: try container.decodeIfPresent(Bool.self, forKey: .enableEmojiCandidates) ?? true,
            defaultSchemaId: try container.decodeIfPresent(String.self, forKey: .defaultSchemaId),
            touchHeatmapEnabled: try container.decodeIfPresent(Bool.self, forKey: .touchHeatmapEnabled) ?? false,
            fuzzyPinyin: try container.decodeIfPresent(FuzzyPinyinConfig.self, forKey: .fuzzyPinyin) ?? FuzzyPinyinConfig(),
            autoSpaceBetweenCJKAndASCII: try container.decodeIfPresent(Bool.self, forKey: .autoSpaceBetweenCJKAndASCII) ?? false,
            traditionalChineseEnabled: try container.decodeIfPresent(Bool.self, forKey: .traditionalChineseEnabled) ?? false,
            unicodeFontStyle: try container.decodeIfPresent(UnicodeFontStyle.self, forKey: .unicodeFontStyle) ?? .normal,
            geometricErrorCorrectionEnabled: try container.decodeIfPresent(Bool.self, forKey: .geometricErrorCorrectionEnabled) ?? false
        )
        self = raw.sanitized()
    }

    public func sanitized() -> CanvasConfig {
        let cleanSchema = defaultSchemaId?.trimmingCharacters(in: .whitespacesAndNewlines)
        return CanvasConfig(
            portraitHeight: portraitHeight.clamped(to: Self.portraitHeightRange, fallback: 228.0),
            landscapeHeight: landscapeHeight.clamped(to: Self.landscapeHeightRange, fallback: 168.0),
            topBarHeight: topBarHeight.clamped(to: Self.topBarHeightRange, fallback: 56.0),
            snapGapRadius: snapGapRadius.clamped(to: Self.snapGapRadiusRange, fallback: 12.0),
            toolbarItems: toolbarItems,
            autoHideRedundantGlobe: autoHideRedundantGlobe,
            autoPairPunctuation: autoPairPunctuation,
            enableEmojiCandidates: enableEmojiCandidates,
            defaultSchemaId: (cleanSchema?.isEmpty == false) ? cleanSchema : nil,
            touchHeatmapEnabled: touchHeatmapEnabled,
            fuzzyPinyin: fuzzyPinyin,
            autoSpaceBetweenCJKAndASCII: autoSpaceBetweenCJKAndASCII,
            traditionalChineseEnabled: traditionalChineseEnabled,
            unicodeFontStyle: unicodeFontStyle,
            geometricErrorCorrectionEnabled: geometricErrorCorrectionEnabled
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
