#if canImport(UIKit)
import CoreGraphics
import Foundation
import InputEngine
import KeyboardCore
import KeyboardRendererCore
import UIKit

private extension UIFont {
    static func freeKeyFont(family: KeyFontFamily, size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        let design: UIFontDescriptor.SystemDesign
        switch family {
        case .system: design = .default
        case .rounded: design = .rounded
        case .serif: design = .serif
        case .monospaced: design = .monospaced
        }
        guard let descriptor = base.fontDescriptor.withDesign(design) else {
            return base
        }
        return UIFont(descriptor: descriptor, size: size)
    }
}

private final class LongPressTimerBag: @unchecked Sendable {
    var timers: [ObjectIdentifier: Timer] = [:]

    func set(_ timer: Timer, for id: ObjectIdentifier) {
        timers[id]?.invalidate()
        timers[id] = timer
    }

    func invalidate(for id: ObjectIdentifier) {
        timers.removeValue(forKey: id)?.invalidate()
    }

    func invalidateAll() {
        for timer in timers.values {
            timer.invalidate()
        }
        timers.removeAll()
    }

    deinit {
        invalidateAll()
    }
}

private final class KeyCapLayerNode {
    let container = CALayer()
    let surfaceLayer = CALayer()
    let textureLayer = CALayer()
    let sheenLayer = CAGradientLayer()
    let symbolLayer = CALayer()
    let mainLabel = CATextLayer()
    let swipeUpLabel = CATextLayer()
    let swipeDownLabel = CATextLayer()
    let swipeLeftLabel = CATextLayer()
    let swipeRightLabel = CATextLayer()
    var wasPressed: Bool = false

    init() {
        container.masksToBounds = false

        surfaceLayer.masksToBounds = true
        container.addSublayer(surfaceLayer)

        textureLayer.contentsGravity = .resizeAspectFill
        textureLayer.isHidden = true
        surfaceLayer.addSublayer(textureLayer)

        sheenLayer.isHidden = true
        sheenLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        sheenLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        surfaceLayer.addSublayer(sheenLayer)

        symbolLayer.contentsGravity = .resizeAspect
        symbolLayer.isHidden = true
        surfaceLayer.addSublayer(symbolLayer)

        mainLabel.alignmentMode = .center
        mainLabel.truncationMode = .end
        mainLabel.isWrapped = false
        surfaceLayer.addSublayer(mainLabel)

        swipeUpLabel.alignmentMode = .right
        swipeUpLabel.truncationMode = .end
        surfaceLayer.addSublayer(swipeUpLabel)

        swipeDownLabel.alignmentMode = .right
        swipeDownLabel.truncationMode = .end
        surfaceLayer.addSublayer(swipeDownLabel)

        swipeLeftLabel.alignmentMode = .left
        swipeLeftLabel.truncationMode = .end
        surfaceLayer.addSublayer(swipeLeftLabel)

        swipeRightLabel.alignmentMode = .left
        swipeRightLabel.truncationMode = .end
        surfaceLayer.addSublayer(swipeRightLabel)
    }
}

private final class KeyPreviewPopupView: UIView {
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        isUserInteractionEnabled = false
        layer.cornerRadius = 8
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 2)

        label.font = .systemFont(ofSize: 24, weight: .regular)
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show(text: String, above keyRect: CGRect, in containerBounds: CGRect, backgroundColor: UIColor, textColor: UIColor) {
        self.backgroundColor = backgroundColor
        label.textColor = textColor
        label.text = text

        let width = max(44, keyRect.width + 12)
        let height: CGFloat = 46
        var x = keyRect.midX - width * 0.5
        x = min(max(2, x), max(2, containerBounds.width - width - 2))
        let y = max(2, keyRect.minY - height - 6)

        frame = CGRect(x: x, y: y, width: width, height: height)
        label.frame = bounds
        isHidden = false
    }

    func hide() {
        isHidden = true
    }
}

/// Shared UIKit free-canvas keyboard renderer used by both `FreeKeyExtension` (`.interactive`)
/// and `FreeKeyApp`'s SwiftUI canvas editor (`.editorPreview`).
public final class FreeCanvasKeyboardView: UIView {
    public enum RenderMode: Equatable, Sendable {
        case interactive
        case editorPreview
    }

    public var preset: KeyboardPreset {
        didSet {
            guard preset != oldValue else { return }
            cachedNeighborMap = nil
            resetTouchesAndTimers()
            syncTopBarAndOverlay()
            syncBackground(force: true)
            setNeedsLayout()
        }
    }

    public var activeLayer: LayerId {
        didSet {
            guard activeLayer != oldValue else { return }
            cachedNeighborMap = nil
            resetTouchesAndTimers()
            syncTopBarAndOverlay()
            setNeedsLayout()
        }
    }

    public var isDarkAppearance: Bool {
        didSet {
            guard isDarkAppearance != oldValue else { return }
            syncTopBarAndOverlay()
            syncBackground(force: true)
            if !floatingDragBarView.isHidden {
                layoutFloatingDragBarContents()
            }
            updateKeyLayers()
        }
    }

    public var needsInputModeSwitchKey: Bool {
        didSet {
            guard needsInputModeSwitchKey != oldValue else { return }
            cachedNeighborMap = nil
            syncTopBarAndOverlay()
            setNeedsLayout()
        }
    }

    public var isShifted: Bool = false {
        didSet {
            guard isShifted != oldValue else { return }
            updateKeyLayers()
        }
    }

    public var isCapsLocked: Bool = false {
        didSet {
            guard isCapsLocked != oldValue else { return }
            updateKeyLayers()
        }
    }

    public var isChineseActive: Bool = true {
        didSet {
            guard isChineseActive != oldValue else { return }
            updateKeyLayers()
        }
    }

    public var isTraditionalChinese: Bool = false {
        didSet {
            guard isTraditionalChinese != oldValue else { return }
            topBarView.isTraditionalChinese = isTraditionalChinese
        }
    }

    public var unicodeFontStyle: UnicodeFontStyle = .normal {
        didSet {
            guard unicodeFontStyle != oldValue else { return }
            topBarView.unicodeFontStyle = unicodeFontStyle
        }
    }

    public var oneHandedMode: OneHandedMode = .off {
        didSet {
            guard oneHandedMode != oldValue else { return }
            resetTouchesAndTimers()
            setNeedsLayout()
        }
    }

    public var floatingState: FloatingKeyboardState = FloatingKeyboardState() {
        didSet {
            let sanitized = floatingState.sanitized()
            if sanitized != floatingState {
                floatingState = sanitized
                return
            }
            guard floatingState != oldValue else { return }
            resetTouchesAndTimers()
            setNeedsLayout()
        }
    }

    public var snippets: [SnippetItem] = [] {
        didSet {
            if !snippetOverlay.isHidden {
                snippetOverlay.configure(snippets: snippets, isDarkAppearance: isDarkAppearance)
            }
        }
    }

    public var clipboardEntries: [ClipboardEntry] = [] {
        didSet {
            if !clipboardOverlay.isHidden {
                clipboardOverlay.configure(entries: clipboardEntries, isDarkAppearance: isDarkAppearance)
            }
        }
    }

    public var recentEmojis: [String] = [] {
        didSet {
            if !emojiOverlay.isHidden {
                emojiOverlay.configure(recentItems: recentEmojis, isDarkAppearance: isDarkAppearance)
            }
        }
    }

    public var renderMode: RenderMode {
        didSet {
            applyRenderMode()
        }
    }

    public var assetResolver: (String) -> URL? {
        didSet {
            syncBackground(force: true)
            updateKeyLayers()
        }
    }

    public var availablePresets: [PresetSummary] {
        didSet {
            if !presetSwitcherOverlay.isHidden {
                presetSwitcherOverlay.configure(
                    presets: availablePresets,
                    activePresetID: preset.id,
                    isDarkAppearance: isDarkAppearance
                )
            }
        }
    }

