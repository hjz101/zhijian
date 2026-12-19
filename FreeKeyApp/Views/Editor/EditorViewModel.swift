import CoreGraphics
import Foundation
import ImageIO
import KeyboardCore
import Observation
import UniformTypeIdentifiers

/// Active inspector tab in the bottom drawer of `FreeCanvasEditorView`.
enum EditorInspectorTab: String, CaseIterable, Identifiable {
    case key = "按键"
    case skin = "皮肤"
    case canvas = "画布"

    var id: String { rawValue }
}

/// Corner and edge handles for free-canvas key resizing.
enum ResizeHandle: CaseIterable, Equatable, Sendable {
    case topLeft
    case top
    case topRight
    case left
    case right
    case bottomLeft
    case bottom
    case bottomRight
}

/// Target surface for importing a keycap image texture.
enum KeycapTextureTarget: Equatable, Sendable {
    case globalNormal(isDark: Bool)
    case globalSpecial(isDark: Bool)
    case selectedKey
    case key(id: UUID, layer: LayerId)
}

/// Errors raised while importing and compressing a custom background or keycap texture image.
enum BackgroundImageError: LocalizedError, Equatable {
    case invalidImageData
    case encodingFailed
    case sizeLimitExceeded

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "无法解析所选图片，请更换其他照片重试。"
        case .encodingFailed:
            return "压缩图片失败，请重试。"
        case .sizeLimitExceeded:
            return "压缩后图片仍超过大小上限，请选择分辨率更低或画面更简洁的图片。"
        }
    }
}

/// State controller for the WYSIWYG free-canvas editor, undo/redo history, multi-select batch layout,
/// alignment snapping, staged image/texture assets, and local touch-offset heatmap optimization.
@MainActor
@Observable
final class EditorViewModel {
    private nonisolated static let maxBackgroundPixelSize = 1290
    private nonisolated static let maxBackgroundBytes = 1 * 1024 * 1024
    private nonisolated static let maxTexturePixelSize = 256
    private nonisolated static let maxTextureBytes = 256 * 1024
    private static let maxUndoDepth = 50

    var draft: KeyboardPreset
    var activeLayer: LayerId = .main
    var selectedKeyID: UUID?
    var isMultiSelectMode: Bool = false {
        didSet {
            if !isMultiSelectMode {
                selectedKeyIDs = selectedKeyID.map { [$0] } ?? []
            } else if let selectedKeyID {
                selectedKeyIDs.insert(selectedKeyID)
            }
        }
    }
    var selectedKeyIDs: Set<UUID> = []
    var magneticSnapEnabled: Bool = true
    var isPreviewDark: Bool = false
    var isLandscapePreview: Bool = false
    var isTestMode: Bool = false
    var inspectorTab: EditorInspectorTab = .key
    var showHeatmapOverlay: Bool = false
    var touchHeatmap: PresetTouchHeatmap?
    var errorMessage: String?
    var infoMessage: String?

    private(set) var alignmentGuides: [AlignmentGuide] = []
    private(set) var overlappingKeyIDs: Set<UUID> = []
    private(set) var pendingAssets: [String: Data] = [:]

    private var undoStack: [KeyboardPreset] = []
    private var redoStack: [KeyboardPreset] = []
    private var isGestureActive = false
    private var gestureInitialFrame: NormalizedRect?
    private var gestureStartSnapshot: KeyboardPreset?
    private var batchStartSnapshot: KeyboardPreset?

    private let existingAssetURLProvider: ((UUID, String) -> URL)?
    private let heatmapStore: TouchHeatmapStore
    private nonisolated let stagingDirectory: URL

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var currentLayerKeys: [CanvasKeySpec] {
        draft.layers[activeLayer]?.keys ?? []
    }

    var selectedKey: CanvasKeySpec? {
        guard let selectedKeyID else { return nil }
        return currentLayerKeys.first { $0.id == selectedKeyID }
    }

    var activePalette: ThemePalette {
        isPreviewDark ? draft.skin.dark : draft.skin.light
    }

