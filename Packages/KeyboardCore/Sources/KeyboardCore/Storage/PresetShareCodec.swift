import Compression
import Foundation

/// Errors raised while encoding or decoding `FK1:` QR / short clipboard share codes.
public enum ShareCodeError: Error, Equatable, Sendable {
    case invalidPrefix
    case invalidBase64
    case decompressionFailed
    case payloadTooLarge
    case unsupportedVersion
    case corruptPayload
}

private enum CompactAction: Codable {
    case tag(String)
    case macro([MacroStep])

    init(from action: KeyAction) {
        switch action {
        case .character(let s): self = .tag("c:\(s)")
        case .insertText(let s): self = .tag("i:\(s)")
        case .backspace: self = .tag("bs")
        case .space: self = .tag("sp")
        case .enter: self = .tag("en")
        case .shift: self = .tag("sh")
        case .switchLayer(let l): self = .tag("l:\(l.rawValue)")
        case .toggleLanguage: self = .tag("tl")
        case .switchPreset: self = .tag("sw")
        case .nextKeyboard: self = .tag("nk")
        case .dismissKeyboard: self = .tag("dk")
        case .moveCursor(let d): self = .tag("mc:\(d)")
        case .pasteClipboard: self = .tag("pc")
        case .toggleOneHanded: self = .tag("oh")
        case .openSnippets: self = .tag("sn")
        case .openClipboardHistory: self = .tag("ch")
        case .openEmojiPanel: self = .tag("em")
        case .cycleInputSchema: self = .tag("cs")
        case .toggleTrackpad: self = .tag("tp")
        case .macro(let steps): self = .macro(steps)
        case .toggleTraditionalChinese: self = .tag("tc")
        case .cycleUnicodeFontStyle: self = .tag("uf")
        case .openTextEditPanel: self = .tag("te")
        case .toggleFloatingMode: self = .tag("fl")
        case .openTranslationPanel: self = .tag("tr")
        case .openAIAssistPanel: self = .tag("ai")
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let str = try? container.decode(String.self) {
            self = .tag(str)
            return
        }
        let steps = try container.decode([MacroStep].self)
        self = .macro(steps)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .tag(let str): try container.encode(str)
        case .macro(let steps): try container.encode(steps)
        }
    }

    func toKeyAction() -> KeyAction {
        switch self {
        case .macro(let steps):
            return .macro(steps)
        case .tag(let str):
            if str.hasPrefix("c:") { return .character(String(str.dropFirst(2))) }
            if str.hasPrefix("i:") { return .insertText(String(str.dropFirst(2))) }
            if str.hasPrefix("l:"), let layer = LayerId(rawValue: String(str.dropFirst(2))) {
                return .switchLayer(layer)
            }
            if str.hasPrefix("mc:"), let delta = Int(str.dropFirst(3)) {
                return .moveCursor(delta)
            }
            switch str {
            case "bs": return .backspace
            case "sp": return .space
            case "en": return .enter
            case "sh": return .shift
            case "tl": return .toggleLanguage
            case "sw": return .switchPreset
            case "nk": return .nextKeyboard
            case "dk": return .dismissKeyboard
            case "pc": return .pasteClipboard
            case "oh": return .toggleOneHanded
            case "sn": return .openSnippets
            case "ch": return .openClipboardHistory
            case "em": return .openEmojiPanel
            case "cs": return .cycleInputSchema
            case "tp": return .toggleTrackpad
            case "tc": return .toggleTraditionalChinese
            case "uf": return .cycleUnicodeFontStyle
            case "te": return .openTextEditPanel
            case "fl": return .toggleFloatingMode
            case "tr": return .openTranslationPanel
            case "ai": return .openAIAssistPanel
            default: return .insertText("")
            }
        }
    }
}

private struct CompactShareKey: Codable {
    /// `[x, y, w, h]` quantized to `0...1_000` (0.1% of canvas) for compact, noise-free JSON.
    var f: [Int]
    var z: Int?
    var l: String
    var ul: String?
    var dl: String?
    var ll: String?
    var rl: String?
    /// Omitted when `primaryAction == .character(label.lowercased())`.
    var pa: CompactAction?
    /// Omitted when `swipeUpAction == .insertText(swipeUpLabel)`.
    var ua: CompactAction?
    var da: CompactAction?
    var la: CompactAction?
    var ra: CompactAction?
    var lp: CompactAction?
    var lc: [String]?
    var sym: String?
    var ov: KeyStyleOverride?