    public var onKeyAction: ((KeyAction) -> Void)?
    public var onKeyActionWithAlternatives: ((KeyAction, [String]) -> Void)?
    public var onSelectCandidate: ((Int) -> Void)? {
        didSet { topBarView.onSelectCandidate = onSelectCandidate }
    }
    public var onSelectCandidateCharacter: ((Int, Bool) -> Void)? {
        didSet { topBarView.onSelectCandidateCharacter = onSelectCandidateCharacter }
    }
    public var onDeleteCandidate: ((Int) -> Void)? {
        didSet { topBarView.onDeleteCandidate = onDeleteCandidate }
    }
    public var onRequestMoreCandidates: (() -> Void)? {
        didSet { topBarView.onRequestMoreCandidates = onRequestMoreCandidates }
    }
    public var onSelectPreset: ((UUID) -> Void)?
    public var onCursorMove: ((Int) -> Void)?
    public var onMoveCursorVertical: ((Int) -> Void)?
    public var onTouchSample: ((UUID, Double, Double) -> Void)?
    public var onChangeOneHandedMode: ((OneHandedMode) -> Void)?
    public var onChangeFloatingState: ((FloatingKeyboardState) -> Void)?
    public var onCaptureClipboard: (() -> Void)?
    public var onToggleClipboardPin: ((UUID) -> Void)?
    public var onDeleteClipboardEntry: ((UUID) -> Void)?
    public var onClearUnpinnedClipboard: (() -> Void)?
    public var onSelectClipboardEntry: ((ClipboardEntry) -> Void)?
    public var onSelectEmoji: ((String) -> Void)?
    public var onBackspaceSwipeDeleteWord: (() -> Void)?
    public var onBackspaceSwipeUndo: (() -> Void)?

    public let topBarView = KeyboardTopBarView()
    public let oneHandedSideRail = OneHandedSideRailView()
    public let presetSwitcherOverlay = PresetSwitcherOverlayView()
    public let snippetOverlay = SnippetOverlayView()
    public let clipboardOverlay = ClipboardOverlayView()
    public let emojiOverlay = EmojiOverlayView()
    public let trackpadOverlay = TrackpadOverlayView()
    public let textEditOverlay = TextEditOverlayView()
    public let translationOverlay = TranslationOverlayView()
    public let aiAssistOverlay = AIAssistOverlayView()
    public let longPressCandidatePopup = LongPressCandidatePopupView()

    /// Canvas bounds beneath the fixed top bar, in this view's coordinate space.
    public private(set) var keyAreaFrame: CGRect = .zero
    public private(set) var effectiveOneHandedMode: OneHandedMode = .off
    public private(set) var isFloatingActive: Bool = false

    private let backgroundSolidLayer = CALayer()
    private let backgroundGradientLayer = CAGradientLayer()
    private let backgroundImageView = UIImageView()
    private let backgroundDimView = UIView()
    private let backdropBlurView = UIVisualEffectView(effect: nil)
    private let canvasContainerView = UIView()
    private let keyPreviewPopup = KeyPreviewPopupView()
    private let floatingDragBarView = UIView()
    private let floatingGripLabel = UILabel()
    private let floatingResizeButton = UIButton(type: .system)
    private let floatingFullWidthButton = UIButton(type: .system)
    private var floatingDragStartNormalizedX: Double = 0.5