    var activeLayerHeatmapStats: [KeyTouchOffsetStat] {
        (touchHeatmap?.stats ?? []).filter { $0.layerId == activeLayer }
    }

    init(
        preset: KeyboardPreset,
        assetURLProvider: ((UUID, String) -> URL)? = nil,
        heatmapRootDirectory: URL? = nil
    ) {
        self.draft = preset.sanitized()
        self.existingAssetURLProvider = assetURLProvider
        self.heatmapStore = TouchHeatmapStore(
            rootDirectory: heatmapRootDirectory ?? PresetGalleryStore.defaultStorageRootURL()
        )
        self.stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-editor-assets-\(UUID().uuidString)", isDirectory: true)
        reloadHeatmap()
    }

    deinit {
        try? FileManager.default.removeItem(at: stagingDirectory)
    }

    // MARK: - Layer & Selection

    func selectLayer(_ layer: LayerId) {
        endKeyTransform()
        activeLayer = layer
        alignmentGuides = []
        overlappingKeyIDs = []
        let validIDs = Set(draft.layers[layer]?.keys.map(\.id) ?? [])
        selectedKeyIDs = selectedKeyIDs.intersection(validIDs)
        if let selectedKeyID, !validIDs.contains(selectedKeyID) {
            self.selectedKeyID = nil
        } else if let selectedKey {
            recomputeOverlaps(for: selectedKey)
        }
    }

    func selectKey(at point: CGPoint, in canvasSize: CGSize) {
        endKeyTransform()
        let hit = HitTestEngine.hitKey(
            at: point,
            in: canvasSize,
            keys: currentLayerKeys,
            snapGapRadius: draft.canvas.snapGapRadius
        )
        if isMultiSelectMode {
            if let hit {
                toggleKeySelection(id: hit.id)
            }
            alignmentGuides = []
            overlappingKeyIDs = []
            return
        }

        selectedKeyID = hit?.id
        selectedKeyIDs = hit.map { [$0.id] } ?? []
        alignmentGuides = []
        if let hit {
            recomputeOverlaps(for: hit)
        } else {
            overlappingKeyIDs = []
        }
    }

    func toggleKeySelection(id: UUID) {
        if selectedKeyIDs.contains(id) {
            selectedKeyIDs.remove(id)
            if selectedKeyID == id {
                selectedKeyID = selectedKeyIDs.first
            }
        } else {
            selectedKeyIDs.insert(id)
            selectedKeyID = id
        }
    }

    func selectAllKeysInActiveLayer() {
        isMultiSelectMode = true
        let ids = Set(currentLayerKeys.map(\.id))
        selectedKeyIDs = ids
        if selectedKeyID == nil {
            selectedKeyID = currentLayerKeys.first?.id
        }
    }

    func clearMultiSelection() {
        selectedKeyIDs = []
        selectedKeyID = nil
        alignmentGuides = []
        overlappingKeyIDs = []
    }

    func alignSelectedKeys(_ alignment: BatchAlignment) {
        guard selectedKeyIDs.count >= 2,
              let keys = draft.layers[activeLayer]?.keys else {
            return
        }
        let updated = CanvasBatchLayoutEngine.align(keys, selectedIDs: selectedKeyIDs, alignment: alignment)
        guard updated != keys else { return }
        pushUndoSnapshot(draft)
        draft.layers[activeLayer]?.keys = updated
        alignmentGuides = []
        syncSelectionAndOverlapsAfterStateChange()
    }

    func distributeSelectedKeys(_ mode: BatchDistribution) {
        let minRequired = (mode == .horizontal || mode == .vertical) ? 3 : 2
        guard selectedKeyIDs.count >= minRequired,
              let keys = draft.layers[activeLayer]?.keys else {
            return
        }
        let updated = CanvasBatchLayoutEngine.distribute(keys, selectedIDs: selectedKeyIDs, mode: mode)
        guard updated != keys else { return }
        pushUndoSnapshot(draft)
        draft.layers[activeLayer]?.keys = updated
        alignmentGuides = []
        syncSelectionAndOverlapsAfterStateChange()
    }