    init(from key: CanvasKeySpec) {
        self.f = [
            Int((key.frame.x * 1_000).rounded()),
            Int((key.frame.y * 1_000).rounded()),
            Int((key.frame.width * 1_000).rounded()),
            Int((key.frame.height * 1_000).rounded()),
        ]
        self.z = key.zIndex == 0 ? nil : key.zIndex
        self.l = key.label
        self.ul = key.swipeUpLabel
        self.dl = key.swipeDownLabel
        self.ll = key.swipeLeftLabel
        self.rl = key.swipeRightLabel

        if case let .character(ch) = key.primaryAction, ch == key.label.lowercased(), !ch.isEmpty {
            self.pa = nil
        } else {
            self.pa = CompactAction(from: key.primaryAction)
        }

        if let upLabel = key.swipeUpLabel, !upLabel.isEmpty, key.swipeUpAction == .insertText(upLabel) {
            self.ua = nil
        } else {
            self.ua = key.swipeUpAction.map(CompactAction.init(from:))
        }

        self.da = key.swipeDownAction.map(CompactAction.init(from:))
        self.la = key.swipeLeftAction.map(CompactAction.init(from:))
        self.ra = key.swipeRightAction.map(CompactAction.init(from:))
        self.lp = key.longPressAction.map(CompactAction.init(from:))
        self.lc = key.longPressCandidates
        self.sym = key.symbolName
        if var override = key.styleOverride {
            override.textureAssetName = nil
            self.ov = override
        } else {
            self.ov = nil
        }
    }

    func toCanvasKeySpec() -> CanvasKeySpec {
        let rx = f.count > 0 ? Double(f[0]) / 1_000.0 : 0.0
        let ry = f.count > 1 ? Double(f[1]) / 1_000.0 : 0.0
        let rw = f.count > 2 ? Double(f[2]) / 1_000.0 : NormalizedRect.minWidth
        let rh = f.count > 3 ? Double(f[3]) / 1_000.0 : NormalizedRect.minHeight
        let resolvedPrimary = pa?.toKeyAction() ?? .character(l.lowercased())
        let resolvedSwipeUp: KeyAction? = if let ua {
            ua.toKeyAction()
        } else if let ul, !ul.isEmpty {
            .insertText(ul)
        } else {
            nil
        }
        return CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: rx, y: ry, width: rw, height: rh).clamped(),
            zIndex: z ?? 0,
            label: l,
            swipeUpLabel: ul,
            swipeDownLabel: dl,
            swipeLeftLabel: ll,
            swipeRightLabel: rl,
            primaryAction: resolvedPrimary,
            swipeUpAction: resolvedSwipeUp,
            swipeDownAction: da?.toKeyAction(),
            swipeLeftAction: la?.toKeyAction(),
            swipeRightAction: ra?.toKeyAction(),
            longPressAction: lp?.toKeyAction(),
            longPressCandidates: lc,
            symbolName: sym,
            styleOverride: ov
        ).sanitized()
    }
}

private struct CompactCanvasConfig: Codable {
    var ph: Int
    var lh: Int
    var th: Int
    var sr: Int
    var hg: Bool
    var ap: Bool
    var ee: Bool
    var hm: Bool
    var ds: String?
    /// Enabled toolbar item kinds in display order (titles/icons/actions restored from `ToolbarItemSpec.defaultItems`).
    var tb: [ToolbarItemKind]
    var sp: Bool?
    var tc: Bool?
    var uf: UnicodeFontStyle?
    var fp: FuzzyPinyinConfig?
    var ge: Bool?

    init(from config: CanvasConfig) {
        self.ph = Int(config.portraitHeight.rounded())
        self.lh = Int(config.landscapeHeight.rounded())
        self.th = Int(config.topBarHeight.rounded())
        self.sr = Int(config.snapGapRadius.rounded())
        self.hg = config.autoHideRedundantGlobe
        self.ap = config.autoPairPunctuation
        self.ee = config.enableEmojiCandidates
        self.hm = config.touchHeatmapEnabled
        self.ds = config.defaultSchemaId
        self.tb = config.toolbarItems.filter(\.isEnabled).map(\.kind)
        self.sp = config.autoSpaceBetweenCJKAndASCII ? true : nil
        self.tc = config.traditionalChineseEnabled ? true : nil
        self.uf = config.unicodeFontStyle == .normal ? nil : config.unicodeFontStyle
        self.fp = config.fuzzyPinyin.hasAnyEnabled ? config.fuzzyPinyin : nil
        self.ge = config.geometricErrorCorrectionEnabled ? true : nil
    }

