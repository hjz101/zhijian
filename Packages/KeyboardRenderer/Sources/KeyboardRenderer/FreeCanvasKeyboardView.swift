#if canImport(UIKit)
import CoreGraphics
import Foundation
import InputEngine
import KeyboardCore
import KeyboardRendererCore
import UIKit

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
    let mainLabel = CATextLayer()
    let swipeUpLabel = CATextLayer()
    let swipeDownLabel = CATextLayer()

    init() {
        container.masksToBounds = false

        mainLabel.alignmentMode = .center
        mainLabel.truncationMode = .end
        mainLabel.isWrapped = false
        container.addSublayer(mainLabel)

        swipeUpLabel.alignmentMode = .right
        swipeUpLabel.truncationMode = .end
        container.addSublayer(swipeUpLabel)

        swipeDownLabel.alignmentMode = .right
        swipeDownLabel.truncationMode = .end
        container.addSublayer(swipeDownLabel)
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
            resetTouchesAndTimers()
            syncTopBarAndOverlay()
            syncBackground(force: true)
            setNeedsLayout()
        }
    }

    public var activeLayer: LayerId {
        didSet {
            guard activeLayer != oldValue else { return }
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
            updateKeyLayers()
        }
    }

    public var needsInputModeSwitchKey: Bool {
        didSet {
            guard needsInputModeSwitchKey != oldValue else { return }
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

    public var oneHandedMode: OneHandedMode = .off {
        didSet {
            guard oneHandedMode != oldValue else { return }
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
    public var onSelectCandidate: ((Int) -> Void)? {
        didSet { topBarView.onSelectCandidate = onSelectCandidate }
    }
    public var onRequestMoreCandidates: (() -> Void)? {
        didSet { topBarView.onRequestMoreCandidates = onRequestMoreCandidates }
    }
    public var onSelectPreset: ((UUID) -> Void)?
    public var onCursorMove: ((Int) -> Void)?
    public var onChangeOneHandedMode: ((OneHandedMode) -> Void)?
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

    /// Canvas bounds beneath the fixed top bar, in this view's coordinate space.
    public private(set) var keyAreaFrame: CGRect = .zero
    public private(set) var effectiveOneHandedMode: OneHandedMode = .off

    private let backgroundGradientLayer = CAGradientLayer()
    private let backgroundImageView = UIImageView()
    private let backgroundDimView = UIView()
    private let canvasContainerView = UIView()
    private let keyPreviewPopup = KeyPreviewPopupView()

    private let touchTracker = MultiTouchKeyTracker()
    private let timerBag = LongPressTimerBag()
    private var keyNodes: [KeyCapLayerNode] = []
    private var lastBackgroundKey: String = ""
    private var currentPreviewKeyID: UUID?
    private var currentPreviewLabel: String?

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
        presetSwitcherOverlay.isHidden = true
        clipboardOverlay.isHidden = true
        emojiOverlay.isHidden = true
        snippetOverlay.configure(snippets: snippets, isDarkAppearance: isDarkAppearance)
        snippetOverlay.isHidden = false
        bringSubviewToFront(snippetOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentClipboardOverlay() {
        presetSwitcherOverlay.isHidden = true
        snippetOverlay.isHidden = true
        emojiOverlay.isHidden = true
        clipboardOverlay.configure(entries: clipboardEntries, isDarkAppearance: isDarkAppearance)
        clipboardOverlay.isHidden = false
        bringSubviewToFront(clipboardOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func presentEmojiOverlay() {
        presetSwitcherOverlay.isHidden = true
        snippetOverlay.isHidden = true
        clipboardOverlay.isHidden = true
        emojiOverlay.configure(recentItems: recentEmojis, isDarkAppearance: isDarkAppearance)
        emojiOverlay.isHidden = false
        bringSubviewToFront(emojiOverlay)
        resetTouchesAndTimers()
        setNeedsLayout()
    }

    public func dismissAllOverlays() {
        presetSwitcherOverlay.isHidden = true
        snippetOverlay.isHidden = true
        clipboardOverlay.isHidden = true
        emojiOverlay.isHidden = true
    }

    public func handleMemoryWarning() {
        BackgroundImageCache.purgeIfInitialized()
        KeySoundPlayer.disposeIfInitialized()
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

        let overlayFrame = CGRect(
            x: 0,
            y: topHeight,
            width: bounds.width,
            height: max(0, bounds.height - topHeight)
        )
        backgroundGradientLayer.frame = bounds
        backgroundImageView.frame = bounds
        backgroundDimView.frame = bounds
        canvasContainerView.frame = keyAreaFrame
        presetSwitcherOverlay.frame = overlayFrame
        snippetOverlay.frame = overlayFrame
        clipboardOverlay.frame = overlayFrame
        emojiOverlay.frame = overlayFrame

        syncBackground(force: false)
        updateKeyLayers()
    }

    private var hasVisibleOverlay: Bool {
        !presetSwitcherOverlay.isHidden
            || !snippetOverlay.isHidden
            || !clipboardOverlay.isHidden
            || !emojiOverlay.isHidden
    }

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard renderMode == .interactive, !hasVisibleOverlay else { return }

        let keys = activeLayerKeys
        let canvasSize = canvasContainerView.bounds.size
        for touch in touches {
            let pointInSelf = touch.location(in: self)
            guard !topBarView.frame.contains(pointInSelf) else { continue }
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
            let events = touchTracker.touchEnded(id: touchID, at: point)
            handleTouchEvents(events)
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

        layer.addSublayer(backgroundGradientLayer)

        backgroundImageView.contentMode = .scaleAspectFill
        backgroundImageView.clipsToBounds = true
        addSubview(backgroundImageView)

        backgroundDimView.isUserInteractionEnabled = false
        addSubview(backgroundDimView)

        canvasContainerView.isUserInteractionEnabled = false
        canvasContainerView.clipsToBounds = false
        addSubview(canvasContainerView)

        topBarView.onAction = { [weak self] action in
            self?.emitKeyAction(action)
        }
        topBarView.onSelectCandidate = onSelectCandidate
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
    }

    private func syncBackground(force: Bool) {
        let palette = activePalette
        let targetSize = bounds.size
        let scale = window?.screen.scale ?? (traitCollection.displayScale > 0 ? traitCollection.displayScale : 3.0)

        switch palette.background {
        case let .solid(hex):
            let key = "solid|\(hex)"
            guard force || key != lastBackgroundKey else { return }
            lastBackgroundKey = key
            backgroundColor = UIColor(freeKeyHex: hex)
            backgroundGradientLayer.isHidden = true
            backgroundImageView.isHidden = true
            backgroundImageView.image = nil
            backgroundDimView.isHidden = true

        case let .linearGradient(startHex, endHex, angle):
            let key = "grad|\(startHex)|\(endHex)|\(angle)"
            guard force || key != lastBackgroundKey else { return }
            lastBackgroundKey = key
            backgroundColor = .clear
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
            let key = "img|\(assetName)|\(contentMode.rawValue)|\(Int(targetSize.width))x\(Int(targetSize.height))@\(scale)|\(blurRadius)|\(dimOpacity)"
            guard force || key != lastBackgroundKey else { return }
            lastBackgroundKey = key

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
                backgroundColor = UIColor(freeKeyHex: palette.candidateBarStyle.backgroundColor)
            } else {
                backgroundImageView.image = nil
                backgroundImageView.isHidden = true
                backgroundDimView.isHidden = true
                backgroundColor = UIColor(freeKeyHex: palette.candidateBarStyle.backgroundColor)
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

            let fillHex = isPressed
                ? (override?.pressedFillColor ?? baseStyle.pressedFillColor)
                : (override?.fillColor ?? baseStyle.fillColor)
            let textHex = override?.textColor ?? baseStyle.textColor
            let subHex = override?.subLabelColor ?? baseStyle.subLabelColor
            let borderHex = override?.borderColor ?? baseStyle.borderColor
            let borderWidth = CGFloat(override?.borderWidth ?? baseStyle.borderWidth)
            let cornerRadius = CGFloat(override?.cornerRadius ?? baseStyle.cornerRadius)
            let opacity = Float(override?.opacity ?? baseStyle.opacity)
            let fontSize = CGFloat(override?.fontSize ?? baseStyle.fontSize)
            let subFontSize = CGFloat(override?.subFontSize ?? baseStyle.subFontSize)

            node.container.isHidden = false
            node.container.frame = rect
            node.container.zPosition = CGFloat(key.zIndex)
            node.container.backgroundColor = UIColor(freeKeyHex: fillHex).cgColor
            node.container.cornerRadius = cornerRadius
            node.container.opacity = opacity
            node.container.borderColor = UIColor(freeKeyHex: borderHex).cgColor
            node.container.borderWidth = isCapsLocked && key.primaryAction == .shift ? max(1.5, borderWidth) : borderWidth

            if baseStyle.shadowEnabled {
                node.container.shadowColor = UIColor.black.cgColor
                node.container.shadowOpacity = isPressed ? 0.08 : 0.18
                node.container.shadowRadius = 0.8
                node.container.shadowOffset = CGSize(width: 0, height: 1)
            } else {
                node.container.shadowOpacity = 0
            }

            let mainFont = UIFont.systemFont(ofSize: fontSize, weight: isSpecial ? .medium : .regular)
            let mainLineHeight = ceil(mainFont.lineHeight)
            node.mainLabel.contentsScale = scale
            node.mainLabel.font = mainFont
            node.mainLabel.fontSize = fontSize
            node.mainLabel.foregroundColor = UIColor(freeKeyHex: textHex, fallback: .label).cgColor
            node.mainLabel.string = displayedLabel(for: key)
            node.mainLabel.frame = CGRect(
                x: 2,
                y: (rect.height - mainLineHeight) * 0.5,
                width: max(0, rect.width - 4),
                height: mainLineHeight
            )

            let subFont = UIFont.systemFont(ofSize: subFontSize, weight: .regular)
            let subLineHeight = ceil(subFont.lineHeight)
            let subColor = UIColor(freeKeyHex: subHex, fallback: .secondaryLabel).cgColor

            if palette.showSwipeSubLabels, let upText = key.swipeUpLabel, !upText.isEmpty {
                node.swipeUpLabel.isHidden = false
                node.swipeUpLabel.contentsScale = scale
                node.swipeUpLabel.font = subFont
                node.swipeUpLabel.fontSize = subFontSize
                node.swipeUpLabel.foregroundColor = subColor
                node.swipeUpLabel.string = upText
                node.swipeUpLabel.frame = CGRect(x: 2, y: 2, width: max(0, rect.width - 6), height: subLineHeight)
            } else {
                node.swipeUpLabel.isHidden = true
            }

            if palette.showSwipeSubLabels, let downText = key.swipeDownLabel, !downText.isEmpty {
                node.swipeDownLabel.isHidden = false
                node.swipeDownLabel.contentsScale = scale
                node.swipeDownLabel.font = subFont
                node.swipeDownLabel.fontSize = subFontSize
                node.swipeDownLabel.foregroundColor = subColor
                node.swipeDownLabel.string = downText
                node.swipeDownLabel.frame = CGRect(
                    x: 2,
                    y: max(0, rect.height - subLineHeight - 2),
                    width: max(0, rect.width - 6),
                    height: subLineHeight
                )
            } else {
                node.swipeDownLabel.isHidden = true
            }
        }

        CATransaction.commit()
        updatePreviewPopup()
    }

    private func updatePreviewPopup() {
        guard renderMode == .interactive,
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
        } else if key.primaryAction == .space || key.longPressAction != nil {
            let timer = Timer(timeInterval: 0.42, repeats: false) { [weak self] _ in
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
            }
        }
    }

    private func emitKeyAction(_ action: KeyAction) {
        // Notify host controller first so overlay data sources refresh before presenting.
        onKeyAction?(action)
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
        default:
            break
        }
    }

    private func resetTouchesAndTimers() {
        timerBag.invalidateAll()
        let events = touchTracker.reset()
        for event in events {
            if case let .previewChanged(keyID, label) = event {
                currentPreviewKeyID = keyID
                currentPreviewLabel = label
            }
        }
        keyPreviewPopup.hide()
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
        case .backspace, .enter, .shift, .switchLayer, .toggleLanguage, .switchPreset, .nextKeyboard, .dismissKeyboard, .moveCursor, .pasteClipboard, .toggleOneHanded, .openSnippets, .openClipboardHistory, .openEmojiPanel, .cycleInputSchema:
            return true
        }
    }
}
#endif
