import Foundation
import InputEngine
import KeyboardCore
import KeyboardRenderer
import KeyboardRendererCore
import UIKit

private final class FeedbackInputView: UIInputView, UIInputViewAudioFeedback {
    var isSoundEnabled = false

    var enableInputClicksWhenVisible: Bool {
        isSoundEnabled
    }
}

/// System keyboard extension controller hosting `FreeCanvasKeyboardView` and `RimeInputEngine`.
/// Reads the App Group preset library read-only and keeps `userdb` exclusively in the extension sandbox.
final class KeyboardViewController: UIInputViewController {
    private static let appGroupIdentifier = "group.com.freekey.app"
    private static let extensionSelectedPresetIDKey = "extensionSelectedPresetId"
    private static let lastSeenApplySequenceKey = "lastSeenApplySequence"
    private static let extensionOneHandedModeKey = "extensionOneHandedMode"
    private static let extensionFloatingStateKey = "extensionFloatingState"
    private static let recentEmojisKey = "extensionRecentEmojis"
    private static let noFullAccessClipboardBanner = "请在系统设置中开启完全访问以使用剪贴板"
    private static let missingClipboardTemplateBanner = "模板含 {{clipboard}}，请开启完全访问"
    private static let externalRimeFallbackBanner = "外部词库加载失败，已回退内置词库"
    private static let maxUndoStackSize = 5
    private static let maxRecentEmojis = 24
    private static let heatmapFlushThreshold = 20

    private var appGroupContainerURL: URL?
    private var presetStore: PresetLibraryStore?
    private var snippetStore: SnippetStore?
    private var customPhraseStore: CustomPhraseStore?
    private var rimePackStore: RimePackStore?
    private var heatmapStore: TouchHeatmapStore?
    private var aiSettingsStore: AISettingsStore?
    private var clipboardStore: ClipboardHistoryStore?
    private var aiTask: Task<Void, Never>?
    private var capturedAIRawSuffix: String = ""
    private var capturedAIFromPreedit: Bool = false
    private var pendingHeatmapSamples: [(keyId: UUID, layerId: LayerId, dx: Double, dy: Double)] = []
    private var currentPreset: KeyboardPreset = StarterTemplates.standard26Key()
    private var availablePresets: [PresetSummary] = []
    private var oneHandedMode: OneHandedMode = .off
    private var floatingState: FloatingKeyboardState = FloatingKeyboardState()
    private var recentEmojis: [String] = []
    private var swipeDeleteUndoStack: [String] = []
    private var lastDocumentIdentifier: UUID?

    private var keyboardView: FreeCanvasKeyboardView?
    private var heightConstraint: NSLayoutConstraint?

    private var inputEngine: RimeInputEngine?
    private var inputCoordinator: InputCoordinator?
    private var isEngineReady = false
    private var engineWarmupFailed = false
    private var loadedRimePackVersion: UInt64 = 0
    private var loadedRimePackID: UUID?
    private var loadedBuiltinSchemaId: String = BuiltinRimeSchema.pinyin.rawValue
    private var lastSyncedIndexActivePackID: UUID?
    private var lastSyncedIndexBuiltinSchemaId: String = BuiltinRimeSchema.pinyin.rawValue
    private var sessionOverrideExternalPackID: UUID?
    private var sessionOverrideBuiltinSchemaId: String?
    private var failedExternalPackVersion: UInt64?
    private var desiredChineseActive = true
    private var sessionTraditionalChinese: Bool?
    private var sessionUnicodeFontStyle: UnicodeFontStyle?
    private var suppressedAutoSpaceAfterBackspace = false
    private var lastIsAsciiContext: Bool?
    private var pendingKeyActions: [KeyAction] = []
    private var engineWarmupTask: Task<Void, Never>?

    private var isShifted = false
    private var isCapsLocked = false
    private var lastShiftTapTime: TimeInterval = 0
    private var impactGenerator: UIImpactFeedbackGenerator?
    private var impactStrength: FeedbackConfig.HapticStrength?
    private weak var audioFeedbackView: FeedbackInputView?

    override func loadView() {
        let feedbackView = FeedbackInputView(frame: .zero, inputViewStyle: .keyboard)
        inputView = feedbackView
        audioFeedbackView = feedbackView
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        if let containerURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: Self.appGroupIdentifier
        ) {
            appGroupContainerURL = containerURL
            presetStore = PresetLibraryStore(rootDirectory: containerURL)
            snippetStore = SnippetStore(rootDirectory: containerURL)
            customPhraseStore = CustomPhraseStore(rootDirectory: containerURL)
            rimePackStore = RimePackStore(rootDirectory: containerURL)
            heatmapStore = TouchHeatmapStore(rootDirectory: containerURL)
            aiSettingsStore = AISettingsStore(rootDirectory: containerURL)
        }

        let appSupportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        clipboardStore = ClipboardHistoryStore(
            fileURL: appSupportDir.appendingPathComponent("clipboard_history.json", isDirectory: false)
        )

        oneHandedMode = UserDefaults.standard.string(forKey: Self.extensionOneHandedModeKey)
            .flatMap(OneHandedMode.init(rawValue:)) ?? .off
        if let data = UserDefaults.standard.data(forKey: Self.extensionFloatingStateKey),
           let decoded = try? JSONDecoder().decode(FloatingKeyboardState.self, from: data) {
            floatingState = decoded.sanitized()
        }
        recentEmojis = UserDefaults.standard.stringArray(forKey: Self.recentEmojisKey) ?? []

        let initial = loadInitialPreset()
        currentPreset = initial.preset
        availablePresets = initial.entries

