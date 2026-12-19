import Foundation
import InputEngine
import KeyboardCore
import KeyboardRenderer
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
    private static let noFullAccessClipboardBanner = "请在系统设置中开启完全访问以使用剪贴板"
    private static let externalRimeFallbackBanner = "外部词库加载失败，已回退内置词库"

    private var presetStore: PresetLibraryStore?
    private var snippetStore: SnippetStore?
    private var rimePackStore: RimePackStore?
    private var clipboardStore: ClipboardHistoryStore?
    private var currentPreset: KeyboardPreset = StarterTemplates.standard26Key()
    private var availablePresets: [PresetSummary] = []
    private var oneHandedMode: OneHandedMode = .off

    private var keyboardView: FreeCanvasKeyboardView?
    private var heightConstraint: NSLayoutConstraint?

    private var inputEngine: RimeInputEngine?
    private var inputCoordinator: InputCoordinator?
    private var isEngineReady = false
    private var engineWarmupFailed = false
    private var loadedRimePackVersion: UInt64 = 0
    private var loadedRimePackID: UUID?
    private var failedExternalPackVersion: UInt64?
    private var desiredChineseActive = true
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
            presetStore = PresetLibraryStore(rootDirectory: containerURL)
            snippetStore = SnippetStore(rootDirectory: containerURL)
            rimePackStore = RimePackStore(rootDirectory: containerURL)
        }

        let appSupportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        clipboardStore = ClipboardHistoryStore(
            fileURL: appSupportDir.appendingPathComponent("clipboard_history.json", isDirectory: false)
        )

        oneHandedMode = UserDefaults.standard.string(forKey: Self.extensionOneHandedModeKey)
            .flatMap(OneHandedMode.init(rawValue:)) ?? .off

        let initial = loadInitialPreset()
        currentPreset = initial.preset
        availablePresets = initial.entries

        let canvasView = FreeCanvasKeyboardView(
            preset: currentPreset,
            activeLayer: .main,
            isDarkAppearance: isDarkInterface,
            needsInputModeSwitchKey: needsInputModeSwitchKey,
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
        canvasView.snippets = loadSnippetsReadOnly()
        canvasView.clipboardEntries = clipboardStore?.loadEntries() ?? []
        canvasView.onChangeOneHandedMode = { [weak self] mode in
            self?.setOneHandedMode(mode)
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

        syncInputContext()
        syncFeedbackView()
        startEngineWarmupIfNeeded()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshPresetFromStore()
        refreshRimePackIfNeeded()
        keyboardView?.isDarkAppearance = isDarkInterface
        keyboardView?.needsInputModeSwitchKey = needsInputModeSwitchKey
        updateHeightConstraint()
        syncInputContext()
        syncFeedbackView()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateHeightConstraint()
    }

    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        keyboardView?.isDarkAppearance = isDarkInterface
        keyboardView?.needsInputModeSwitchKey = needsInputModeSwitchKey
        syncInputContext()
        syncFeedbackView()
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
            currentPreset = resolved.preset
            keyboardView?.preset = resolved.preset
            updateHeightConstraint()
            syncFeedbackView()
        }
    }

    private func handleSelectPreset(id: UUID) {
        guard let store = presetStore, let loaded = store.loadPreset(id: id) else { return }
        UserDefaults.standard.set(id.uuidString, forKey: Self.extensionSelectedPresetIDKey)
        currentPreset = loaded
        keyboardView?.preset = loaded
        updateHeightConstraint()
        syncFeedbackView()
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

        if !forceBundled,
           let store = rimePackStore,
           let activeID = index?.activePackId,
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
                schemaId: "freekey_pinyin",
                packID: nil,
                indexVersion: version,
                isExternal: false,
                preflightFailed: true
            )
        }

        return ResolvedRimeSource(
            sharedDataDir: bundledDir,
            schemaId: "freekey_pinyin",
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
        if failedExternalPackVersion == index.version && loadedRimePackID == nil {
            return
        }
        engineWarmupTask?.cancel()
        engineWarmupTask = nil
        inputCoordinator?.clearComposition()
        inputCoordinator = nil
        inputEngine = nil
        isEngineReady = false
        engineWarmupFailed = false
        startEngineWarmupIfNeeded()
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

        engineWarmupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await engine.prepareIfNeeded()
                guard !Task.isCancelled else { return }
                self.isEngineReady = true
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
            applyCoordinatorOutput(coordinator.handle(action))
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
            applyDirectFallback(for: action)
        }
    }

    // MARK: - Key & Composition Handling

    private func handleKeyAction(_ action: KeyAction) {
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

        case .toggleLanguage:
            handleLanguageToggle()

        case .character(let value):
            handleCharacter(value)

        case .insertText, .backspace, .space, .enter:
            forwardToEngineOrQueue(action)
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

    private func handleCharacter(_ value: String) {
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
        forwardToEngineOrQueue(.character(value))
    }

    private func forwardToEngineOrQueue(_ action: KeyAction) {
        if isEngineReady, let coordinator = inputCoordinator {
            applyCoordinatorOutput(coordinator.handle(action))
            return
        }
        if engineWarmupFailed || (pendingKeyActions.isEmpty && (isCurrentKeyboardTypeAscii || !desiredChineseActive)) {
            applyDirectFallback(for: action)
            return
        }
        pendingKeyActions.append(action)
    }

    private func applyDirectFallback(for action: KeyAction) {
        switch action {
        case .character(let value), .insertText(let value):
            textDocumentProxy.insertText(value)
        case .backspace:
            textDocumentProxy.deleteBackward()
        case .space:
            textDocumentProxy.insertText(" ")
        case .enter:
            textDocumentProxy.insertText("\n")
        case .toggleLanguage:
            break
        default:
            break
        }
    }

    private func handleSelectCandidate(at index: Int) {
        guard isEngineReady, let coordinator = inputCoordinator else { return }
        triggerFeedbackIfAllowed()
        applyCoordinatorOutput(coordinator.selectCandidate(at: index))
    }

    private func handleRequestMoreCandidates() {
        guard isEngineReady, let coordinator = inputCoordinator else { return }
        applyCoordinatorOutput(coordinator.loadMoreCandidates(pageSize: 9))
    }

    private func handleCursorMove(delta: Int) {
        guard delta != 0 else { return }
        textDocumentProxy.adjustTextPosition(byCharacterOffset: delta)
    }

    private func handlePasteClipboard() {
        guard hasFullAccess else {
            keyboardView?.showTransientBanner(Self.noFullAccessClipboardBanner)
            return
        }
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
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

    private func loadSnippetsReadOnly() -> [SnippetItem] {
        guard let store = snippetStore,
              FileManager.default.fileExists(atPath: store.fileURL.path) else {
            return SnippetStore.starterItems
        }
        return store.loadAll()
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

    private func applyCoordinatorOutput(_ output: CoordinatorOutput) {
        if output.deleteBackwardCount > 0 {
            for _ in 0..<output.deleteBackwardCount {
                textDocumentProxy.deleteBackward()
            }
        }
        if let text = output.textToInsert, !text.isEmpty {
            textDocumentProxy.insertText(text)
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
        return CGFloat(currentPreset.canvas.topBarHeight + canvasHeight)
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