    func toCanvasConfig() -> CanvasConfig {
        let enabledSet = Set(tb)
        var items = ToolbarItemSpec.defaultItems.map { item -> ToolbarItemSpec in
            var copy = item
            copy.isEnabled = enabledSet.contains(item.kind)
            return copy
        }
        // Preserve custom order of enabled items if present (ignore duplicates safely).
        var orderMap: [ToolbarItemKind: Int] = [:]
        for (offset, kind) in tb.enumerated() where orderMap[kind] == nil {
            orderMap[kind] = offset
        }
        items.sort { lhs, rhs in
            let lOrd = orderMap[lhs.kind] ?? Int.max
            let rOrd = orderMap[rhs.kind] ?? Int.max
            return lOrd < rOrd
        }
        return CanvasConfig(
            portraitHeight: Double(ph),
            landscapeHeight: Double(lh),
            topBarHeight: Double(th),
            snapGapRadius: Double(sr),
            toolbarItems: items,
            autoHideRedundantGlobe: hg,
            autoPairPunctuation: ap,
            enableEmojiCandidates: ee,
            defaultSchemaId: ds,
            touchHeatmapEnabled: hm,
            fuzzyPinyin: fp ?? FuzzyPinyinConfig(),
            autoSpaceBetweenCJKAndASCII: sp ?? false,
            traditionalChineseEnabled: tc ?? false,
            unicodeFontStyle: uf ?? .normal,
            geometricErrorCorrectionEnabled: ge ?? false
        ).sanitized()
    }
}

private struct CompactSharePreset: Codable {
    var name: String
    var mode: String
    var canvas: CompactCanvasConfig
    var skin: SkinSpec
    var layers: [String: [CompactShareKey]]

    init(from preset: KeyboardPreset) {
        self.name = preset.name
        self.mode = preset.inputModeId
        self.canvas = CompactCanvasConfig(from: preset.canvas)
        self.skin = preset.skin
        var compactLayers: [String: [CompactShareKey]] = [:]
        for layerId in LayerId.allCases {
            if let layer = preset.layers[layerId] {
                compactLayers[layerId.rawValue] = layer.keys.map(CompactShareKey.init(from:))
            }
        }
        self.layers = compactLayers
    }

    func toKeyboardPreset() -> KeyboardPreset {
        var decodedLayers: [LayerId: KeyLayer] = [:]
        for (rawKey, compactKeys) in layers {
            if let layerId = LayerId(rawValue: rawKey) {
                decodedLayers[layerId] = KeyLayer(id: layerId, keys: compactKeys.map { $0.toCanvasKeySpec() })
            }
        }
        return KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: UUID(),
            name: name,
            updatedAt: Date(),
            inputModeId: mode,
            canvas: canvas.toCanvasConfig(),
            layers: decodedLayers,
            skin: skin
        ).sanitized()
    }
}

private struct ShareablePresetPayload: Codable {
    var version: Int
    var compact: CompactSharePreset?
    var preset: KeyboardPreset?
}

private struct SharePayloadVersionProbe: Decodable {
    let version: Int
}

/// Zlib + Base64URL (`FK1:`) codec for compact, offline keyboard preset sharing via QR codes or clipboard.
/// Strips heavy image assets (backgrounds & keycap textures) and enforces a strict 256 KB streaming decompression cap.
public enum PresetShareCodec: Sendable {
    public static let prefix = "FK1:"
    public static let currentShareVersion = 1
    public static let maxRecommendedQRBytes = 2_200
    public static let maxEncodedCodeLength = 32_768
    public static let maxDecompressedBytes = 256 * 1024

    /// Strips heavy image assets (backgrounds + keycap textures) so the preset fits cleanly in QR codes.
    public static func strippingHeavyAssets(from preset: KeyboardPreset) -> KeyboardPreset {
        var stripped = preset.sanitized()
        stripped.updatedAt = Date(timeIntervalSince1970: 0)

        stripped.skin.light = stripPaletteAssets(stripped.skin.light)
        stripped.skin.dark = stripPaletteAssets(stripped.skin.dark)

        for layerId in stripped.layers.keys {
            if var layer = stripped.layers[layerId] {
                for idx in layer.keys.indices {
                    if var override = layer.keys[idx].styleOverride {
                        override.textureAssetName = nil
                        layer.keys[idx].styleOverride = override
                    }
                }
                stripped.layers[layerId] = layer
            }
        }
        return stripped
    }