    private let touchTracker = MultiTouchKeyTracker()
    private let timerBag = LongPressTimerBag()
    private let symbolImageCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 64
        return c
    }()
    private var cachedNeighborMap: KeyNeighborMap?
    private var pendingAlternativeLetters: [String] = []
    private var keyNodes: [KeyCapLayerNode] = []
    private var lastBackgroundKey: String = ""
    private var currentPreviewKeyID: UUID?
    private var currentPreviewLabel: String?
    private var activeLongPressCandidateKeyID: UUID?
    private var activeLongPressCandidates: [String] = []
    private var activeLongPressSelectedIndex: Int?

    public init(
        preset: KeyboardPreset,
        activeLayer: LayerId = .main,
        isDarkAppearance: Bool = false,
        needsInputModeSwitchKey: Bool = false,
        renderMode: RenderMode = .interactive,
        assetResolver: @escaping (String) -> URL? = { _ in nil },
        availablePresets: [PresetSummary] = [],
        onKeyAction: ((KeyAction) -> Void)? = nil,
        onSelectCandidate: ((Int) -> Void)? = nil,
        onRequestMoreCandidates: (() -> Void)? = nil,
        onSelectPreset: ((UUID) -> Void)? = nil,
        onCursorMove: ((Int) -> Void)? = nil
    ) {
        self.preset = preset
        self.activeLayer = activeLayer
        self.isDarkAppearance = isDarkAppearance
        self.needsInputModeSwitchKey = needsInputModeSwitchKey
        self.renderMode = renderMode
        self.assetResolver = assetResolver
        self.availablePresets = availablePresets
        self.onKeyAction = onKeyAction
        self.onSelectCandidate = onSelectCandidate
        self.onRequestMoreCandidates = onRequestMoreCandidates
        self.onSelectPreset = onSelectPreset
        self.onCursorMove = onCursorMove
        super.init(frame: .zero)
        setupSubviews()
        applyRenderMode()
        syncTopBarAndOverlay()
        syncBackground(force: true)
    }

    required init?(coder: NSCoder) {
        nil
    }

    public func updateComposition(
        preedit: String,
        candidates: [CandidateItem],
        isChineseActive: Bool,
        hasMoreCandidates: Bool = false
    ) {
        self.isChineseActive = isChineseActive
        topBarView.updateComposition(
            preedit: preedit,
            candidates: candidates,
            isChineseActive: isChineseActive,
            hasMoreCandidates: hasMoreCandidates
        )
    }

    public func showTransientBanner(_ message: String) {
        topBarView.showTransientBanner(message)
    }

    public func setPresetSwitcherVisible(_ visible: Bool) {
        if visible {
            snippetOverlay.isHidden = true
            clipboardOverlay.isHidden = true
            emojiOverlay.isHidden = true
            trackpadOverlay.isHidden = true
            textEditOverlay.isHidden = true
            translationOverlay.isHidden = true
            aiAssistOverlay.isHidden = true
        }
        presetSwitcherOverlay.configure(
            presets: availablePresets,
            activePresetID: preset.id,
            isDarkAppearance: isDarkAppearance
        )
        presetSwitcherOverlay.isHidden = !visible
        if visible {
            bringSubviewToFront(presetSwitcherOverlay)
            resetTouchesAndTimers()
        }
        setNeedsLayout()
    }

    public func togglePresetSwitcher() {
        setPresetSwitcherVisible(presetSwitcherOverlay.isHidden)
    }

    public func presentSnippetOverlay() {
        dismissAllOverlays()
        snippetOverlay.configure(snippets: snippets, isDarkAppearance: isDarkAppearance)
        snippetOverlay.isHidden = false
        bringSubviewToFront(snippetOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentClipboardOverlay() {
        dismissAllOverlays()
        clipboardOverlay.configure(entries: clipboardEntries, isDarkAppearance: isDarkAppearance)
        clipboardOverlay.isHidden = false
        bringSubviewToFront(clipboardOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentEmojiOverlay() {
        dismissAllOverlays()
        emojiOverlay.configure(recentItems: recentEmojis, isDarkAppearance: isDarkAppearance)
        emojiOverlay.isHidden = false
        bringSubviewToFront(emojiOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentTrackpadOverlay() {
        dismissAllOverlays()
        trackpadOverlay.configure(isDarkAppearance: isDarkAppearance)
        trackpadOverlay.isHidden = false
        bringSubviewToFront(trackpadOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentTextEditOverlay() {
        dismissAllOverlays()
        textEditOverlay.configure(isDarkAppearance: isDarkAppearance)
        textEditOverlay.isHidden = false
        bringSubviewToFront(textEditOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentTranslationOverlay() {
        dismissAllOverlays()
        translationOverlay.applyAppearance(isDarkAppearance: isDarkAppearance)
        translationOverlay.isHidden = false
        bringSubviewToFront(translationOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentAIAssistOverlay() {
        dismissAllOverlays()
        aiAssistOverlay.applyAppearance(isDarkAppearance: isDarkAppearance)
        aiAssistOverlay.isHidden = false
        bringSubviewToFront(aiAssistOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func dismissAllOverlays() {
        presetSwitcherOverlay.isHidden = true
        snippetOverlay.isHidden = true
        clipboardOverlay.isHidden = true
        emojiOverlay.isHidden = true
        trackpadOverlay.isHidden = true
        textEditOverlay.isHidden = true
        translationOverlay.isHidden = true
        aiAssistOverlay.isHidden = true
    }

    public func handleMemoryWarning() {
        BackgroundImageCache.purgeIfInitialized()
        KeySoundPlayer.disposeIfInitialized()
        symbolImageCache.removeAllObjects()
    }

    /// Test helper & programmatic tap simulation for touch-offset heatmap emission.
    public func simulateCleanPrimaryTap(at canvasPoint: CGPoint) {
        guard renderMode == .interactive, !hasVisibleOverlay else { return }
        let keys = activeLayerKeys
        let canvasSize = canvasContainerView.bounds.size
        let syntheticID = UUID()
        let beginEvents = touchTracker.touchBegan(
            id: syntheticID,
            at: canvasPoint,
            in: canvasSize,
            keys: keys,
            snapGapRadius: preset.canvas.snapGapRadius
        )
        handleTouchEvents(beginEvents)
        emitHeatmapSampleIfNeeded(for: syntheticID, endPoint: canvasPoint)
        let endEvents = touchTracker.touchEnded(id: syntheticID, at: canvasPoint)
        handleTouchEvents(endEvents)
        updateKeyLayers()
    }

    public override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            resetTouchesAndTimers()
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let topHeight = min(CGFloat(preset.canvas.topBarHeight), max(0, bounds.height))
        let floatingRequest = (renderMode == .interactive) ? floatingState : FloatingKeyboardState()
        let floatingLayout = FloatingLayoutCalculator.layout(
            bounds: bounds,
            topBarHeight: topHeight,
            state: floatingRequest
        )
        isFloatingActive = floatingLayout.isFloatingActive

        let containerFrame: CGRect
        if floatingLayout.isFloatingActive, let dragBarFrame = floatingLayout.dragBarFrame {
            containerFrame = floatingLayout.containerFrame
            floatingDragBarView.isHidden = false
            floatingDragBarView.frame = dragBarFrame
            layoutFloatingDragBarContents()
            topBarView.frame = floatingLayout.topBarFrame
            effectiveOneHandedMode = .off
            oneHandedSideRail.isHidden = true
            keyAreaFrame = floatingLayout.keyAreaFrame
        } else {
            containerFrame = bounds
            floatingDragBarView.isHidden = true
            topBarView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: topHeight)

            let requestedMode: OneHandedMode = (renderMode == .interactive) ? oneHandedMode : .off
            let layout = OneHandedLayoutCalculator.layout(
                bounds: bounds,
                topBarHeight: topHeight,
                requestedMode: requestedMode
            )
            effectiveOneHandedMode = layout.effectiveMode
            keyAreaFrame = layout.keyAreaFrame

            if let railFrame = layout.sideRailFrame {
                oneHandedSideRail.isHidden = false
                oneHandedSideRail.frame = railFrame
                oneHandedSideRail.configure(mode: layout.effectiveMode, isDarkAppearance: isDarkAppearance)
            } else {
                oneHandedSideRail.isHidden = true
            }
        }

        let overlayY = topBarView.frame.maxY
        let overlayFrame = CGRect(
            x: containerFrame.minX,
            y: overlayY,
            width: containerFrame.width,
            height: max(0, containerFrame.maxY - overlayY)
        )
        let cornerRadius: CGFloat = floatingLayout.isFloatingActive ? 12 : 0
        backgroundSolidLayer.frame = containerFrame
        backgroundSolidLayer.cornerRadius = cornerRadius
        backgroundGradientLayer.frame = containerFrame
        backgroundGradientLayer.cornerRadius = cornerRadius
        backgroundImageView.frame = containerFrame
        backgroundImageView.layer.cornerRadius = cornerRadius
        backgroundDimView.frame = containerFrame
        backgroundDimView.layer.cornerRadius = cornerRadius
        backdropBlurView.frame = containerFrame
        backdropBlurView.layer.cornerRadius = cornerRadius
        backdropBlurView.clipsToBounds = floatingLayout.isFloatingActive
        canvasContainerView.frame = keyAreaFrame
        presetSwitcherOverlay.frame = overlayFrame
        snippetOverlay.frame = overlayFrame
        clipboardOverlay.frame = overlayFrame
        emojiOverlay.frame = overlayFrame
        trackpadOverlay.frame = overlayFrame
        textEditOverlay.frame = overlayFrame
        translationOverlay.frame = overlayFrame
        aiAssistOverlay.frame = overlayFrame

        syncBackground(force: false)
        updateKeyLayers()
    }

    private var hasVisibleOverlay: Bool {
        !presetSwitcherOverlay.isHidden
            || !snippetOverlay.isHidden
            || !clipboardOverlay.isHidden
            || !emojiOverlay.isHidden
            || !trackpadOverlay.isHidden
            || !textEditOverlay.isHidden
            || !translationOverlay.isHidden
            || !aiAssistOverlay.isHidden
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard renderMode == .interactive, !hasVisibleOverlay else { return }

        let keys = activeLayerKeys
        let canvasSize = canvasContainerView.bounds.size
        for touch in touches {
            let pointInSelf = touch.location(in: self)
            guard !topBarView.frame.contains(pointInSelf) else { continue }
            if !floatingDragBarView.isHidden && floatingDragBarView.frame.contains(pointInSelf) { continue }
            if !oneHandedSideRail.isHidden && oneHandedSideRail.frame.contains(pointInSelf) { continue }
            let point = touch.location(in: canvasContainerView)
            let touchID = ObjectIdentifier(touch)
            let events = touchTracker.touchBegan(
                id: touchID,
                at: point,
                in: canvasSize,
                keys: keys,
                snapGapRadius: preset.canvas.snapGapRadius
            )
            handleTouchEvents(events)
            scheduleLongPressIfNeeded(for: touchID)
        }
        updateKeyLayers()
    }

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard renderMode == .interactive, !hasVisibleOverlay else { return }

        for touch in touches {
            let point = touch.location(in: canvasContainerView)
            let events = touchTracker.touchMoved(id: ObjectIdentifier(touch), to: point)
            handleTouchEvents(events)
        }
        updateKeyLayers()
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard renderMode == .interactive else { return }

        for touch in touches {
            let touchID = ObjectIdentifier(touch)
            timerBag.invalidate(for: touchID)
            let point = touch.location(in: canvasContainerView)
            emitHeatmapSampleIfNeeded(for: touchID, endPoint: point)
            pendingAlternativeLetters = computeDirectionalNeighborsIfNeeded(for: touchID, endPoint: point)
            let events = touchTracker.touchEnded(id: touchID, at: point)
            handleTouchEvents(events)
            pendingAlternativeLetters = []
        }
        updateKeyLayers()
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard renderMode == .interactive else { return }

        for touch in touches {
            let touchID = ObjectIdentifier(touch)
            timerBag.invalidate(for: touchID)
            let events = touchTracker.touchCancelled(id: touchID)
            handleTouchEvents(events)
        }
        updateKeyLayers()
    }

    private func emitHeatmapSampleIfNeeded(for touchID: AnyHashable, endPoint: CGPoint) {
        guard preset.canvas.touchHeatmapEnabled,
              let handler = onTouchSample,
              touchTracker.isCleanPrimaryTap(id: touchID, at: endPoint),
              let key = touchTracker.key(for: touchID) else {
            return
        }
        let canvasSize = canvasContainerView.bounds.size
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }
        let keyRect = CGRect(
            x: CGFloat(key.frame.x) * canvasSize.width,
            y: CGFloat(key.frame.y) * canvasSize.height,
            width: CGFloat(key.frame.width) * canvasSize.width,
            height: CGFloat(key.frame.height) * canvasSize.height
        )
        guard keyRect.width > 1, keyRect.height > 1 else { return }
        let dx = Double((endPoint.x - keyRect.midX) / keyRect.width)
        let dy = Double((endPoint.y - keyRect.midY) / keyRect.height)
        guard dx.isFinite, dy.isFinite else { return }
        handler(key.id, dx, dy)
    }

    private var activePalette: ThemePalette {
        isDarkAppearance ? preset.skin.dark : preset.skin.light
    }

    private var rawActiveLayerKeys: [CanvasKeySpec] {
        preset.layers[activeLayer]?.keys ?? preset.layers[.main]?.keys ?? []
    }

    private var activeLayerKeys: [CanvasKeySpec] {
        let raw = rawActiveLayerKeys
        // Keep the original globe key intact in editor preview so users can inspect/reposition it.
        guard renderMode == .interactive else { return raw }
        return EffectiveKeyMapper.effectiveKeys(
            for: raw,
            layer: activeLayer,
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            autoHideRedundantGlobe: preset.canvas.autoHideRedundantGlobe,
            isChineseActive: isChineseActive
        )
    }

    private func setupSubviews() {
        isMultipleTouchEnabled = true
        clipsToBounds = true

        layer.addSublayer(backgroundSolidLayer)
        layer.addSublayer(backgroundGradientLayer)

        backgroundImageView.contentMode = .scaleAspectFill
        backgroundImageView.clipsToBounds = true
        addSubview(backgroundImageView)

        backgroundDimView.isUserInteractionEnabled = false
        addSubview(backgroundDimView)

        backdropBlurView.isUserInteractionEnabled = false
        backdropBlurView.isHidden = true
        addSubview(backdropBlurView)

        canvasContainerView.isUserInteractionEnabled = false
        canvasContainerView.clipsToBounds = false
        addSubview(canvasContainerView)

        topBarView.onAction = { [weak self] action in
            self?.emitKeyAction(action)
        }
        topBarView.onSelectCandidate = onSelectCandidate
        topBarView.onSelectCandidateCharacter = onSelectCandidateCharacter
        topBarView.onDeleteCandidate = onDeleteCandidate
        topBarView.onRequestMoreCandidates = onRequestMoreCandidates
        addSubview(topBarView)

        oneHandedSideRail.onExpand = { [weak self] in
            self?.onChangeOneHandedMode?(.off)
        }
        oneHandedSideRail.onFlipSide = { [weak self] in
            guard let self else { return }
            let flipped: OneHandedMode = (self.effectiveOneHandedMode == .right) ? .left : .right
            self.onChangeOneHandedMode?(flipped)
        }
        addSubview(oneHandedSideRail)

        addSubview(keyPreviewPopup)
        addSubview(longPressCandidatePopup)

        presetSwitcherOverlay.onSelectPreset = { [weak self] id in
            self?.onSelectPreset?(id)
        }
        presetSwitcherOverlay.onDismiss = { [weak self] in
            self?.setPresetSwitcherVisible(false)
        }
        addSubview(presetSwitcherOverlay)

        snippetOverlay.onSelectSnippet = { [weak self] snippet in
            self?.emitKeyAction(.insertText(snippet.content))
        }
        snippetOverlay.onDismiss = { [weak self] in
            self?.snippetOverlay.isHidden = true
        }
        addSubview(snippetOverlay)

        clipboardOverlay.onSelectEntry = { [weak self] entry in
            if let handler = self?.onSelectClipboardEntry {
                handler(entry)
            } else {
                self?.emitKeyAction(.insertText(entry.text))
            }
        }
        clipboardOverlay.onCaptureClipboard = { [weak self] in
            self?.onCaptureClipboard?()
        }
        clipboardOverlay.onTogglePin = { [weak self] id in
            self?.onToggleClipboardPin?(id)
        }
        clipboardOverlay.onDeleteEntry = { [weak self] id in
            self?.onDeleteClipboardEntry?(id)
        }
        clipboardOverlay.onClearUnpinned = { [weak self] in
            self?.onClearUnpinnedClipboard?()
        }
        clipboardOverlay.onDismiss = { [weak self] in
            self?.clipboardOverlay.isHidden = true
        }
        addSubview(clipboardOverlay)

        emojiOverlay.onSelectItem = { [weak self] item in
            self?.onSelectEmoji?(item)
            self?.emitKeyAction(.insertText(item))
        }
        emojiOverlay.onDismiss = { [weak self] in
            self?.emojiOverlay.isHidden = true
        }
        addSubview(emojiOverlay)

        trackpadOverlay.onMoveHorizontal = { [weak self] delta in
            self?.onCursorMove?(delta)
        }
        trackpadOverlay.onMoveVertical = { [weak self] steps in
            self?.onMoveCursorVertical?(steps)
        }
        trackpadOverlay.onDismiss = { [weak self] in
            self?.trackpadOverlay.isHidden = true
        }
        addSubview(trackpadOverlay)

        textEditOverlay.onDismiss = { [weak self] in
            self?.textEditOverlay.isHidden = true
        }
        addSubview(textEditOverlay)

        translationOverlay.onDismiss = { [weak self] in
            self?.translationOverlay.isHidden = true
        }
        addSubview(translationOverlay)

        aiAssistOverlay.onDismiss = { [weak self] in
            self?.aiAssistOverlay.isHidden = true
        }
        addSubview(aiAssistOverlay)

        setupFloatingDragBar()
    }

    private func setupFloatingDragBar() {
        floatingDragBarView.isHidden = true
        floatingDragBarView.layer.cornerRadius = 8
        floatingDragBarView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        addSubview(floatingDragBarView)

        floatingGripLabel.text = "≡ 拖动悬浮键盘"
        floatingGripLabel.font = .systemFont(ofSize: 11, weight: .medium)
        floatingGripLabel.textAlignment = .center
        floatingDragBarView.addSubview(floatingGripLabel)

        floatingResizeButton.setTitle("缩放", for: .normal)
        floatingResizeButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        floatingResizeButton.addTarget(self, action: #selector(handleFloatingResizeTap), for: .touchUpInside)
        floatingDragBarView.addSubview(floatingResizeButton)

        floatingFullWidthButton.setTitle("恢复全宽", for: .normal)
        floatingFullWidthButton.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        floatingFullWidthButton.addTarget(self, action: #selector(handleFloatingFullWidthTap), for: .touchUpInside)
        floatingDragBarView.addSubview(floatingFullWidthButton)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleFloatingDragPan(_:)))
        pan.maximumNumberOfTouches = 1
        floatingDragBarView.addGestureRecognizer(pan)
    }

    private func layoutFloatingDragBarContents() {
        let w = floatingDragBarView.bounds.width
        let h = floatingDragBarView.bounds.height
        floatingDragBarView.backgroundColor = isDarkAppearance
            ? UIColor(white: 0.16, alpha: 0.95)
            : UIColor(white: 0.88, alpha: 0.95)
        floatingGripLabel.textColor = isDarkAppearance ? UIColor(white: 0.78, alpha: 1) : .secondaryLabel
        floatingResizeButton.frame = CGRect(x: 6, y: 0, width: 42, height: h)
        floatingFullWidthButton.frame = CGRect(x: max(50, w - 64), y: 0, width: 58, height: h)
        floatingGripLabel.frame = CGRect(x: 50, y: 0, width: max(0, w - 116), height: h)
    }

    @objc private func handleFloatingResizeTap() {
        let next = floatingState.steppedWidth()
        floatingState = next
        onChangeFloatingState?(next)
    }

    @objc private func handleFloatingFullWidthTap() {
        var next = floatingState
        next.isEnabled = false
        floatingState = next
        onChangeFloatingState?(next)
    }

    @objc private func handleFloatingDragPan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            floatingDragStartNormalizedX = floatingState.normalizedOriginX
        case .changed:
            let translation = recognizer.translation(in: self)
            let nextX = FloatingLayoutCalculator.updatedNormalizedOriginX(
                currentNormalizedX: floatingDragStartNormalizedX,
                dragDeltaX: translation.x,
                boundsWidth: bounds.width,
                widthFraction: floatingState.widthFraction
            )
            if abs(nextX - floatingState.normalizedOriginX) > 0.002 {
                var next = floatingState
                next.normalizedOriginX = nextX
                floatingState = next
            }
        case .ended, .cancelled:
            onChangeFloatingState?(floatingState)
        default:
            break
        }
    }

    private func computeDirectionalNeighborsIfNeeded(for touchID: AnyHashable, endPoint: CGPoint) -> [String] {
        guard preset.canvas.geometricErrorCorrectionEnabled,
              touchTracker.isCleanPrimaryTap(id: touchID, at: endPoint),
              let key = touchTracker.key(for: touchID),
              case let .character(raw) = key.primaryAction,
              raw.count == 1 else {
            return []
        }
        let canvasSize = canvasContainerView.bounds.size
        guard canvasSize.width > 0, canvasSize.height > 0 else { return [] }
        let keyRect = CGRect(
            x: CGFloat(key.frame.x) * canvasSize.width,
            y: CGFloat(key.frame.y) * canvasSize.height,
            width: CGFloat(key.frame.width) * canvasSize.width,
            height: CGFloat(key.frame.height) * canvasSize.height
        )
        guard keyRect.width > 1, keyRect.height > 1 else { return [] }
        let dx = Double((endPoint.x - keyRect.midX) / keyRect.width)
        let dy = Double((endPoint.y - keyRect.midY) / keyRect.height)
        let neighborMap = cachedNeighborMap ?? KeyNeighborMap(keys: activeLayerKeys)
        cachedNeighborMap = neighborMap
        return neighborMap.directionalNeighbors(for: raw, offsetRatioX: dx, offsetRatioY: dy)
    }

    private func applyRenderMode() {
        let interactive = (renderMode == .interactive)
        isUserInteractionEnabled = interactive
        isMultipleTouchEnabled = interactive
        if !interactive {
            resetTouchesAndTimers()
            dismissAllOverlays()
        }
    }

    private func syncTopBarAndOverlay() {
        topBarView.configure(
            topBarHeight: CGFloat(preset.canvas.topBarHeight),
            toolbarItems: preset.canvas.toolbarItems,
            style: activePalette.candidateBarStyle,
            needsInputModeSwitchKey: needsInputModeSwitchKey,
            layerKeys: activeLayerKeys
        )
        presetSwitcherOverlay.configure(
            presets: availablePresets,
            activePresetID: preset.id,
            isDarkAppearance: isDarkAppearance
        )
        snippetOverlay.configure(snippets: snippets, isDarkAppearance: isDarkAppearance)
        clipboardOverlay.configure(entries: clipboardEntries, isDarkAppearance: isDarkAppearance)
        emojiOverlay.configure(recentItems: recentEmojis, isDarkAppearance: isDarkAppearance)
        trackpadOverlay.configure(isDarkAppearance: isDarkAppearance)
        textEditOverlay.configure(isDarkAppearance: isDarkAppearance)
        translationOverlay.applyAppearance(isDarkAppearance: isDarkAppearance)
        aiAssistOverlay.applyAppearance(isDarkAppearance: isDarkAppearance)
    }

    private func syncBackground(force: Bool) {
        let palette = activePalette
        let targetSize = bounds.size
        let scale = window?.screen.scale ?? (traitCollection.displayScale > 0 ? traitCollection.displayScale : 3.0)

        let desiredBlurStyle: UIBlurEffect.Style? = palette.backdropGlassEnabled
            ? (isDarkAppearance ? .systemThinMaterialDark : .systemThinMaterialLight)
            : nil
        if let desiredBlurStyle {
            if backdropBlurView.isHidden || (backdropBlurView.effect == nil) || force {
                backdropBlurView.effect = UIBlurEffect(style: desiredBlurStyle)
            }
            backdropBlurView.isHidden = false
        } else {
            backdropBlurView.effect = nil
            backdropBlurView.isHidden = true
        }

        backgroundColor = .clear

        switch palette.background {
        case let .solid(hex):
            let key = "solid|\(hex)|\(palette.backdropGlassEnabled)"
            guard force || key != lastBackgroundKey else { return }
            lastBackgroundKey = key
            let fillColor = palette.backdropGlassEnabled
                ? UIColor(freeKeyHex: hex).withAlphaComponent(0.35)
                : UIColor(freeKeyHex: hex)
            backgroundSolidLayer.isHidden = false
            backgroundSolidLayer.backgroundColor = fillColor.cgColor
            backgroundGradientLayer.isHidden = true
            backgroundImageView.isHidden = true
            backgroundImageView.image = nil
            backgroundDimView.isHidden = true

        case let .linearGradient(startHex, endHex, angle):
            let key = "grad|\(startHex)|\(endHex)|\(angle)|\(palette.backdropGlassEnabled)"
            guard force || key != lastBackgroundKey else { return }
            lastBackgroundKey = key
            backgroundSolidLayer.isHidden = true
            backgroundGradientLayer.isHidden = false
            backgroundGradientLayer.colors = [
                UIColor(freeKeyHex: startHex).cgColor,
                UIColor(freeKeyHex: endHex).cgColor,
            ]
            let radians = angle * .pi / 180.0
            let dx = sin(radians) * 0.5
            let dy = -cos(radians) * 0.5
            backgroundGradientLayer.startPoint = CGPoint(x: 0.5 - dx, y: 0.5 - dy)
            backgroundGradientLayer.endPoint = CGPoint(x: 0.5 + dx, y: 0.5 + dy)
            backgroundImageView.isHidden = true
            backgroundImageView.image = nil
            backgroundDimView.isHidden = true

        case let .image(assetName, contentMode, blurRadius, dimOpacity):
            guard targetSize.width > 0, targetSize.height > 0 else { return }
            let key = "img|\(assetName)|\(contentMode.rawValue)|\(Int(targetSize.width))x\(Int(targetSize.height))@\(scale)|\(blurRadius)|\(dimOpacity)|\(palette.backdropGlassEnabled)"
            guard force || key != lastBackgroundKey else { return }
            lastBackgroundKey = key

            backgroundSolidLayer.isHidden = false
            backgroundSolidLayer.backgroundColor = UIColor(freeKeyHex: palette.candidateBarStyle.backgroundColor).cgColor
            backgroundGradientLayer.isHidden = true
            backgroundImageView.contentMode = (contentMode == .fit) ? .scaleAspectFit : .scaleAspectFill
            if let url = assetResolver(assetName),
               let image = BackgroundImageCache.shared.loadBackground(
                   assetURL: url,
                   targetSize: targetSize,
                   scale: scale,
                   blurRadius: blurRadius
               ) {
                backgroundImageView.image = image
                backgroundImageView.isHidden = false
                backgroundDimView.isHidden = dimOpacity <= 0.001
                backgroundDimView.backgroundColor = UIColor.black.withAlphaComponent(CGFloat(dimOpacity))
            } else {
                backgroundImageView.image = nil
                backgroundImageView.isHidden = true
                backgroundDimView.isHidden = true
            }
        }
    }

    private func updateKeyLayers() {
        let keys = activeLayerKeys.sorted { $0.zIndex < $1.zIndex }
        let canvasSize = canvasContainerView.bounds.size
        guard canvasSize.width > 0, canvasSize.height > 0 else { return }

        let palette = activePalette
        let pressedIDs = touchTracker.pressedKeyIDs
        let scale = window?.screen.scale ?? (traitCollection.displayScale > 0 ? traitCollection.displayScale : 3.0)
        var pressTransitions: [(node: KeyCapLayerNode, isPressed: Bool)] = []

        while keyNodes.count < keys.count {
            let node = KeyCapLayerNode()
            canvasContainerView.layer.addSublayer(node.container)
            keyNodes.append(node)
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        for index in keyNodes.indices {
            let node = keyNodes[index]
            guard index < keys.count else {
                node.container.isHidden = true
                node.wasPressed = false
                continue
            }

            let key = keys[index]
            let isSpecial = Self.isSpecialKey(key.primaryAction)
            let baseStyle = isSpecial ? palette.specialKeyStyle : palette.keyStyle
            let override = key.styleOverride
            let isShiftActive = (key.primaryAction == .shift && (isShifted || isCapsLocked))
            let isPressed = pressedIDs.contains(key.id) || isShiftActive

            let rect = CGRect(
                x: CGFloat(key.frame.x) * canvasSize.width,
                y: CGFloat(key.frame.y) * canvasSize.height,
                width: CGFloat(key.frame.width) * canvasSize.width,
                height: CGFloat(key.frame.height) * canvasSize.height
            )

            let shape = override?.keyShape ?? baseStyle.keyShape
            let surfaceBounds: CGRect
            let effectiveCornerRadius: CGFloat
            switch shape {
            case .roundedRect:
                surfaceBounds = CGRect(origin: .zero, size: rect.size)
                effectiveCornerRadius = CGFloat(override?.cornerRadius ?? baseStyle.cornerRadius)
            case .capsule:
                surfaceBounds = CGRect(origin: .zero, size: rect.size)
                effectiveCornerRadius = min(rect.width, rect.height) * 0.5
            case .circle:
                let side = min(rect.width, rect.height)
                surfaceBounds = CGRect(
                    x: (rect.width - side) * 0.5,
                    y: (rect.height - side) * 0.5,
                    width: side,
                    height: side
                )
                effectiveCornerRadius = side * 0.5
            }

            let fillHex = isPressed
                ? (override?.pressedFillColor ?? baseStyle.pressedFillColor)
                : (override?.fillColor ?? baseStyle.fillColor)
            let textHex = override?.textColor ?? baseStyle.textColor
            let subHex = override?.subLabelColor ?? baseStyle.subLabelColor
            var borderHex = override?.borderColor ?? baseStyle.borderColor
            var borderWidth = CGFloat(override?.borderWidth ?? baseStyle.borderWidth)
            let opacity = Float(override?.opacity ?? baseStyle.opacity)
            let fontSize = CGFloat(override?.fontSize ?? baseStyle.fontSize)
            let subFontSize = CGFloat(override?.subFontSize ?? baseStyle.subFontSize)

            // Status-aware accents (EN mode & active layer).
            if !isChineseActive,
               let enAccent = palette.englishAccentColor,
               (key.primaryAction == .toggleLanguage || key.primaryAction == .space) {
                borderHex = enAccent
                borderWidth = max(1.4, borderWidth)
            } else if let layerAccent = palette.layerAccentColors?[activeLayer],
                      case .switchLayer(let targetLayer) = key.primaryAction,
                      targetLayer == activeLayer {
                borderHex = layerAccent
                borderWidth = max(1.4, borderWidth)
            }

            node.container.isHidden = false
            node.container.frame = rect
            node.container.zPosition = CGFloat(key.zIndex)
            node.container.opacity = opacity

            if baseStyle.shadowEnabled {
                node.container.shadowColor = UIColor.black.cgColor
                node.container.shadowOpacity = isPressed ? 0.08 : 0.18
                node.container.shadowRadius = 0.8
                node.container.shadowOffset = CGSize(width: 0, height: 1)
                node.container.shadowPath = UIBezierPath(
                    roundedRect: surfaceBounds,
                    cornerRadius: effectiveCornerRadius
                ).cgPath
            } else {
                node.container.shadowOpacity = 0
                node.container.shadowPath = nil
            }

            let baseFillColor = UIColor(freeKeyHex: fillHex)
            node.surfaceLayer.frame = surfaceBounds
            node.surfaceLayer.cornerRadius = effectiveCornerRadius

            switch palette.keySurfaceMaterial {
            case .solid:
                node.surfaceLayer.backgroundColor = baseFillColor.cgColor
                node.sheenLayer.isHidden = true
                node.surfaceLayer.borderColor = UIColor(freeKeyHex: borderHex).cgColor
                node.surfaceLayer.borderWidth = isCapsLocked && key.primaryAction == .shift ? max(1.5, borderWidth) : borderWidth

            case .frostedGlass:
                node.surfaceLayer.backgroundColor = baseFillColor.withAlphaComponent(0.72).cgColor
                node.sheenLayer.isHidden = false
                node.sheenLayer.frame = surfaceBounds
                node.sheenLayer.locations = nil
                node.sheenLayer.colors = [
                    UIColor.white.withAlphaComponent(isDarkAppearance ? 0.18 : 0.45).cgColor,
                    UIColor.white.withAlphaComponent(0.02).cgColor,
                ]
                node.surfaceLayer.borderColor = (borderWidth > 0.01
                    ? UIColor(freeKeyHex: borderHex)
                    : UIColor.white.withAlphaComponent(isDarkAppearance ? 0.22 : 0.65)).cgColor
                node.surfaceLayer.borderWidth = isCapsLocked && key.primaryAction == .shift
                    ? max(1.8, borderWidth)
                    : max(0.8, borderWidth)

            case .liquidGlass:
                node.surfaceLayer.backgroundColor = baseFillColor.withAlphaComponent(0.58).cgColor
                node.sheenLayer.isHidden = false
                node.sheenLayer.frame = surfaceBounds
                node.sheenLayer.colors = [
                    UIColor.white.withAlphaComponent(isDarkAppearance ? 0.30 : 0.68).cgColor,
                    UIColor.white.withAlphaComponent(0.06).cgColor,
                    UIColor.white.withAlphaComponent(isDarkAppearance ? 0.14 : 0.25).cgColor,
                ]
                node.sheenLayer.locations = [0.0, 0.55, 1.0]
                node.surfaceLayer.borderColor = (borderWidth > 0.01
                    ? UIColor(freeKeyHex: borderHex)
                    : UIColor.white.withAlphaComponent(isDarkAppearance ? 0.35 : 0.85)).cgColor
                node.surfaceLayer.borderWidth = isCapsLocked && key.primaryAction == .shift
                    ? max(2.0, borderWidth)
                    : max(1.0, borderWidth)
            }

            // Keycap image texture (per-key override takes precedence over global style texture).
            let textureName = override?.textureAssetName ?? baseStyle.textureAssetName
            if let textureName,
               let textureURL = assetResolver(textureName),
               let texImage = BackgroundImageCache.shared.loadKeycapTexture(
                   assetURL: textureURL,
                   maxPixelSize: 256,
                   scale: scale
               )?.cgImage {
                node.textureLayer.isHidden = false
                node.textureLayer.frame = surfaceBounds
                node.textureLayer.contents = texImage
                node.textureLayer.opacity = isPressed ? 0.78 : 1.0
            } else {
                node.textureLayer.isHidden = true
                node.textureLayer.contents = nil
            }

            let textUIColor = UIColor(freeKeyHex: textHex, fallback: .label)
            let symbolRendered = renderSymbolIfPresent(
                key: key,
                node: node,
                surfaceBounds: surfaceBounds,
                fontSize: fontSize,
                tintColor: textUIColor,
                scale: scale
            )

            if symbolRendered {
                node.mainLabel.isHidden = true
            } else {
                node.mainLabel.isHidden = false
                let mainFont = UIFont.freeKeyFont(
                    family: palette.fontFamily,
                    size: fontSize,
                    weight: isSpecial ? .medium : .regular
                )
                let mainLineHeight = ceil(mainFont.lineHeight)
                node.mainLabel.contentsScale = scale
                node.mainLabel.font = mainFont
                node.mainLabel.fontSize = fontSize
                node.mainLabel.foregroundColor = textUIColor.cgColor
                node.mainLabel.string = displayedLabel(for: key)
                node.mainLabel.frame = CGRect(
                    x: 2,
                    y: (surfaceBounds.height - mainLineHeight) * 0.5,
                    width: max(0, surfaceBounds.width - 4),
                    height: mainLineHeight
                )
            }

            let subFont = UIFont.freeKeyFont(family: palette.fontFamily, size: subFontSize, weight: .regular)
            let subLineHeight = ceil(subFont.lineHeight)
            let subColor = UIColor(freeKeyHex: subHex, fallback: .secondaryLabel).cgColor
            let subInsetX: CGFloat = (shape == .circle) ? max(6, surfaceBounds.width * 0.16) : 4
            let subInsetY: CGFloat = (shape == .circle) ? max(4, surfaceBounds.height * 0.12) : 2
            let fullSubWidth = max(0, surfaceBounds.width - subInsetX * 2)
            let splitSubWidth = max(0, (fullSubWidth - 2) * 0.5)
            let upText = palette.showSwipeSubLabels ? key.swipeUpLabel : nil
            let downText = palette.showSwipeSubLabels ? key.swipeDownLabel : nil
            let leftText = palette.showSwipeSubLabels ? key.swipeLeftLabel : nil
            let rightText = palette.showSwipeSubLabels ? key.swipeRightLabel : nil
            let hasBothTop = !(upText ?? "").isEmpty && !(leftText ?? "").isEmpty
            let hasBothBottom = !(downText ?? "").isEmpty && !(rightText ?? "").isEmpty
            let bottomY = max(0, surfaceBounds.height - subLineHeight - subInsetY)

            configureSubLabel(
                node.swipeUpLabel,
                text: upText,
                font: subFont,
                fontSize: subFontSize,
                color: subColor,
                scale: scale,
                frame: hasBothTop
                    ? CGRect(x: subInsetX + splitSubWidth + 2, y: subInsetY, width: splitSubWidth, height: subLineHeight)
                    : CGRect(x: subInsetX, y: subInsetY, width: fullSubWidth, height: subLineHeight)
            )
            configureSubLabel(
                node.swipeDownLabel,
                text: downText,
                font: subFont,
                fontSize: subFontSize,
                color: subColor,
                scale: scale,
                frame: hasBothBottom
                    ? CGRect(x: subInsetX + splitSubWidth + 2, y: bottomY, width: splitSubWidth, height: subLineHeight)
                    : CGRect(x: subInsetX, y: bottomY, width: fullSubWidth, height: subLineHeight)
            )
            configureSubLabel(
                node.swipeLeftLabel,
                text: leftText,
                font: subFont,
                fontSize: subFontSize,
                color: subColor,
                scale: scale,
                frame: hasBothTop
                    ? CGRect(x: subInsetX, y: subInsetY, width: splitSubWidth, height: subLineHeight)
                    : CGRect(x: subInsetX, y: subInsetY, width: fullSubWidth, height: subLineHeight)
            )
            configureSubLabel(
                node.swipeRightLabel,
                text: rightText,
                font: subFont,
                fontSize: subFontSize,
                color: subColor,
                scale: scale,
                frame: hasBothBottom
                    ? CGRect(x: subInsetX, y: bottomY, width: splitSubWidth, height: subLineHeight)
                    : CGRect(x: subInsetX, y: bottomY, width: fullSubWidth, height: subLineHeight)
            )

            if node.wasPressed != isPressed {
                node.wasPressed = isPressed
                pressTransitions.append((node, isPressed))
            } else if palette.pressAnimation != .scaleBounce {
                node.container.transform = CATransform3DIdentity
            }
        }

        CATransaction.commit()

        if !pressTransitions.isEmpty && palette.pressAnimation != .none {
            applyPressAnimations(pressTransitions, style: palette.pressAnimation)
        }

        updatePreviewPopup()
        updateLongPressCandidatePopup()
    }

    private func applyPressAnimations(_ transitions: [(node: KeyCapLayerNode, isPressed: Bool)], style: KeyPressAnimation) {
        switch style {
        case .none:
            break
        case .scaleBounce:
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.09)
            for item in transitions {
                item.node.container.transform = item.isPressed
                    ? CATransform3DMakeScale(0.93, 0.93, 1.0)
                    : CATransform3DIdentity
            }
            CATransaction.commit()
        case .glowPulse:
            for item in transitions where item.isPressed {
                let anim = CABasicAnimation(keyPath: "borderWidth")
                anim.fromValue = max(2.2, item.node.surfaceLayer.borderWidth + 1.5)
                anim.toValue = item.node.surfaceLayer.borderWidth
                anim.duration = 0.16
                item.node.surfaceLayer.add(anim, forKey: "freekey.glowPulse")
            }
        }
    }

    private func configureSubLabel(
        _ layer: CATextLayer,
        text: String?,
        font: UIFont,
        fontSize: CGFloat,
        color: CGColor,
        scale: CGFloat,
        frame: CGRect
    ) {
        if let text, !text.isEmpty {
            layer.isHidden = false
            layer.contentsScale = scale
            layer.font = font
            layer.fontSize = fontSize
            layer.foregroundColor = color
            layer.string = text
            layer.frame = frame
        } else {
            layer.isHidden = true
        }
    }

    private func renderSymbolIfPresent(
        key: CanvasKeySpec,
        node: KeyCapLayerNode,
        surfaceBounds: CGRect,
        fontSize: CGFloat,
        tintColor: UIColor,
        scale: CGFloat
    ) -> Bool {
        guard let symbolName = key.symbolName, !symbolName.isEmpty else {
            node.symbolLayer.isHidden = true
            node.symbolLayer.contents = nil
            return false
        }

        let pointSize = min(max(12, fontSize), min(surfaceBounds.width, surfaceBounds.height) * 0.56)
        let cacheKey = "\(symbolName)|\(Int(pointSize.rounded()))|\(tintColor.description)|\(String(format: "%.1f", scale))" as NSString
        let image: UIImage?
        if let cached = symbolImageCache.object(forKey: cacheKey) {
            image = cached
        } else {
            let cfg = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            if let raw = UIImage(systemName: symbolName, withConfiguration: cfg) {
                let tinted = raw.withTintColor(tintColor, renderingMode: .alwaysOriginal)
                let size = CGSize(width: max(1, ceil(tinted.size.width)), height: max(1, ceil(tinted.size.height)))
                let format = UIGraphicsImageRendererFormat()
                format.scale = max(1, scale)
                format.opaque = false
                let rasterized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    tinted.draw(in: CGRect(origin: .zero, size: size))
                }
                symbolImageCache.setObject(rasterized, forKey: cacheKey)
                image = rasterized
            } else {
                image = nil
            }
        }

        guard let cgImage = image?.cgImage else {
            node.symbolLayer.isHidden = true
            node.symbolLayer.contents = nil
            return false
        }

        let iconSide = min(surfaceBounds.width, surfaceBounds.height) * 0.58
        node.symbolLayer.isHidden = false
        node.symbolLayer.contentsScale = scale
        node.symbolLayer.contents = cgImage
        node.symbolLayer.frame = CGRect(
            x: (surfaceBounds.width - iconSide) * 0.5,
            y: (surfaceBounds.height - iconSide) * 0.5,
            width: iconSide,
            height: iconSide
        )
        return true
    }

    private func updatePreviewPopup() {
        guard renderMode == .interactive,
              activeLongPressCandidateKeyID == nil,
              let keyID = currentPreviewKeyID,
              let label = currentPreviewLabel,
              !label.isEmpty,
              let key = activeLayerKeys.first(where: { $0.id == keyID }),
              !Self.isSpecialKey(key.primaryAction) else {
            keyPreviewPopup.hide()
            return
        }

        let canvasSize = canvasContainerView.bounds.size
        let keyRectInSelf = CGRect(
            x: keyAreaFrame.minX + CGFloat(key.frame.x) * canvasSize.width,
            y: keyAreaFrame.minY + CGFloat(key.frame.y) * canvasSize.height,
            width: CGFloat(key.frame.width) * canvasSize.width,
            height: CGFloat(key.frame.height) * canvasSize.height
        )
        let style = activePalette.keyStyle
        keyPreviewPopup.show(
            text: displayCased(label, for: key.primaryAction),
            above: keyRectInSelf,
            in: bounds,
            backgroundColor: UIColor(freeKeyHex: key.styleOverride?.fillColor ?? style.fillColor, fallback: .white),
            textColor: UIColor(freeKeyHex: key.styleOverride?.textColor ?? style.textColor, fallback: .label)
        )
    }

    private func updateLongPressCandidatePopup() {
        guard renderMode == .interactive,
              let keyID = activeLongPressCandidateKeyID,
              !activeLongPressCandidates.isEmpty,
              let key = activeLayerKeys.first(where: { $0.id == keyID }) else {
            longPressCandidatePopup.hide()
            return
        }

        let canvasSize = canvasContainerView.bounds.size
        let keyRectInSelf = CGRect(
            x: keyAreaFrame.minX + CGFloat(key.frame.x) * canvasSize.width,
            y: keyAreaFrame.minY + CGFloat(key.frame.y) * canvasSize.height,
            width: CGFloat(key.frame.width) * canvasSize.width,
            height: CGFloat(key.frame.height) * canvasSize.height
        )
        let style = activePalette.keyStyle
        longPressCandidatePopup.show(
            candidates: activeLongPressCandidates,
            selectedIndex: activeLongPressSelectedIndex,
            above: keyRectInSelf,
            in: bounds,
            backgroundColor: UIColor(freeKeyHex: style.fillColor, fallback: .white),
            textColor: UIColor(freeKeyHex: style.textColor, fallback: .label),
            accentColor: UIColor(freeKeyHex: activePalette.candidateBarStyle.highlightedBackgroundColor, fallback: .systemBlue)
        )
        bringSubviewToFront(longPressCandidatePopup)
    }

    private func scheduleLongPressIfNeeded(for touchID: ObjectIdentifier) {
        guard let key = touchTracker.key(for: touchID) else { return }
        if key.primaryAction == .backspace {
            let timer = Timer(timeInterval: 0.38, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let events = self.touchTracker.handleLongPressTick(id: touchID)
                    self.handleTouchEvents(events)
                    guard !events.isEmpty, self.touchTracker.key(for: touchID) != nil else { return }
                    let repeatTimer = Timer(timeInterval: 0.09, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated {
                            guard let self else { return }
                            let repeatEvents = self.touchTracker.handleLongPressTick(id: touchID)
                            guard !repeatEvents.isEmpty else {
                                self.timerBag.invalidate(for: touchID)
                                return
                            }
                            self.handleTouchEvents(repeatEvents)
                        }
                    }
                    self.timerBag.set(repeatTimer, for: touchID)
                    RunLoop.main.add(repeatTimer, forMode: .common)
                }
            }
            timerBag.set(timer, for: touchID)
            RunLoop.main.add(timer, forMode: .common)
        } else if key.primaryAction == .space
                    || key.longPressAction != nil
                    || (key.longPressCandidates?.isEmpty == false) {
            let delay: TimeInterval = (key.longPressCandidates?.isEmpty == false) ? 0.38 : 0.42
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let events = self.touchTracker.handleLongPressTick(id: touchID)
                    self.handleTouchEvents(events)
                    self.updateKeyLayers()
                }
            }
            timerBag.set(timer, for: touchID)
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func handleTouchEvents(_ events: [TouchKeyEvent]) {
        for event in events {
            switch event {
            case let .action(action):
                emitKeyAction(action)
            case let .cursorMove(delta):
                onCursorMove?(delta)
            case .backspaceSwipeDeleteWord:
                timerBag.invalidateAll()
                onBackspaceSwipeDeleteWord?()
            case .backspaceSwipeUndo:
                timerBag.invalidateAll()
                onBackspaceSwipeUndo?()
            case let .previewChanged(keyID, label):
                currentPreviewKeyID = keyID
                currentPreviewLabel = label
            case let .longPressCandidatesChanged(keyID, candidates, selectedIndex):
                activeLongPressCandidateKeyID = keyID
                activeLongPressCandidates = candidates
                activeLongPressSelectedIndex = selectedIndex
                updateLongPressCandidatePopup()
            }
        }
    }

    private func emitKeyAction(_ action: KeyAction) {
        // Notify host controller first so overlay data sources refresh before presenting.
        if let altHandler = onKeyActionWithAlternatives {
            altHandler(action, pendingAlternativeLetters)
        } else {
            onKeyAction?(action)
        }
        switch action {
        case .switchPreset:
            togglePresetSwitcher()
        case .openSnippets:
            if snippetOverlay.isHidden {
                presentSnippetOverlay()
            } else {
                dismissAllOverlays()
            }
        case .openClipboardHistory:
            if clipboardOverlay.isHidden {
                presentClipboardOverlay()
            } else {
                dismissAllOverlays()
            }
        case .openEmojiPanel:
            if emojiOverlay.isHidden {
                presentEmojiOverlay()
            } else {
                dismissAllOverlays()
            }
        case .toggleTrackpad:
            if trackpadOverlay.isHidden {
                presentTrackpadOverlay()
            } else {
                dismissAllOverlays()
            }
        case .openTextEditPanel:
            if textEditOverlay.isHidden {
                presentTextEditOverlay()
            } else {
                dismissAllOverlays()
            }
        case .openTranslationPanel:
            if translationOverlay.isHidden {
                presentTranslationOverlay()
            } else {
                dismissAllOverlays()
            }
        case .openAIAssistPanel:
            if aiAssistOverlay.isHidden {
                presentAIAssistOverlay()
            } else {
                dismissAllOverlays()
            }
        default:
            break
        }
    }

    private func resetTouchesAndTimers() {
        timerBag.invalidateAll()
        let events = touchTracker.reset()
        for event in events {
            switch event {
            case let .previewChanged(keyID, label):
                currentPreviewKeyID = keyID
                currentPreviewLabel = label
            case .longPressCandidatesChanged:
                activeLongPressCandidateKeyID = nil
                activeLongPressCandidates = []
                activeLongPressSelectedIndex = nil
            default:
                break
            }
        }
        keyPreviewPopup.hide()
        longPressCandidatePopup.hide()
    }

    private func displayedLabel(for key: CanvasKeySpec) -> String {
        displayCased(key.label, for: key.primaryAction)
    }

    private func displayCased(_ label: String, for action: KeyAction) -> String {
        guard case let .character(value) = action,
              value.count == 1,
              let ch = value.first,
              ch.isASCII,
              ch.isLetter else {
            return label
        }
        if label.count == 1, label.lowercased() == value.lowercased() {
            return (isShifted || isCapsLocked) ? label.uppercased() : label.lowercased()
        }
        return label
    }

    private static func isSpecialKey(_ action: KeyAction) -> Bool {
        switch action {
        case .character, .insertText, .space:
            return false
        case .backspace, .enter, .shift, .switchLayer, .toggleLanguage, .switchPreset, .nextKeyboard, .dismissKeyboard, .moveCursor, .pasteClipboard, .toggleOneHanded, .openSnippets, .openClipboardHistory, .openEmojiPanel, .cycleInputSchema, .toggleTrackpad, .toggleTraditionalChinese, .cycleUnicodeFontStyle, .openTextEditPanel, .toggleFloatingMode, .openTranslationPanel, .openAIAssistPanel, .macro:
            return true
        }
    }
}
#endif