    // MARK: - Touch Heatmap & Ergonomic Optimization

    func reloadHeatmap() {
        touchHeatmap = heatmapStore.load(presetId: draft.id)
    }

    func recordLiveTestTouchSample(keyId: UUID, dx: Double, dy: Double) {
        guard draft.canvas.touchHeatmapEnabled else { return }
        if let updated = try? heatmapStore.recordBatch(
            presetId: draft.id,
            samples: [(keyId: keyId, layerId: activeLayer, dx: dx, dy: dy)]
        ) {
            touchHeatmap = updated
        }
    }

    @discardableResult
    func applyErgonomicAdjustment() -> Int {
        guard let heatmap = touchHeatmap,
              let keys = draft.layers[activeLayer]?.keys else {
            return 0
        }
        let (optimized, count) = ErgonomicLayoutOptimizer.optimize(
            keys: keys,
            layerId: activeLayer,
            heatmap: heatmap
        )
        guard count > 0 else {
            infoMessage = "当前层暂无达到微调条件的偏移按键（需单键 ≥ 5 次采样且平均偏移 ≥ 8%）。"
            return 0
        }
        pushUndoSnapshot(draft)
        draft.layers[activeLayer]?.keys = optimized
        alignmentGuides = []
        syncSelectionAndOverlapsAfterStateChange()
        infoMessage = "已根据本地落点热力图微调 \(count) 个按键位置（可撤销）。"
        return count
    }

    func resetHeatmap() {
        do {
            try heatmapStore.reset(presetId: draft.id)
            touchHeatmap = PresetTouchHeatmap(presetId: draft.id)
            infoMessage = "已清空当前方案的本地热力图统计数据。"
        } catch {
            errorMessage = "清空热力图失败：\(error.localizedDescription)"
        }
    }

    // MARK: - Undo / Redo

    func undo() {
        endKeyTransform()
        endBatchEdit()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(draft)
        draft = previous
        alignmentGuides = []
        syncSelectionAndOverlapsAfterStateChange()
    }

    func redo() {
        endKeyTransform()
        endBatchEdit()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(draft)
        draft = next
        alignmentGuides = []
        syncSelectionAndOverlapsAfterStateChange()
    }

    func beginBatchEdit() {
        if batchStartSnapshot == nil {
            batchStartSnapshot = draft
        }
    }

    func endBatchEdit() {
        if let snapshot = batchStartSnapshot, snapshot != draft {
            pushUndoSnapshot(snapshot)
        }
        batchStartSnapshot = nil
    }

    // MARK: - Transform Gestures

    func beginKeyTransform() {
        guard !isGestureActive else { return }
        isGestureActive = true
        gestureStartSnapshot = draft
        gestureInitialFrame = selectedKey?.frame
    }

    func endKeyTransform() {
        isGestureActive = false
        gestureStartSnapshot = nil
        gestureInitialFrame = nil
        alignmentGuides = []
    }

    func moveSelectedKey(translation: CGSize, canvasSize: CGSize) {
        guard canvasSize.width.isFinite, canvasSize.height.isFinite,
              canvasSize.width > 0, canvasSize.height > 0,
              let keyIndex = selectedKeyIndex(),
              var keys = draft.layers[activeLayer]?.keys else {
            return
        }

        let currentKey = keys[keyIndex]
        let baseFrame = isGestureActive ? (gestureInitialFrame ?? currentKey.frame) : currentKey.frame
        let dx = Double(translation.width / canvasSize.width)
        let dy = Double(translation.height / canvasSize.height)
        let proposed = NormalizedRect(
            x: baseFrame.x + dx,
            y: baseFrame.y + dy,
            width: baseFrame.width,
            height: baseFrame.height
        ).clamped()

        let others = keys.filter { $0.id != currentKey.id }
        let result = CanvasAlignmentEngine.evaluate(
            movingKeyID: currentKey.id,
            proposedFrame: proposed,
            otherKeys: others,
            canvasSize: canvasSize,
            magneticSnapEnabled: magneticSnapEnabled
        )

        recordTransformUndoIfChanged(from: currentKey.frame, to: result.snappedFrame)
        keys[keyIndex].frame = result.snappedFrame
        draft.layers[activeLayer]?.keys = keys
        alignmentGuides = result.guides
        overlappingKeyIDs = Set(result.overlappingKeyIDs)
    }