    public static func encode(_ preset: KeyboardPreset) throws -> String {
        let stripped = strippingHeavyAssets(from: preset)
        let payload = ShareablePresetPayload(
            version: currentShareVersion,
            compact: CompactSharePreset(from: stripped),
            preset: nil
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let jsonData = try encoder.encode(payload)
        guard jsonData.count <= maxDecompressedBytes else {
            throw ShareCodeError.payloadTooLarge
        }
        let compressed = try zlibCompress(jsonData)
        let encoded = base64URLEncode(compressed)
        return prefix + encoded
    }

    public static func decode(_ shareCode: String) throws -> KeyboardPreset {
        let trimmed = shareCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count <= maxEncodedCodeLength else {
            throw ShareCodeError.payloadTooLarge
        }
        guard trimmed.hasPrefix(prefix) else {
            throw ShareCodeError.invalidPrefix
        }
        let body = String(trimmed.dropFirst(prefix.count))
        guard !body.isEmpty, let compressed = base64URLDecode(body) else {
            throw ShareCodeError.invalidBase64
        }

        let jsonData = try zlibDecompressStreaming(compressed, maxBytes: maxDecompressedBytes)

        let decoder = JSONDecoder()
        let probe: SharePayloadVersionProbe
        do {
            probe = try decoder.decode(SharePayloadVersionProbe.self, from: jsonData)
        } catch {
            throw ShareCodeError.corruptPayload
        }
        guard probe.version == currentShareVersion else {
            throw ShareCodeError.unsupportedVersion
        }

        let payload: ShareablePresetPayload
        do {
            payload = try decoder.decode(ShareablePresetPayload.self, from: jsonData)
        } catch {
            throw ShareCodeError.corruptPayload
        }

        if let compact = payload.compact {
            return compact.toKeyboardPreset()
        }
        if let legacyPreset = payload.preset {
            guard legacyPreset.schemaVersion == KeyboardPreset.currentSchemaVersion else {
                throw ShareCodeError.unsupportedVersion
            }
            var imported = strippingHeavyAssets(from: legacyPreset.sanitized())
            imported.id = UUID()
            imported.updatedAt = Date()
            return imported
        }
        throw ShareCodeError.corruptPayload
    }

    // MARK: - Helpers

    private static func stripPaletteAssets(_ palette: ThemePalette) -> ThemePalette {
        var copy = palette
        if case .image = copy.background {
            copy.background = .solid(copy.candidateBarStyle.backgroundColor)
        }
        copy.keyStyle.textureAssetName = nil
        copy.specialKeyStyle.textureAssetName = nil
        return copy
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ string: String) -> Data? {
        var standard = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = standard.count % 4
        if remainder == 1 {
            return nil
        }
        if remainder > 0 {
            standard.append(String(repeating: "=", count: 4 - remainder))
        }
        return Data(base64Encoded: standard)
    }

    internal static func zlibCompress(_ data: Data) throws -> Data {
        try runCompressionStream(operation: COMPRESSION_STREAM_ENCODE, input: data, maxOutputBytes: nil)
    }

    internal static func zlibDecompressStreaming(_ data: Data, maxBytes: Int) throws -> Data {
        try runCompressionStream(operation: COMPRESSION_STREAM_DECODE, input: data, maxOutputBytes: maxBytes)
    }

    private static func runCompressionStream(
        operation: compression_stream_operation,
        input: Data,
        maxOutputBytes: Int?
    ) throws -> Data {
        let dummyDst = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        let dummySrc = UnsafePointer<UInt8>(dummyDst)
        defer { dummyDst.deallocate() }

        var stream = compression_stream(
            dst_ptr: dummyDst,
            dst_size: 0,
            src_ptr: dummySrc,
            src_size: 0,
            state: nil
        )
        let initStatus = compression_stream_init(&stream, operation, COMPRESSION_ZLIB)
        guard initStatus == COMPRESSION_STATUS_OK else {
            throw ShareCodeError.decompressionFailed
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 16 * 1024
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuffer.deallocate() }

        var output = Data()
        let flags = Int32(COMPRESSION_STREAM_FINALIZE.rawValue)

        return try input.withUnsafeBytes { rawBuffer in
            let srcBase = rawBuffer.bindMemory(to: UInt8.self).baseAddress ?? dummySrc
            stream.src_ptr = srcBase
            stream.src_size = input.count

            while true {
                let prevSrcSize = stream.src_size
                stream.dst_ptr = dstBuffer
                stream.dst_size = chunkSize

                let status = compression_stream_process(&stream, flags)
                let produced = chunkSize - stream.dst_size

                if produced > 0 {
                    if let limit = maxOutputBytes {
                        let (nextCount, overflow) = output.count.addingReportingOverflow(produced)
                        if overflow || nextCount > limit {
                            throw ShareCodeError.payloadTooLarge
                        }
                    }
                    output.append(dstBuffer, count: produced)
                }

                switch status {
                case COMPRESSION_STATUS_OK:
                    if produced == 0 && (stream.src_size == 0 || stream.src_size == prevSrcSize) {
                        throw ShareCodeError.decompressionFailed
                    }
                    continue
                case COMPRESSION_STATUS_END:
                    return output
                default:
                    throw ShareCodeError.decompressionFailed
                }
            }
        }
    }
}