        let canvasView = FreeCanvasKeyboardView(
            preset: currentPreset,
            activeLayer: .main,
            isDarkAppearance: isDarkInterface,
            needsInputModeSwitchKey: false,
            renderMode: .interactive,
            assetResolver: { [weak self] assetName in
                guard let self, let store = self.presetStore else { return nil }
                return store.assetURL(presetId: self.currentPreset.id, assetName: assetName)
            },
            availablePresets: availablePresets,
            onKeyAction: { [weak self] action in
                self?.handleKeyAction(action)
            },
            onSelectCandidate: { [weak self] index in
                self?.handleSelectCandidate(at: index)
            },
            onRequestMoreCandidates: { [weak self] in
                self?.handleRequestMoreCandidates()
            },
            onSelectPreset: { [weak self] id in
                self?.handleSelectPreset(id: id)
            },
            onCursorMove: { [weak self] delta in
                self?.handleCursorMove(delta: delta)
            }
        )
        canvasView.oneHandedMode = oneHandedMode
        canvasView.floatingState = floatingState
        canvasView.isTraditionalChinese = effectiveTraditionalChinese
        canvasView.unicodeFontStyle = effectiveUnicodeFontStyle
        canvasView.snippets = loadSnippetsReadOnly()
        canvasView.clipboardEntries = clipboardStore?.loadEntries() ?? []
        canvasView.recentEmojis = recentEmojis
        canvasView.onKeyActionWithAlternatives = { [weak self] action, alternatives in
            self?.handleKeyAction(action, alternativeCharacters: alternatives)
        }
        canvasView.onSelectCandidateCharacter = { [weak self] index, pickFirst in
            self?.handleSelectCandidateCharacter(at: index, pickFirst: pickFirst)
        }
        canvasView.onDeleteCandidate = { [weak self] index in
            self?.handleDeleteCandidate(at: index)
        }
        canvasView.onChangeOneHandedMode = { [weak self] mode in
            self?.setOneHandedMode(mode)
        }
        canvasView.onChangeFloatingState = { [weak self] state in
            self?.setFloatingState(state)
        }
        canvasView.textEditOverlay.onMoveToSentenceStart = { [weak self] in
            self?.handleMoveToSentenceStart()
        }
        canvasView.textEditOverlay.onMoveToSentenceEnd = { [weak self] in
            self?.handleMoveToSentenceEnd()
        }
        canvasView.textEditOverlay.onMoveHorizontal = { [weak self] delta in
            self?.handleCursorMove(delta: delta)
        }
        canvasView.textEditOverlay.onMoveVertical = { [weak self] steps in
            self?.handleVerticalCursorMove(steps: steps)
        }
        canvasView.textEditOverlay.onDeleteWord = { [weak self] in
            self?.handleBackspaceSwipeDeleteWord()
        }
        canvasView.textEditOverlay.onClearLine = { [weak self] in
            self?.handleClearCurrentLine()
        }
        canvasView.textEditOverlay.onPaste = { [weak self] in
            self?.handlePasteClipboard()
        }
        canvasView.textEditOverlay.onUndoDelete = { [weak self] in
            self?.handleBackspaceSwipeUndo()
        }
        canvasView.textEditOverlay.onInsertSpace = { [weak self] in
            self?.handleKeyAction(.space)
        }
        canvasView.textEditOverlay.onInsertNewline = { [weak self] in
            self?.handleKeyAction(.enter)
        }
        canvasView.translationOverlay.onSelectTargetLanguage = { [weak self] lang in
            self?.saveSelectedTranslationLanguage(lang)
        }
        canvasView.translationOverlay.onRefreshContext = { [weak self] in
            self?.prepareTranslationOverlayContext()
        }
        canvasView.translationOverlay.onRequestTranslate = { [weak self] sourceText, targetLang in
            self?.runLiveTranslation(sourceText: sourceText, targetLanguage: targetLang)
        }
        canvasView.translationOverlay.onReplaceText = { [weak self] original, replacement in
            self?.applyAIOverlayReplacement(original: original, replacement: replacement)
        }
        canvasView.translationOverlay.onAppendText = { [weak self] output in
            self?.applyAIOverlayAppend(output)
        }
        canvasView.translationOverlay.onCancel = { [weak self] in
            self?.cancelActiveAITask()
        }
        canvasView.aiAssistOverlay.onRefreshContext = { [weak self] in
            self?.prepareAIAssistOverlayContext()
        }
        canvasView.aiAssistOverlay.onSelectPrompt = { [weak self] preset, sourceText in
            self?.runAIAssist(preset: preset, sourceText: sourceText)
        }
        canvasView.aiAssistOverlay.onReplaceText = { [weak self] original, replacement in
            self?.applyAIOverlayReplacement(original: original, replacement: replacement)
        }
        canvasView.aiAssistOverlay.onAppendText = { [weak self] output in
            self?.applyAIOverlayAppend(output)
        }
        canvasView.aiAssistOverlay.onCancel = { [weak self] in
            self?.cancelActiveAITask()
        }
        canvasView.onCaptureClipboard = { [weak self] in
            self?.handleCaptureClipboard()
        }
        canvasView.onToggleClipboardPin = { [weak self] id in
            self?.handleToggleClipboardPin(id: id)
        }
        canvasView.onDeleteClipboardEntry = { [weak self] id in
            self?.handleDeleteClipboardEntry(id: id)
        }
        canvasView.onClearUnpinnedClipboard = { [weak self] in
            self?.handleClearUnpinnedClipboard()
        }
        canvasView.onSelectClipboardEntry = { [weak self] entry in
            guard let self else { return }
            self.triggerFeedbackIfAllowed()
            self.swipeDeleteUndoStack.removeAll(keepingCapacity: false)
            self.forwardToEngineOrQueue(.insertText(entry.text))
        }
        canvasView.onSelectEmoji = { [weak self] item in
            self?.swipeDeleteUndoStack.removeAll(keepingCapacity: false)
            self?.recordRecentEmoji(item)
        }
        canvasView.onBackspaceSwipeDeleteWord = { [weak self] in
            self?.handleBackspaceSwipeDeleteWord()
        }
        canvasView.onBackspaceSwipeUndo = { [weak self] in
            self?.handleBackspaceSwipeUndo()
        }
        canvasView.onMoveCursorVertical = { [weak self] steps in
            self?.handleVerticalCursorMove(steps: steps)
        }
        canvasView.onTouchSample = { [weak self] keyId, dx, dy in
            self?.handleTouchSample(keyId: keyId, dx: dx, dy: dy)
        }
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(canvasView)