    func resizeSelectedKey(handle: ResizeHandle, translation: CGSize, canvasSize: CGSize) {
        guard canvasSize.width.isFinite, canvasSize.height.isFinite,
              canvasSize.width > 0, canvasSize.height > 0,
              let keyIndex = selectedKeyIndex(),
              var keys = draft.layers[activeLayer]?.keys else {
            return
        }

        let currentKey = keys[keyIndex]
        let base = isGestureActive ? (gestureInitialFrame ?? currentKey.frame) : currentKey.frame
        let dx = Double(translation.width / canvasSize.width)
        let dy = Double(translation.height / canvasSize.height)

        var newX = base.x
        var newY = base.y
        var newWidth = base.width
        var newHeight = base.height

        switch handle {
        case .left, .topLeft, .bottomLeft:
            let rightEdge = base.x + base.width
            newX = min(max(0.0, base.x + dx), rightEdge - NormalizedRect.minWidth)
            newWidth = rightEdge - newX
        case .right, .topRight, .bottomRight:
            newWidth = min(max(NormalizedRect.minWidth, base.width + dx), 1.0 - base.x)
        case .top, .bottom:
            break
        }

        switch handle {
        case .top, .topLeft, .topRight:
            let bottomEdge = base.y + base.height
            newY = min(max(0.0, base.y + dy), bottomEdge - NormalizedRect.minHeight)
            newHeight = bottomEdge - newY
        case .bottom, .bottomLeft, .bottomRight:
            newHeight = min(max(NormalizedRect.minHeight, base.height + dy), 1.0 - base.y)
        case .left, .right:
            break
        }

        let resized = NormalizedRect(x: newX, y: newY, width: newWidth, height: newHeight).clamped()
        let others = keys.filter { $0.id != currentKey.id }
        let overlapResult = CanvasAlignmentEngine.evaluate(
            movingKeyID: currentKey.id,
            proposedFrame: resized,
            otherKeys: others,
            canvasSize: canvasSize,
            magneticSnapEnabled: false
        )

        recordTransformUndoIfChanged(from: currentKey.frame, to: overlapResult.snappedFrame)
        keys[keyIndex].frame = overlapResult.snappedFrame
        draft.layers[activeLayer]?.keys = keys
        alignmentGuides = []
        overlappingKeyIDs = Set(overlapResult.overlappingKeyIDs)
    }

    // MARK: - Key Editing & Layer Ordering

