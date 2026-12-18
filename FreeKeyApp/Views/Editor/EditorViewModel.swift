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

/// Errors raised while importing and compressing a custom background image.
enum BackgroundImageError: LocalizedError, Equatable {
    case invalidImageData
    case encodingFailed
    case sizeLimitExceeded

    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "无法解析所选图片，请更换其他照片重试。"
        case .encodingFailed:
            return "压缩背景图片失败，请重试。"
        case .sizeLimitExceeded:
            return "压缩后图片仍超过 1 MB 上限，请选择分辨率更低或画面更简洁的图片。"
        }
    }
}

/// State controller for the WYSIWYG free-canvas editor, undo/redo history, alignment snapping, and staged background assets.
@MainActor
@Observable
final class EditorViewModel {
    private nonisolated static let maxBackgroundPixelSize = 1290
    private nonisolated static let maxBackgroundBytes = 1 * 1024 * 1024
    private static let maxUndoDepth = 50

    var draft: KeyboardPreset
    var activeLayer: LayerId = .main
    var selectedKeyID: UUID?
    var magneticSnapEnabled: Bool = true
    var isPreviewDark: Bool = false
    var isLandscapePreview: Bool = false
    var isTestMode: Bool = false
    var inspectorTab: EditorInspectorTab = .key
    var errorMessage: String?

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

    init(
        preset: KeyboardPreset,
        assetURLProvider: ((UUID, String) -> URL)? = nil
    ) {
        self.draft = preset.sanitized()
        self.existingAssetURLProvider = assetURLProvider
        self.stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-editor-assets-\(UUID().uuidString)", isDirectory: true)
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
        if let selectedKeyID,
           !(draft.layers[layer]?.keys.contains(where: { $0.id == selectedKeyID }) ?? false) {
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
        selectedKeyID = hit?.id
        alignmentGuides = []
        if let hit {
            recomputeOverlaps(for: hit)
        } else {
            overlappingKeyIDs = []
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
        keys.remove(at: keyIndex)
        draft.layers[activeLayer]?.keys = keys
        selectedKeyID = nil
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

    // MARK: - Background Images & Assets

    func setBackgroundImage(_ imageData: Data, forLight: Bool) async throws {
        let compressedJPEG = try await Task.detached(priority: .userInitiated) {
            try Self.downsampleAndEncodeJPEG(from: imageData)
        }.value
        let side = forLight ? "light" : "dark"
        let assetName = "bg_\(side)_\(UUID().uuidString.prefix(8).lowercased()).jpg"

        let fm = FileManager.default
        try fm.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        let stagedURL = stagingDirectory.appendingPathComponent(assetName, isDirectory: false)
        try compressedJPEG.write(to: stagedURL, options: .atomic)
        pendingAssets[assetName] = compressedJPEG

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

    /// Returns only unsaved staged image bytes still referenced by the current draft.
    func assetsToPersist() -> [String: Data] {
        var referenced = Set<String>()
        for palette in [draft.skin.light, draft.skin.dark] {
            if case let .image(assetName, _, _, _) = palette.background {
                referenced.insert(assetName)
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
        if let selectedKey {
            recomputeOverlaps(for: selectedKey)
        } else {
            selectedKeyID = nil
            overlappingKeyIDs = []
        }
    }

    private nonisolated static func downsampleAndEncodeJPEG(from imageData: Data) throws -> Data {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(imageData as CFData, sourceOptions as CFDictionary) else {
            throw BackgroundImageError.invalidImageData
        }

        let maxSizes = [maxBackgroundPixelSize, 960, 720]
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
                if output.length <= maxBackgroundBytes {
                    return output as Data
                }
            }
        }

        throw encodedAny ? BackgroundImageError.sizeLimitExceeded : BackgroundImageError.encodingFailed
    }
}