        let height = view.heightAnchor.constraint(equalToConstant: currentKeyboardHeight)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.topAnchor.constraint(equalTo: view.topAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            height,
        ])

        keyboardView = canvasView
        heightConstraint = height
        // Do not read `textDocumentProxy.documentIdentifier` in `viewDidLoad()`:
        // before the host XPC connection is established, UIKit's ObjC getter can return nil
        // despite its `nonnull` header annotation, crashing Swift's UUID bridge with SIGTRAP.
        lastDocumentIdentifier = nil

        syncInputContext()
        syncFeedbackView()
        startEngineWarmupIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshPresetFromStore()
        refreshRimePackIfNeeded()
        syncCoordinatorSettings()
        keyboardView?.isDarkAppearance = isDarkInterface
        keyboardView?.needsInputModeSwitchKey = needsInputModeSwitchKey
        updateHeightConstraint()
        syncInputContext()
        syncFeedbackView()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        cancelActiveAITask()
        flushPendingHeatmapSamples()
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateHeightConstraint()
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        let currentDocID = safeDocumentIdentifier()
        if let currentDocID, lastDocumentIdentifier != currentDocID {
            lastDocumentIdentifier = currentDocID
            swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        }
        keyboardView?.isDarkAppearance = isDarkInterface
        keyboardView?.needsInputModeSwitchKey = needsInputModeSwitchKey
        syncInputContext()
        syncFeedbackView()
    }

    /// Reads `UITextDocumentProxy.documentIdentifier` via KVC so a runtime-nil ObjC `NSUUID`
    /// never triggers Swift's `UUID._unconditionallyBridgeFromObjectiveC(_:)` SIGTRAP.
    private func safeDocumentIdentifier() -> UUID? {
        guard let proxyObj = textDocumentProxy as? NSObject,
              proxyObj.responds(to: #selector(getter: UITextDocumentProxy.documentIdentifier)) else {
            return nil
        }
        return proxyObj.value(forKey: "documentIdentifier") as? UUID
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        impactGenerator = nil
        impactStrength = nil
        keyboardView?.handleMemoryWarning()
        inputEngine?.releaseTransientMemory()
    }

    deinit {
        engineWarmupTask?.cancel()
        aiTask?.cancel()
    }

    // MARK: - Preset Loading & Arbitration (Read-Only App Group)

    private func loadInitialPreset() -> (preset: KeyboardPreset, entries: [PresetSummary]) {
        guard let store = presetStore, let index = store.loadIndex() else {
            return (StarterTemplates.standard26Key(), [])
        }
        let defaults = UserDefaults.standard
        let storedID = defaults.string(forKey: Self.extensionSelectedPresetIDKey).flatMap(UUID.init(uuidString:))
        let lastSeen = UInt64(max(0, defaults.integer(forKey: Self.lastSeenApplySequenceKey)))
        let resolution = PresetSelectionArbitrator.resolveActivePresetID(
            index: index,
            extensionSelectedId: storedID,
            lastSeenApplySequence: lastSeen
        )
        if resolution.updatedSeenSequence != lastSeen {
            defaults.set(Int(min(resolution.updatedSeenSequence, UInt64(Int.max))), forKey: Self.lastSeenApplySequenceKey)
            // Clear any earlier extension-side override so the newly applied host preset stays active.
            defaults.removeObject(forKey: Self.extensionSelectedPresetIDKey)
        }
        let preset = store.loadPreset(id: resolution.activeId) ?? StarterTemplates.standard26Key()
        return (preset, index.entries)
    }

    private func refreshPresetFromStore() {
        let resolved = loadInitialPreset()
        availablePresets = resolved.entries
        keyboardView?.availablePresets = resolved.entries
        if resolved.preset != currentPreset {
            flushPendingHeatmapSamples()
            let schemaChanged = resolved.preset.canvas.defaultSchemaId != currentPreset.canvas.defaultSchemaId
            currentPreset = resolved.preset
            sessionTraditionalChinese = nil
            sessionUnicodeFontStyle = nil
            keyboardView?.preset = resolved.preset
            updateHeightConstraint()
            syncFeedbackView()
            syncCoordinatorSettings()
            if schemaChanged {
                applyPresetDefaultSchemaIfNeeded(for: resolved.preset)
            }
        }
    }

    private func handleSelectPreset(id: UUID) {
        guard let store = presetStore, let loaded = store.loadPreset(id: id) else { return }
        flushPendingHeatmapSamples()
        UserDefaults.standard.set(id.uuidString, forKey: Self.extensionSelectedPresetIDKey)
        currentPreset = loaded
        sessionTraditionalChinese = nil
        sessionUnicodeFontStyle = nil
        keyboardView?.preset = loaded
        updateHeightConstraint()
        syncFeedbackView()
        syncCoordinatorSettings()
        applyPresetDefaultSchemaIfNeeded(for: loaded)
    }

    private func applyPresetDefaultSchemaIfNeeded(for preset: KeyboardPreset) {
        if let targetSchema = preset.canvas.defaultSchemaId, !targetSchema.isEmpty {
            sessionOverrideBuiltinSchemaId = targetSchema
            sessionOverrideExternalPackID = nil
            if loadedRimePackID == nil, isEngineReady, let coordinator = inputCoordinator {
                if coordinator.selectSchema(targetSchema) {
                    loadedBuiltinSchemaId = targetSchema
                }
            } else {
                rebuildEngineForCurrentSource(forceBundled: true)
            }
            return
        }

        // Switching back to a preset with no pinned schema (e.g. T9 -> 26-key): restore global selection.
        guard sessionOverrideBuiltinSchemaId != nil || sessionOverrideExternalPackID != nil else { return }
        sessionOverrideBuiltinSchemaId = nil
        sessionOverrideExternalPackID = nil
        let index = rimePackStore?.loadIndex()
        if let activePack = index?.activePackId {
            if loadedRimePackID != activePack {
                rebuildEngineForCurrentSource(forceBundled: false)
            }
        } else {
            let targetSchema = index?.activeBuiltinSchemaId ?? BuiltinRimeSchema.pinyin.rawValue
            if loadedRimePackID == nil, isEngineReady, let coordinator = inputCoordinator {
                if coordinator.selectSchema(targetSchema) {
                    loadedBuiltinSchemaId = targetSchema
                }
            } else {
                rebuildEngineForCurrentSource(forceBundled: true)
            }
        }
    }

    // MARK: - Engine Warmup & External Rime Pack Hot-Switch

    private struct ResolvedRimeSource {
        let sharedDataDir: URL
        let schemaId: String
        let packID: UUID?
        let indexVersion: UInt64
        let isExternal: Bool
        let preflightFailed: Bool
    }

    private func bundledRimeDataDir() -> URL? {
        Bundle(for: Self.self).resourceURL?.appendingPathComponent("RimeData", isDirectory: true)
    }

    private func resolveRimeSource(forceBundled: Bool = false) -> ResolvedRimeSource? {
        guard let bundledDir = bundledRimeDataDir() else { return nil }
        let index = rimePackStore?.loadIndex()
        let version = index?.version ?? 0
        let targetExternalID = forceBundled ? nil : (sessionOverrideExternalPackID ?? (sessionOverrideBuiltinSchemaId == nil ? index?.activePackId : nil))

        if let store = rimePackStore,
           let activeID = targetExternalID,
           let summary = index?.packs.first(where: { $0.id == activeID }) {
            let packDir = store.packDirectory(id: activeID)
            let fm = FileManager.default
            let defaultExists = fm.fileExists(atPath: packDir.appendingPathComponent("default.yaml").path)
            let size = Self.directorySizeBytes(at: packDir, fileManager: fm)
            if defaultExists && size > 0 && size <= RimePackStore.maxCompiledPackBytes {
                return ResolvedRimeSource(
                    sharedDataDir: packDir,
                    schemaId: summary.schemaId,
                    packID: activeID,
                    indexVersion: version,
                    isExternal: true,
                    preflightFailed: false
                )
            }
            return ResolvedRimeSource(
                sharedDataDir: bundledDir,
                schemaId: BuiltinRimeSchema.pinyin.rawValue,
                packID: nil,
                indexVersion: version,
                isExternal: false,
                preflightFailed: true
            )
        }

        let builtinSchema = sessionOverrideBuiltinSchemaId
            ?? currentPreset.canvas.defaultSchemaId
            ?? index?.activeBuiltinSchemaId
            ?? BuiltinRimeSchema.pinyin.rawValue
        return ResolvedRimeSource(
            sharedDataDir: bundledDir,
            schemaId: builtinSchema,
            packID: nil,
            indexVersion: version,
            isExternal: false,
            preflightFailed: false
        )
    }

    private func refreshRimePackIfNeeded() {
        guard let index = rimePackStore?.loadIndex() else { return }
        if index.version == loadedRimePackVersion && index.activePackId == loadedRimePackID {
            return
        }
        // Only clear session overrides if the user actually changed the active pack/schema in Main App
        // (updating quickSlots alone bumps index.version without changing active selection).
        let activeSelectionChanged = (index.activePackId != lastSyncedIndexActivePackID)
            || (index.activeBuiltinSchemaId != lastSyncedIndexBuiltinSchemaId)
        guard activeSelectionChanged else {
            loadedRimePackVersion = index.version
            return
        }
        sessionOverrideExternalPackID = nil
        sessionOverrideBuiltinSchemaId = nil

        if index.activePackId == nil && loadedRimePackID == nil {
            let targetSchema = currentPreset.canvas.defaultSchemaId ?? index.activeBuiltinSchemaId
            if targetSchema == loadedBuiltinSchemaId {
                loadedRimePackVersion = index.version
                lastSyncedIndexActivePackID = index.activePackId
                lastSyncedIndexBuiltinSchemaId = index.activeBuiltinSchemaId
                return
            }
            if isEngineReady, let coordinator = inputCoordinator, coordinator.selectSchema(targetSchema) {
                loadedBuiltinSchemaId = targetSchema
                loadedRimePackVersion = index.version
                lastSyncedIndexActivePackID = index.activePackId
                lastSyncedIndexBuiltinSchemaId = index.activeBuiltinSchemaId
                return
            }
            // Engine still warming up or selectSchema failed: rebuild cleanly on the new schema.
            rebuildEngineForCurrentSource(forceBundled: true)
            return
        }
        if failedExternalPackVersion == index.version && loadedRimePackID == nil {
            return
        }
        rebuildEngineForCurrentSource()
    }

    private func rebuildEngineForCurrentSource(forceBundled: Bool = false) {
        engineWarmupTask?.cancel()
        engineWarmupTask = nil
        inputCoordinator?.clearComposition()
        inputCoordinator = nil
        inputEngine = nil
        isEngineReady = false
        engineWarmupFailed = false
        startEngineWarmupIfNeeded(forceBundled: forceBundled)
    }

    private func startEngineWarmupIfNeeded(forceBundled: Bool = false) {
        guard inputEngine == nil, engineWarmupTask == nil else { return }
        guard let resolved = resolveRimeSource(forceBundled: forceBundled) else {
            engineWarmupFailed = true
            drainPendingKeyActionsAsDirectInput()
            return
        }

        loadedRimePackVersion = resolved.indexVersion
        loadedRimePackID = resolved.packID
        if let idx = rimePackStore?.loadIndex() {
            lastSyncedIndexActivePackID = idx.activePackId
            lastSyncedIndexBuiltinSchemaId = idx.activeBuiltinSchemaId
        }
        if !resolved.isExternal {
            loadedBuiltinSchemaId = resolved.schemaId
        }
        if resolved.preflightFailed && failedExternalPackVersion != resolved.indexVersion {
            failedExternalPackVersion = resolved.indexVersion
            keyboardView?.showTransientBanner(Self.externalRimeFallbackBanner)
        }

        let appSupportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let userDataDir = appSupportDir.appendingPathComponent("rime_user", isDirectory: true)
        let config = RimeEngineConfiguration(
            sharedDataDir: resolved.sharedDataDir,
            userDataDir: userDataDir,
            schemaId: resolved.schemaId,
            isEphemeral: false
        )
        let engine = RimeInputEngine(configuration: config)
        let coordinator = InputCoordinator(engine: engine)
        coordinator.isChineseActive = desiredChineseActive
        inputEngine = engine
        inputCoordinator = coordinator
        syncCoordinatorSettings()

        engineWarmupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await engine.prepareIfNeeded()
                guard !Task.isCancelled else { return }
                self.isEngineReady = true
                self.syncCoordinatorSettings()
                coordinator.setAsciiContext(self.isCurrentKeyboardTypeAscii)
                self.drainPendingKeyActions()
                self.engineWarmupTask = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.engineWarmupTask = nil
                if resolved.isExternal {
                    self.failedExternalPackVersion = resolved.indexVersion
                    self.inputCoordinator = nil
                    self.inputEngine = nil
                    self.isEngineReady = false
                    self.keyboardView?.showTransientBanner(Self.externalRimeFallbackBanner)
                    self.startEngineWarmupIfNeeded(forceBundled: true)
                } else {
                    self.engineWarmupFailed = true
                    self.drainPendingKeyActionsAsDirectInput()
                }
            }
        }
    }

    private static func directorySizeBytes(at root: URL, fileManager fm: FileManager) -> Int64 {
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
        ) else {
            return 0
        }
        var total: Int64 = 0
        while let fileURL = enumerator.nextObject() as? URL {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else {
                continue
            }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    private func drainPendingKeyActions() {
        guard let coordinator = inputCoordinator else { return }
        let queued = pendingKeyActions
        pendingKeyActions.removeAll(keepingCapacity: false)
        for action in queued {
            if case let .macro(steps) = action {
                if coordinator.hasActiveComposition {
                    applyCoordinatorOutput(coordinator.handle(.macro(steps)))
                }
                executeMacroSteps(steps)
            } else {
                applyCoordinatorOutput(coordinator.handle(action))
            }
        }
        desiredChineseActive = coordinator.isChineseActive
        if queued.isEmpty {
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isCurrentKeyboardTypeAscii ? false : desiredChineseActive
            )
        }
    }

    private func drainPendingKeyActionsAsDirectInput() {
        let queued = pendingKeyActions
        pendingKeyActions.removeAll(keepingCapacity: false)
        for action in queued {
            if case let .macro(steps) = action {
                executeMacroSteps(steps)
            } else {
                applyDirectFallback(for: action)
            }
        }
    }

    // MARK: - Key & Composition Handling

    private func handleKeyAction(_ action: KeyAction, alternativeCharacters: [String] = []) {
        triggerFeedbackIfAllowed()

        switch action {
        case .nextKeyboard:
            advanceToNextInputMode()

        case .dismissKeyboard:
            dismissKeyboard()

        case .switchLayer(let layer):
            keyboardView?.activeLayer = layer

        case .switchPreset:
            if let entries = presetStore?.loadIndex()?.entries {
                availablePresets = entries
                keyboardView?.availablePresets = entries
            }

        case .shift:
            handleShiftTap()

        case .moveCursor(let delta):
            handleCursorMove(delta: delta)

        case .pasteClipboard:
            handlePasteClipboard()

        case .toggleOneHanded:
            cycleOneHandedMode()

        case .openSnippets:
            keyboardView?.snippets = loadSnippetsReadOnly()

        case .openClipboardHistory:
            keyboardView?.clipboardEntries = clipboardStore?.loadEntries() ?? []

        case .openEmojiPanel:
            keyboardView?.recentEmojis = recentEmojis

        case .cycleInputSchema:
            cycleQuickRimeSlot()

        case .toggleTrackpad:
            swipeDeleteUndoStack.removeAll(keepingCapacity: false)
            // FreeCanvasKeyboardView.emitKeyAction owns toggling the trackpad overlay directly.

        case .openTextEditPanel:
            // FreeCanvasKeyboardView.emitKeyAction owns toggling the text edit overlay directly.
            break

        case .toggleFloatingMode:
            toggleFloatingMode()

        case .openTranslationPanel:
            // Refresh context & config right before FreeCanvasKeyboardView toggles the translation overlay.
            cancelActiveAITask()
            prepareTranslationOverlayContext()

        case .openAIAssistPanel:
            // Refresh context & prompts right before FreeCanvasKeyboardView toggles the AI assist overlay.
            cancelActiveAITask()
            prepareAIAssistOverlayContext()

        case .toggleTraditionalChinese:
            handleToggleTraditionalChinese()

        case .cycleUnicodeFontStyle:
            handleCycleUnicodeFontStyle()

        case .toggleLanguage:
            handleLanguageToggle()

        case .character(let value):
            swipeDeleteUndoStack.removeAll(keepingCapacity: false)
            handleCharacter(value, alternativeCharacters: alternativeCharacters)

        case .insertText(let rawText):
            swipeDeleteUndoStack.removeAll(keepingCapacity: false)
            if rawText.contains("{{") {
                let needsClip = rawText.contains("{{clipboard}}")
                let clip = (needsClip && hasFullAccess) ? UIPasteboard.general.string : nil
                let expanded = TemplateExpander.expand(rawText, clipboardText: clip)
                if expanded.missingClipboard {
                    keyboardView?.showTransientBanner(Self.missingClipboardTemplateBanner)
                }
                forwardToEngineOrQueue(.insertText(expanded.text))
            } else {
                forwardToEngineOrQueue(.insertText(rawText))
            }

        case .macro(let steps):
            swipeDeleteUndoStack.removeAll(keepingCapacity: false)
            if !isEngineReady && !engineWarmupFailed {
                pendingKeyActions.append(.macro(steps))
                return
            }
            if isEngineReady, let coordinator = inputCoordinator, coordinator.hasActiveComposition {
                applyCoordinatorOutput(coordinator.handle(.macro(steps)))
            }
            executeMacroSteps(steps)

        case .backspace, .space, .enter:
            swipeDeleteUndoStack.removeAll(keepingCapacity: false)
            forwardToEngineOrQueue(action)
        }
    }

    private func executeMacroSteps(_ steps: [MacroStep]) {
        let plan = MacroExecutor.buildPlan(
            steps: steps,
            clipboardTextProvider: { [weak self] in
                guard let self, self.hasFullAccess else { return nil }
                return UIPasteboard.general.string
            }
        )
        for operation in plan.operations {
            switch operation {
            case .insertText(let text):
                textDocumentProxy.insertText(text)
            case .deleteBackward(let count):
                for _ in 0..<count {
                    textDocumentProxy.deleteBackward()
                }
            case .moveCursor(let offset):
                textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
            }
        }
        if plan.missingClipboardForTemplate {
            keyboardView?.showTransientBanner(Self.missingClipboardTemplateBanner)
        }
    }

    private func handleShiftTap() {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastShiftTapTime < 0.35 {
            isCapsLocked.toggle()
            isShifted = isCapsLocked
            lastShiftTapTime = 0
        } else if isCapsLocked {
            isCapsLocked = false
            isShifted = false
            lastShiftTapTime = now
        } else {
            isShifted.toggle()
            lastShiftTapTime = now
        }
        keyboardView?.isShifted = isShifted
        keyboardView?.isCapsLocked = isCapsLocked
    }

    private func handleLanguageToggle() {
        if isEngineReady, let coordinator = inputCoordinator {
            let output = coordinator.handle(.toggleLanguage)
            desiredChineseActive = output.isChineseActive
            applyCoordinatorOutput(output)
        } else {
            desiredChineseActive.toggle()
            if !engineWarmupFailed {
                pendingKeyActions.append(.toggleLanguage)
            }
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isCurrentKeyboardTypeAscii ? false : desiredChineseActive
            )
        }
    }

    private func handleCharacter(_ value: String, alternativeCharacters: [String] = []) {
        let shouldUppercase = (isShifted || isCapsLocked)
            && value.count == 1
            && (value.first?.isASCII == true)
            && (value.first?.isLetter == true)
        if shouldUppercase {
            let upper = value.uppercased()
            if isShifted && !isCapsLocked {
                isShifted = false
                keyboardView?.isShifted = false
            }
            // Uppercase shifted letters bypass Pinyin composition and commit pending text first.
            forwardToEngineOrQueue(.insertText(upper))
            return
        }
        forwardToEngineOrQueue(.character(value), alternativeCharacters: alternativeCharacters)
    }

    private func forwardToEngineOrQueue(_ action: KeyAction, alternativeCharacters: [String] = []) {
        if isEngineReady, let coordinator = inputCoordinator {
            applyCoordinatorOutput(coordinator.handle(action, alternativeCharacters: alternativeCharacters))
            return
        }
        if engineWarmupFailed || (pendingKeyActions.isEmpty && (isCurrentKeyboardTypeAscii || !desiredChineseActive)) {
            applyDirectFallback(for: action)
            return
        }
        pendingKeyActions.append(action)
    }

    private var effectiveTraditionalChinese: Bool {
        sessionTraditionalChinese ?? currentPreset.canvas.traditionalChineseEnabled
    }

    private var effectiveUnicodeFontStyle: UnicodeFontStyle {
        sessionUnicodeFontStyle ?? currentPreset.canvas.unicodeFontStyle
    }

    private func handleToggleTraditionalChinese() {
        let next = !effectiveTraditionalChinese
        sessionTraditionalChinese = next
        inputCoordinator?.traditionalChineseEnabled = next
        keyboardView?.isTraditionalChinese = next
        keyboardView?.showTransientBanner(next ? "已切换：繁体中文" : "已切换：简体中文")
    }

    private func handleCycleUnicodeFontStyle() {
        let next = effectiveUnicodeFontStyle.nextCycled
        sessionUnicodeFontStyle = next
        inputCoordinator?.unicodeFontStyle = next
        keyboardView?.unicodeFontStyle = next
        keyboardView?.showTransientBanner("花样字体：\(next.displayName)")
    }

    private func applyDirectFallback(for action: KeyAction) {
        switch action {
        case .character(let value), .insertText(let value):
            let styled = UnicodeStyleTransformer.transform(
                value,
                style: effectiveUnicodeFontStyle,
                isAsciiContext: isCurrentKeyboardTypeAscii
            )
            insertFormattedText(styled)
        case .backspace:
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            if before.hasSuffix(" ") {
                suppressedAutoSpaceAfterBackspace = true
            }
            textDocumentProxy.deleteBackward()
        case .space:
            suppressedAutoSpaceAfterBackspace = false
            textDocumentProxy.insertText(" ")
        case .enter:
            suppressedAutoSpaceAfterBackspace = false
            textDocumentProxy.insertText("\n")
        case .toggleLanguage:
            break
        default:
            break
        }
    }

    private func insertFormattedText(_ text: String) {
        guard !text.isEmpty else { return }
        let outputText: String
        if currentPreset.canvas.autoSpaceBetweenCJKAndASCII && !isCurrentKeyboardTypeAscii {
            let before = textDocumentProxy.documentContextBeforeInput
            outputText = AutoSpacingFormatter.formatInsertion(
                beforeContext: before,
                inserting: text,
                enabled: true,
                isAsciiContext: false,
                suppressedAfterBackspace: suppressedAutoSpaceAfterBackspace
            )
        } else {
            outputText = text
        }
        suppressedAutoSpaceAfterBackspace = false
        textDocumentProxy.insertText(outputText)
    }

    private func handleSelectCandidate(at index: Int) {
        guard isEngineReady, let coordinator = inputCoordinator else { return }
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        triggerFeedbackIfAllowed()
        applyCoordinatorOutput(coordinator.selectCandidate(at: index))
    }

    private func handleSelectCandidateCharacter(at index: Int, pickFirst: Bool) {
        guard isEngineReady, let coordinator = inputCoordinator else { return }
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        triggerFeedbackIfAllowed()
        applyCoordinatorOutput(coordinator.selectCandidateCharacter(at: index, pickFirst: pickFirst))
    }

    private func handleDeleteCandidate(at index: Int) {
        guard isEngineReady, let coordinator = inputCoordinator else { return }
        triggerFeedbackIfAllowed()
        applyCoordinatorOutput(coordinator.deleteCandidate(at: index))
        keyboardView?.showTransientBanner("已删除该候选词")
    }

    private func handleRequestMoreCandidates() {
        guard isEngineReady, let coordinator = inputCoordinator else { return }
        applyCoordinatorOutput(coordinator.loadMoreCandidates(pageSize: 9))
    }

    private func handleCursorMove(delta: Int) {
        guard delta != 0 else { return }
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        textDocumentProxy.adjustTextPosition(byCharacterOffset: delta)
    }

    private func handleVerticalCursorMove(steps: Int) {
        guard steps != 0 else { return }
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        let direction: TrackpadVerticalDirection = steps < 0 ? .up : .down
        for _ in 0..<abs(steps) {
            let before = textDocumentProxy.documentContextBeforeInput ?? ""
            let after = textDocumentProxy.documentContextAfterInput ?? ""
            let offset = TrackpadLineNavigator.characterOffset(
                direction: direction,
                beforeCursor: before,
                afterCursor: after
            )
            guard offset != 0 else { break }
            textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        }
    }

    private func handleTouchSample(keyId: UUID, dx: Double, dy: Double) {
        guard currentPreset.canvas.touchHeatmapEnabled else { return }
        let layerId = keyboardView?.activeLayer ?? .main
        pendingHeatmapSamples.append((keyId: keyId, layerId: layerId, dx: dx, dy: dy))
        if pendingHeatmapSamples.count >= Self.heatmapFlushThreshold {
            flushPendingHeatmapSamples()
        }
    }

    private func flushPendingHeatmapSamples() {
        guard !pendingHeatmapSamples.isEmpty else { return }
        let batch = pendingHeatmapSamples
        pendingHeatmapSamples.removeAll(keepingCapacity: false)
        guard hasFullAccess, currentPreset.canvas.touchHeatmapEnabled, let store = heatmapStore else {
            return
        }
        _ = try? store.recordBatch(presetId: currentPreset.id, samples: batch)
    }

    private func handlePasteClipboard() {
        guard hasFullAccess else {
            keyboardView?.showTransientBanner(Self.noFullAccessClipboardBanner)
            return
        }
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        forwardToEngineOrQueue(.insertText(text))
    }

    private func cycleOneHandedMode() {
        let next: OneHandedMode
        switch oneHandedMode {
        case .off:
            next = .right
        case .right:
            next = .left
        case .left:
            next = .off
        }
        setOneHandedMode(next)
    }

    private func setOneHandedMode(_ mode: OneHandedMode) {
        oneHandedMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: Self.extensionOneHandedModeKey)
        keyboardView?.oneHandedMode = mode
    }

    private func toggleFloatingMode() {
        var next = floatingState
        next.isEnabled.toggle()
        setFloatingState(next)
    }

    private func setFloatingState(_ state: FloatingKeyboardState) {
        let clean = state.sanitized()
        floatingState = clean
        if let data = try? JSONEncoder().encode(clean) {
            UserDefaults.standard.set(data, forKey: Self.extensionFloatingStateKey)
        }
        keyboardView?.floatingState = clean
        updateHeightConstraint()
    }

    private func handleMoveToSentenceStart() {
        triggerFeedbackIfAllowed()
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        let offset = TextEditNavigator.offsetToLineOrSentenceStart(before: textDocumentProxy.documentContextBeforeInput)
        if offset != 0 {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        }
    }

    private func handleMoveToSentenceEnd() {
        triggerFeedbackIfAllowed()
        swipeDeleteUndoStack.removeAll(keepingCapacity: false)
        let offset = TextEditNavigator.offsetToLineOrSentenceEnd(after: textDocumentProxy.documentContextAfterInput)
        if offset != 0 {
            textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
        }
    }

    private func handleClearCurrentLine() {
        triggerFeedbackIfAllowed()
        if isEngineReady, let coordinator = inputCoordinator, coordinator.hasActiveComposition {
            coordinator.clearComposition()
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isCurrentKeyboardTypeAscii ? false : coordinator.isChineseActive
            )
        }
        let before = textDocumentProxy.documentContextBeforeInput
        let count = TextEditNavigator.deleteCurrentLineCount(before: before)
        guard count > 0 else { return }
        let deleted = TextEditNavigator.extractDeletedText(before: before, deleteCount: count)
        for _ in 0..<count {
            textDocumentProxy.deleteBackward()
        }
        if !deleted.isEmpty {
            swipeDeleteUndoStack.append(deleted)
            if swipeDeleteUndoStack.count > Self.maxUndoStackSize {
                swipeDeleteUndoStack.removeFirst(swipeDeleteUndoStack.count - Self.maxUndoStackSize)
            }
        }
    }

    private func loadSnippetsReadOnly() -> [SnippetItem] {
        guard let store = snippetStore,
              FileManager.default.fileExists(atPath: store.fileURL.path) else {
            return SnippetStore.starterItems
        }
        return store.loadAll()
    }

    private func loadCustomPhrasesReadOnly() -> [CustomPhrase] {
        guard let store = customPhraseStore,
              FileManager.default.fileExists(atPath: store.fileURL.path) else {
            return CustomPhraseStore.starterItems
        }
        return store.loadAll()
    }

    private func syncCoordinatorSettings() {
        keyboardView?.isTraditionalChinese = effectiveTraditionalChinese
        keyboardView?.unicodeFontStyle = effectiveUnicodeFontStyle
        guard let coordinator = inputCoordinator else { return }
        coordinator.customPhrases = loadCustomPhrasesReadOnly()
        coordinator.autoPairPunctuation = currentPreset.canvas.autoPairPunctuation
        coordinator.enableEmojiCandidates = currentPreset.canvas.enableEmojiCandidates
        coordinator.geometricErrorCorrectionEnabled = currentPreset.canvas.geometricErrorCorrectionEnabled
        coordinator.traditionalChineseEnabled = effectiveTraditionalChinese
        coordinator.unicodeFontStyle = effectiveUnicodeFontStyle
        coordinator.fuzzyPinyin = currentPreset.canvas.fuzzyPinyin
        coordinator.clipboardTextProvider = { [weak self] in
            guard let self, self.hasFullAccess else { return nil }
            return UIPasteboard.general.string
        }
    }

    private func recordRecentEmoji(_ item: String) {
        var updated = recentEmojis.filter { $0 != item }
        updated.insert(item, at: 0)
        if updated.count > Self.maxRecentEmojis {
            updated = Array(updated.prefix(Self.maxRecentEmojis))
        }
        recentEmojis = updated
        UserDefaults.standard.set(updated, forKey: Self.recentEmojisKey)
        keyboardView?.recentEmojis = updated
    }

    private func handleBackspaceSwipeDeleteWord() {
        triggerFeedbackIfAllowed()
        if isEngineReady, let coordinator = inputCoordinator, coordinator.hasActiveComposition {
            // If composing pinyin or calculator expression, left swipe clears the whole composition cleanly.
            coordinator.clearComposition()
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isCurrentKeyboardTypeAscii ? false : coordinator.isChineseActive
            )
            return
        }
        let context = textDocumentProxy.documentContextBeforeInput ?? ""
        let plan = SmartBackspaceEngine.wordDeletion(before: context)
        guard plan.deleteCount > 0 else { return }
        for _ in 0..<plan.deleteCount {
            textDocumentProxy.deleteBackward()
        }
        swipeDeleteUndoStack.append(plan.deletedText)
        if swipeDeleteUndoStack.count > Self.maxUndoStackSize {
            swipeDeleteUndoStack.removeFirst(swipeDeleteUndoStack.count - Self.maxUndoStackSize)
        }
    }

    private func handleBackspaceSwipeUndo() {
        guard let restored = swipeDeleteUndoStack.popLast(), !restored.isEmpty else { return }
        triggerFeedbackIfAllowed()
        if isEngineReady, let coordinator = inputCoordinator, coordinator.hasActiveComposition {
            coordinator.clearComposition()
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isCurrentKeyboardTypeAscii ? false : coordinator.isChineseActive
            )
        }
        textDocumentProxy.insertText(restored)
    }

    private func cycleQuickRimeSlot() {
        let index = rimePackStore?.loadIndex() ?? RimePackIndex()
        let slots = index.quickSlots.isEmpty ? RimeSchemaSlot.defaultSlots : index.quickSlots
        guard !slots.isEmpty else { return }

        let currentIdx = slots.firstIndex { slot in
            switch slot {
            case let .builtin(schemaId, _):
                return loadedRimePackID == nil && loadedBuiltinSchemaId == schemaId
            case let .external(packId):
                return loadedRimePackID == packId
            }
        } ?? -1
        let nextSlot = slots[(currentIdx + 1) % slots.count]

        switch nextSlot {
        case let .builtin(schemaId, name):
            if loadedRimePackID == nil, isEngineReady, let coordinator = inputCoordinator {
                if coordinator.selectSchema(schemaId) {
                    sessionOverrideExternalPackID = nil
                    sessionOverrideBuiltinSchemaId = schemaId
                    loadedBuiltinSchemaId = schemaId
                    keyboardView?.updateComposition(
                        preedit: "",
                        candidates: [],
                        isChineseActive: isCurrentKeyboardTypeAscii ? false : coordinator.isChineseActive
                    )
                    keyboardView?.showTransientBanner("已切换：\(name)")
                }
            } else {
                sessionOverrideExternalPackID = nil
                sessionOverrideBuiltinSchemaId = schemaId
                rebuildEngineForCurrentSource(forceBundled: true)
                keyboardView?.showTransientBanner("已切换：\(name)")
            }

        case let .external(packId):
            guard let store = rimePackStore,
                  let summary = index.packs.first(where: { $0.id == packId }) else {
                keyboardView?.showTransientBanner(Self.externalRimeFallbackBanner)
                return
            }
            let packDir = store.packDirectory(id: packId)
            let fm = FileManager.default
            let valid = fm.fileExists(atPath: packDir.appendingPathComponent("default.yaml").path)
                && Self.directorySizeBytes(at: packDir, fileManager: fm) <= RimePackStore.maxCompiledPackBytes
            guard valid else {
                keyboardView?.showTransientBanner(Self.externalRimeFallbackBanner)
                return
            }
            sessionOverrideExternalPackID = packId
            sessionOverrideBuiltinSchemaId = nil
            rebuildEngineForCurrentSource(forceBundled: false)
            keyboardView?.showTransientBanner("已切换：\(summary.name)")
        }
    }

    private func handleCaptureClipboard() {
        guard hasFullAccess else {
            keyboardView?.showTransientBanner(Self.noFullAccessClipboardBanner)
            return
        }
        guard let text = UIPasteboard.general.string,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            keyboardView?.showTransientBanner("当前剪贴板无文本内容")
            return
        }
        _ = try? clipboardStore?.record(text)
        keyboardView?.clipboardEntries = clipboardStore?.loadEntries() ?? []
    }

    private func handleToggleClipboardPin(id: UUID) {
        try? clipboardStore?.togglePin(id: id)
        keyboardView?.clipboardEntries = clipboardStore?.loadEntries() ?? []
    }

    private func handleDeleteClipboardEntry(id: UUID) {
        try? clipboardStore?.delete(id: id)
        keyboardView?.clipboardEntries = clipboardStore?.loadEntries() ?? []
    }

    private func handleClearUnpinnedClipboard() {
        try? clipboardStore?.clearUnpinned()
        keyboardView?.clipboardEntries = clipboardStore?.loadEntries() ?? []
    }

    // MARK: - F12 Translation & F13 AI Writing Assistant

    private func loadAISettings() -> AISettingsConfig {
        aiSettingsStore?.load() ?? AISettingsConfig()
    }

    private func captureExplicitAIContext(maxCharacters: Int) -> String {
        if let coordinator = inputCoordinator, coordinator.hasActiveComposition, !coordinator.currentPreedit.isEmpty {
            capturedAIFromPreedit = true
            capturedAIRawSuffix = coordinator.currentPreedit
            return AIAssistService.clippedContext(coordinator.currentPreedit, maxCharacters: maxCharacters)
        }
        capturedAIFromPreedit = false
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let limit = max(AISettingsConfig.contextCharRange.lowerBound, min(maxCharacters, AISettingsConfig.contextCharRange.upperBound))
        let rawSlice = before.count > limit ? String(before.suffix(limit)) : before
        let trimmed = rawSlice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            capturedAIRawSuffix = ""
            return ""
        }
        // Keep exact suffix from the start of the trimmed content to the cursor (preserving trailing spaces/newlines for exact replacement).
        if let range = rawSlice.range(of: trimmed, options: .backwards) {
            capturedAIRawSuffix = String(rawSlice[range.lowerBound...])
        } else {
            capturedAIRawSuffix = trimmed
        }
        return trimmed
    }

    private func prepareTranslationOverlayContext() {
        let config = loadAISettings()
        let source = captureExplicitAIContext(maxCharacters: config.maxContextCharacters)
        keyboardView?.translationOverlay.resetTransientOutput()
        keyboardView?.translationOverlay.configure(
            sourceText: source,
            targetLanguage: config.targetLanguage,
            isDarkAppearance: isDarkInterface
        )
    }

    private func prepareAIAssistOverlayContext() {
        let config = loadAISettings()
        let source = captureExplicitAIContext(maxCharacters: config.maxContextCharacters)
        keyboardView?.aiAssistOverlay.resetTransientOutput()
        keyboardView?.aiAssistOverlay.configure(
            contextText: source,
            presets: config.customPrompts,
            isDarkAppearance: isDarkInterface
        )
    }

    private func saveSelectedTranslationLanguage(_ language: TranslationLanguage) {
        var config = loadAISettings()
        config.targetLanguage = language
        try? aiSettingsStore?.save(config)
    }

    private func cancelActiveAITask() {
        aiTask?.cancel()
        aiTask = nil
    }

    private func runLiveTranslation(sourceText: String, targetLanguage: TranslationLanguage) {
        cancelActiveAITask()
        let config = loadAISettings()
        let effectiveSource = sourceText.isEmpty
            ? captureExplicitAIContext(maxCharacters: config.maxContextCharacters)
            : sourceText
        let apiKey = AISecretVault.loadAIKey(rootDirectory: appGroupContainerURL)
        let fullAccess = hasFullAccess

        keyboardView?.translationOverlay.configure(
            sourceText: effectiveSource,
            targetLanguage: targetLanguage,
            isDarkAppearance: isDarkInterface
        )
        keyboardView?.translationOverlay.setLoading(true)

        aiTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await AIAssistService.translate(
                    text: effectiveSource,
                    targetLanguage: targetLanguage,
                    config: config,
                    apiKey: apiKey,
                    hasFullAccess: fullAccess
                )
                guard !Task.isCancelled else { return }
                self.keyboardView?.translationOverlay.setResult(result.outputText, engineLabel: result.engineLabel)
            } catch let aiErr as AIServiceError {
                guard !Task.isCancelled else { return }
                self.keyboardView?.translationOverlay.setError(aiErr.userMessage)
            } catch {
                guard !Task.isCancelled else { return }
                self.keyboardView?.translationOverlay.setError(error.localizedDescription)
            }
        }
    }

    private func runAIAssist(preset: AIPromptPreset, sourceText: String) {
        cancelActiveAITask()
        let config = loadAISettings()
        let effectiveSource = sourceText.isEmpty
            ? captureExplicitAIContext(maxCharacters: config.maxContextCharacters)
            : sourceText
        let apiKey = AISecretVault.loadAIKey(rootDirectory: appGroupContainerURL)
        let fullAccess = hasFullAccess

        keyboardView?.aiAssistOverlay.configure(
            contextText: effectiveSource,
            presets: config.customPrompts,
            isDarkAppearance: isDarkInterface
        )
        keyboardView?.aiAssistOverlay.setLoading(true, preset: preset)

        aiTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let result = try await AIAssistService.assist(
                    text: effectiveSource,
                    preset: preset,
                    config: config,
                    apiKey: apiKey,
                    hasFullAccess: fullAccess
                )
                guard !Task.isCancelled else { return }
                self.keyboardView?.aiAssistOverlay.setResult(result.outputText, engineLabel: result.engineLabel)
            } catch let aiErr as AIServiceError {
                guard !Task.isCancelled else { return }
                self.keyboardView?.aiAssistOverlay.setError(aiErr.userMessage)
            } catch {
                guard !Task.isCancelled else { return }
                self.keyboardView?.aiAssistOverlay.setError(error.localizedDescription)
            }
        }
    }

    private func applyAIOverlayReplacement(original: String, replacement: String) {
        cancelActiveAITask()
        triggerFeedbackIfAllowed()
        if capturedAIFromPreedit, let coordinator = inputCoordinator, coordinator.hasActiveComposition {
            coordinator.clearComposition()
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isCurrentKeyboardTypeAscii ? false : coordinator.isChineseActive
            )
            textDocumentProxy.insertText(replacement)
            capturedAIRawSuffix = ""
            capturedAIFromPreedit = false
            keyboardView?.dismissAllOverlays()
            return
        }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let targetSuffix = !capturedAIRawSuffix.isEmpty ? capturedAIRawSuffix : original
        guard !targetSuffix.isEmpty, before.hasSuffix(targetSuffix) else {
            keyboardView?.showTransientBanner("原文已变动，未覆盖原文本（可点「追加上屏」）")
            return
        }
        for _ in 0..<targetSuffix.count {
            textDocumentProxy.deleteBackward()
        }
        textDocumentProxy.insertText(replacement)
        capturedAIRawSuffix = ""
        capturedAIFromPreedit = false
        keyboardView?.dismissAllOverlays()
    }

    private func applyAIOverlayAppend(_ output: String) {
        cancelActiveAITask()
        triggerFeedbackIfAllowed()
        if let coordinator = inputCoordinator, coordinator.hasActiveComposition {
            coordinator.clearComposition()
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isCurrentKeyboardTypeAscii ? false : coordinator.isChineseActive
            )
        }
        textDocumentProxy.insertText(output)
        keyboardView?.dismissAllOverlays()
    }

    private func applyCoordinatorOutput(_ output: CoordinatorOutput) {
        if output.deleteBackwardCount > 0 {
            if output.deleteBackwardCount == 1,
               (textDocumentProxy.documentContextBeforeInput ?? "").hasSuffix(" ") {
                suppressedAutoSpaceAfterBackspace = true
            }
            for _ in 0..<output.deleteBackwardCount {
                textDocumentProxy.deleteBackward()
            }
        }
        if let text = output.textToInsert, !text.isEmpty {
            insertFormattedText(text)
            if output.cursorOffsetAfterInsert != 0 {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: output.cursorOffsetAfterInsert)
            }
        }
        if output.missingClipboardForTemplate {
            keyboardView?.showTransientBanner(Self.missingClipboardTemplateBanner)
        }
        keyboardView?.updateComposition(
            preedit: output.preedit,
            candidates: output.candidates,
            isChineseActive: isCurrentKeyboardTypeAscii ? false : output.isChineseActive,
            hasMoreCandidates: output.hasMoreCandidates
        )
    }

    // MARK: - Context, Appearance & Haptics

    private var isDarkInterface: Bool {
        switch textDocumentProxy.keyboardAppearance {
        case .dark:
            return true
        case .light:
            return false
        default:
            return traitCollection.userInterfaceStyle == .dark
        }
    }

    private var isCurrentKeyboardTypeAscii: Bool {
        if textDocumentProxy.isSecureTextEntry == true {
            return true
        }
        if let contentType = textDocumentProxy.textContentType {
            switch contentType {
            case .password, .newPassword, .oneTimeCode, .emailAddress, .URL, .username:
                return true
            default:
                break
            }
        }
        switch textDocumentProxy.keyboardType {
        case .asciiCapable,
             .URL,
             .emailAddress,
             .numbersAndPunctuation,
             .numberPad,
             .phonePad,
             .namePhonePad,
             .decimalPad,
             .asciiCapableNumberPad:
            return true
        default:
            return false
        }
    }

    private var currentKeyboardHeight: CGFloat {
        let isLandscape = traitCollection.verticalSizeClass == .compact
            || (view.bounds.width > 0 && view.bounds.width > view.bounds.height && traitCollection.userInterfaceIdiom == .phone)
        let canvasHeight = isLandscape ? currentPreset.canvas.landscapeHeight : currentPreset.canvas.portraitHeight
        let canFloat = floatingState.isEnabled && (view.bounds.width == 0 || view.bounds.width >= FloatingLayoutCalculator.minContainerWidthPt)
        let dragBarExtra: CGFloat = canFloat ? FloatingLayoutCalculator.dragBarHeightPt : 0
        return CGFloat(currentPreset.canvas.topBarHeight + canvasHeight) + dragBarExtra
    }

    private func updateHeightConstraint() {
        let target = currentKeyboardHeight
        if let heightConstraint, abs(heightConstraint.constant - target) > 0.5 {
            heightConstraint.constant = target
        }
    }

    private func syncInputContext() {
        let isAscii = isCurrentKeyboardTypeAscii
        let contextChanged = (lastIsAsciiContext != isAscii)
        lastIsAsciiContext = isAscii

        if isEngineReady, let coordinator = inputCoordinator {
            // Only clear top-bar composition when switching into/out of an ASCII field;
            // host apps often invoke textDidChange mid-composition while keyboardType is unchanged.
            if contextChanged || coordinator.isAsciiContext != isAscii {
                coordinator.setAsciiContext(isAscii)
                keyboardView?.updateComposition(
                    preedit: "",
                    candidates: [],
                    isChineseActive: isAscii ? false : coordinator.isChineseActive
                )
            }
        } else if contextChanged {
            keyboardView?.updateComposition(
                preedit: "",
                candidates: [],
                isChineseActive: isAscii ? false : desiredChineseActive
            )
        }
    }

    private func syncFeedbackView() {
        audioFeedbackView?.isSoundEnabled = hasFullAccess && currentPreset.skin.feedback.soundEnabled
    }

    private func triggerFeedbackIfAllowed() {
        guard hasFullAccess else {
            impactGenerator = nil
            impactStrength = nil
            audioFeedbackView?.isSoundEnabled = false
            return
        }
        let feedback = currentPreset.skin.feedback
        if feedback.hapticEnabled {
            if impactGenerator == nil || impactStrength != feedback.hapticStrength {
                let style: UIImpactFeedbackGenerator.FeedbackStyle = switch feedback.hapticStrength {
                case .light: .light
                case .medium: .medium
                case .heavy: .heavy
                }
                impactGenerator = UIImpactFeedbackGenerator(style: style)
                impactStrength = feedback.hapticStrength
            }
            impactGenerator?.impactOccurred()
        } else {
            impactGenerator = nil
            impactStrength = nil
        }
        let soundEnabled = feedback.soundEnabled
        audioFeedbackView?.isSoundEnabled = soundEnabled
        if soundEnabled {
            KeySoundPlayer.shared.play(feedback.soundProfile)
        }
    }
}