    @discardableResult
    func addCustomKey(label: String = "新键", action: KeyAction = .insertText("你好")) -> CanvasKeySpec {
        pushUndoSnapshot(draft)
        var layer = draft.layers[activeLayer] ?? KeyLayer(id: activeLayer, keys: [])
        let nextZ = (layer.keys.map(\.zIndex).max() ?? 0) + 1
        let newKey = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.42, y: 0.35, width: 0.16, height: 0.22).clamped(),
            zIndex: nextZ,
            label: label,
            primaryAction: action
        )
        layer.keys.append(newKey)
        draft.layers[activeLayer] = layer
        selectedKeyID = newKey.id
        selectedKeyIDs = [newKey.id]
        alignmentGuides = []
        recomputeOverlaps(for: newKey)
        return newKey
    }

    @discardableResult
    func duplicateSelectedKey() -> CanvasKeySpec? {
        guard let source = selectedKey else { return nil }
        pushUndoSnapshot(draft)
        var layer = draft.layers[activeLayer] ?? KeyLayer(id: activeLayer, keys: [])
        let nextZ = (layer.keys.map(\.zIndex).max() ?? 0) + 1
        var copy = source
        copy.id = UUID()
        copy.zIndex = nextZ
        copy.frame = NormalizedRect(
            x: source.frame.x + 0.03,
            y: source.frame.y + 0.03,
            width: source.frame.width,
            height: source.frame.height
        ).clamped()
        layer.keys.append(copy)
        draft.layers[activeLayer] = layer
        selectedKeyID = copy.id
        selectedKeyIDs = [copy.id]
        alignmentGuides = []
        recomputeOverlaps(for: copy)
        return copy
    }

    func deleteSelectedKey() {
        guard let keyIndex = selectedKeyIndex(),
              var keys = draft.layers[activeLayer]?.keys else {
            return
        }
        pushUndoSnapshot(draft)
        let removedID = keys[keyIndex].id
        keys.remove(at: keyIndex)
        draft.layers[activeLayer]?.keys = keys
        selectedKeyIDs.remove(removedID)
        selectedKeyID = selectedKeyIDs.first
        alignmentGuides = []
        overlappingKeyIDs = []
    }

    func bringSelectedKeyToFront() {
        guard let keyIndex = selectedKeyIndex(),
              var keys = draft.layers[activeLayer]?.keys else {
            return
        }
        let maxZ = keys.map(\.zIndex).max() ?? 0
        guard keys[keyIndex].zIndex <= maxZ else { return }
        pushUndoSnapshot(draft)
        keys[keyIndex].zIndex = maxZ + 1
        draft.layers[activeLayer]?.keys = keys
    }

    func sendSelectedKeyToBack() {
        guard let keyIndex = selectedKeyIndex(),
              var keys = draft.layers[activeLayer]?.keys else {
            return
        }
        let minZ = keys.map(\.zIndex).min() ?? 0
        guard keys[keyIndex].zIndex >= minZ else { return }
        pushUndoSnapshot(draft)
        keys[keyIndex].zIndex = minZ - 1
        draft.layers[activeLayer]?.keys = keys
    }

    func updateSelectedKey(recordUndo: Bool = true, _ mutate: (inout CanvasKeySpec) -> Void) {
        guard let keyIndex = selectedKeyIndex(),
              var keys = draft.layers[activeLayer]?.keys else {
            return
        }
        if recordUndo {
            pushUndoSnapshot(draft)
        }
        mutate(&keys[keyIndex])
        keys[keyIndex] = keys[keyIndex].sanitized()
        draft.layers[activeLayer]?.keys = keys
        recomputeOverlaps(for: keys[keyIndex])
    }

    func mutateDraft(recordUndo: Bool = true, _ mutate: (inout KeyboardPreset) -> Void) {
        if recordUndo {
            pushUndoSnapshot(draft)
        }
        mutate(&draft)
        draft = draft.sanitized()
    }

    func resetToSafeDefault() {
        endKeyTransform()
        endBatchEdit()
        pushUndoSnapshot(draft)
        let template = StarterTemplates.standard26Key()
        let preservedID = draft.id
        let preservedName = draft.name
        draft = KeyboardPreset(
            schemaVersion: KeyboardPreset.currentSchemaVersion,
            id: preservedID,
            name: preservedName,
            updatedAt: Date(),
            inputModeId: template.inputModeId,
            canvas: template.canvas,
            layers: template.layers,
            skin: template.skin
        )
        alignmentGuides = []
        syncSelectionAndOverlapsAfterStateChange()
    }

    // MARK: - Background Images, Keycap Textures & Assets

    func setBackgroundImage(_ imageData: Data, forLight: Bool) async throws {
        let compressedJPEG = try await Task.detached(priority: .userInitiated) {
            try Self.downsampleAndEncodeJPEG(
                from: imageData,
                maxSizes: [Self.maxBackgroundPixelSize, 960, 720],
                maxBytes: Self.maxBackgroundBytes
            )
        }.value
        let side = forLight ? "light" : "dark"
        let assetName = "bg_\(side)_\(UUID().uuidString.prefix(8).lowercased()).jpg"

        try stageAsset(name: assetName, data: compressedJPEG)

        pushUndoSnapshot(draft)
        let existingBackground = forLight ? draft.skin.light.background : draft.skin.dark.background
        let contentMode: BackgroundContentMode
        let blurRadius: Double
        let dimOpacity: Double
        if case let .image(_, mode, blur, dim) = existingBackground {
            contentMode = mode
            blurRadius = blur
            dimOpacity = dim
        } else {
            contentMode = .fill
            blurRadius = 0.0
            dimOpacity = 0.2
        }
        let updated = BackgroundStyle.image(
            assetName: assetName,
            contentMode: contentMode,
            blurRadius: blurRadius,
            dimOpacity: dimOpacity
        ).sanitized()
        if forLight {
            draft.skin.light.background = updated
        } else {
            draft.skin.dark.background = updated
        }
    }

    func setKeycapTexture(_ imageData: Data, target: KeycapTextureTarget) async throws {
        let encoded = try await Task.detached(priority: .userInitiated) {
            try Self.downsampleAndEncodeTexture(from: imageData)
        }.value
        let ext = encoded.isPNG ? "png" : "jpg"
        let assetName = "tex_\(UUID().uuidString.prefix(8).lowercased()).\(ext)"
        try stageAsset(name: assetName, data: encoded.data)

        switch target {
        case let .globalNormal(isDark):
            pushUndoSnapshot(draft)
            if isDark {
                draft.skin.dark.keyStyle.textureAssetName = assetName
            } else {
                draft.skin.light.keyStyle.textureAssetName = assetName
            }
        case let .globalSpecial(isDark):
            pushUndoSnapshot(draft)
            if isDark {
                draft.skin.dark.specialKeyStyle.textureAssetName = assetName
            } else {
                draft.skin.light.specialKeyStyle.textureAssetName = assetName
            }
        case .selectedKey:
            updateSelectedKey { key in
                var override = key.styleOverride ?? KeyStyleOverride()
                override.textureAssetName = assetName
                key.styleOverride = override
            }
        case let .key(id, layer):
            guard var keys = draft.layers[layer]?.keys,
                  let idx = keys.firstIndex(where: { $0.id == id }) else {
                return
            }
            pushUndoSnapshot(draft)
            var override = keys[idx].styleOverride ?? KeyStyleOverride()
            override.textureAssetName = assetName
            keys[idx].styleOverride = override
            keys[idx] = keys[idx].sanitized()
            draft.layers[layer]?.keys = keys
        }
    }

    private func stageAsset(name: String, data: Data) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        let stagedURL = stagingDirectory.appendingPathComponent(name, isDirectory: false)
        try data.write(to: stagedURL, options: .atomic)
        pendingAssets[name] = data
    }

    func assetURL(for assetName: String) -> URL? {
        guard !assetName.isEmpty,
              assetName != ".",
              assetName != "..",
              !assetName.contains("/"),
              !assetName.contains("\\"),
              !assetName.contains("\0") else {
            return nil
        }
        if pendingAssets[assetName] != nil {
            return stagingDirectory.appendingPathComponent(assetName, isDirectory: false)
        }
        return existingAssetURLProvider?(draft.id, assetName)
    }

    /// Returns only unsaved staged image & keycap texture bytes still referenced by the current draft.
    func assetsToPersist() -> [String: Data] {
        var referenced = Set<String>()
        for palette in [draft.skin.light, draft.skin.dark] {
            if case let .image(assetName, _, _, _) = palette.background, !assetName.isEmpty {
                referenced.insert(assetName)
            }
            if let normalTex = palette.keyStyle.textureAssetName, !normalTex.isEmpty {
                referenced.insert(normalTex)
            }
            if let specialTex = palette.specialKeyStyle.textureAssetName, !specialTex.isEmpty {
                referenced.insert(specialTex)
            }
        }
        for layer in draft.layers.values {
            for key in layer.keys {
                if let keyTex = key.styleOverride?.textureAssetName, !keyTex.isEmpty {
                    referenced.insert(keyTex)
                }
            }
        }
        return pendingAssets.filter { referenced.contains($0.key) }
    }

    // MARK: - Helpers

    private func selectedKeyIndex() -> Int? {
        guard let selectedKeyID,
              let keys = draft.layers[activeLayer]?.keys else {
            return nil
        }
        return keys.firstIndex { $0.id == selectedKeyID }
    }

    private func pushUndoSnapshot(_ snapshot: KeyboardPreset) {
        undoStack.append(snapshot)
        if undoStack.count > Self.maxUndoDepth {
            undoStack.removeFirst(undoStack.count - Self.maxUndoDepth)
        }
        redoStack.removeAll()
    }

    private func recordTransformUndoIfChanged(from oldFrame: NormalizedRect, to newFrame: NormalizedRect) {
        guard oldFrame != newFrame else { return }
        if isGestureActive {
            if let snapshot = gestureStartSnapshot {
                pushUndoSnapshot(snapshot)
                gestureStartSnapshot = nil
            }
        } else {
            pushUndoSnapshot(draft)
        }
    }

    private func recomputeOverlaps(for key: CanvasKeySpec) {
        let others = currentLayerKeys.filter { $0.id != key.id }
        let result = CanvasAlignmentEngine.evaluate(
            movingKeyID: key.id,
            proposedFrame: key.frame,
            otherKeys: others,
            canvasSize: CGSize(width: 393, height: max(1, draft.canvas.portraitHeight)),
            magneticSnapEnabled: false
        )
        overlappingKeyIDs = Set(result.overlappingKeyIDs)
    }

    private func syncSelectionAndOverlapsAfterStateChange() {
        let validIDs = Set(currentLayerKeys.map(\.id))
        selectedKeyIDs = selectedKeyIDs.intersection(validIDs)
        if let selectedKey {
            recomputeOverlaps(for: selectedKey)
        } else {
            selectedKeyID = nil
            overlappingKeyIDs = []
        }
    }

    private nonisolated static func downsampleAndEncodeTexture(from imageData: Data) throws -> (data: Data, isPNG: Bool) {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(imageData as CFData, sourceOptions as CFDictionary) else {
            throw BackgroundImageError.invalidImageData
        }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxTexturePixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            throw BackgroundImageError.invalidImageData
        }

        let alphaInfo = cgImage.alphaInfo
        let hasAlpha = (alphaInfo == .first || alphaInfo == .last || alphaInfo == .premultipliedFirst || alphaInfo == .premultipliedLast)
        if hasAlpha {
            let pngOutput = NSMutableData()
            if let dest = CGImageDestinationCreateWithData(pngOutput, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(dest, cgImage, nil)
                if CGImageDestinationFinalize(dest), pngOutput.length <= maxTextureBytes {
                    return (pngOutput as Data, true)
                }
            }
        }

        let jpeg = try downsampleAndEncodeJPEG(
            from: imageData,
            maxSizes: [maxTexturePixelSize, 192, 128],
            maxBytes: maxTextureBytes
        )
        return (jpeg, false)
    }

    private nonisolated static func downsampleAndEncodeJPEG(
        from imageData: Data,
        maxSizes: [Int],
        maxBytes: Int
    ) throws -> Data {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(imageData as CFData, sourceOptions as CFDictionary) else {
            throw BackgroundImageError.invalidImageData
        }

        let qualities: [CGFloat] = [0.85, 0.72, 0.58, 0.44, 0.30, 0.18]
        var encodedAny = false

        for maxSize in maxSizes {
            let thumbnailOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxSize,
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
                throw BackgroundImageError.invalidImageData
            }
            for quality in qualities {
                let output = NSMutableData()
                guard let destination = CGImageDestinationCreateWithData(
                    output,
                    UTType.jpeg.identifier as CFString,
                    1,
                    nil
                ) else {
                    throw BackgroundImageError.encodingFailed
                }
                CGImageDestinationAddImage(
                    destination,
                    cgImage,
                    [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
                )
                guard CGImageDestinationFinalize(destination) else {
                    throw BackgroundImageError.encodingFailed
                }
                encodedAny = true
                if output.length <= maxBytes {
                    return output as Data
                }
            }
        }

        throw encodedAny ? BackgroundImageError.sizeLimitExceeded : BackgroundImageError.encodingFailed
    }
}
