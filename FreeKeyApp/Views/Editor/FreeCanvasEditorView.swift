import InputEngine
import KeyboardCore
import KeyboardRenderer
import SwiftUI
import UIKit

/// Ephemeral in-editor typing session backed by a temporary `RimeInputEngine` that never touches extension `userdb`.
@MainActor
@Observable
final class LiveTestSession {
    var text: String = ""
    var cursorOffset: Int = 0
    var preedit: String = ""
    var candidates: [CandidateItem] = []
    var hasMoreCandidates: Bool = false
    var isChineseActive: Bool = true
    var isTraditionalChinese: Bool = false
    var unicodeFontStyle: UnicodeFontStyle = .normal
    var autoSpaceBetweenCJKAndASCII: Bool = false
    var isShifted: Bool = false
    var isCapsLocked: Bool = false
    var statusText: String = "未启动"

    private var engine: RimeInputEngine?
    private var coordinator: InputCoordinator?
    private var isEngineReady = false
    private var warmupFailed = false
    private var suppressedAutoSpaceAfterBackspace = false
    private var pendingActions: [KeyAction] = []
    private var warmupTask: Task<Void, Never>?
    private var lastShiftTapTime: TimeInterval = 0
    private nonisolated let tempUserDataDir: URL

    init() {
        self.tempUserDataDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-editor-rime-\(UUID().uuidString)", isDirectory: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: tempUserDataDir)
    }

    func start(
        preferredBuiltinSchemaId: String? = nil,
        autoPairPunctuation: Bool = true,
        enableEmojiCandidates: Bool = true,
        autoSpaceBetweenCJKAndASCII: Bool = false,
        traditionalChineseEnabled: Bool = false,
        unicodeFontStyle: UnicodeFontStyle = .normal,
        fuzzyPinyin: FuzzyPinyinConfig = .none
    ) {
        self.autoSpaceBetweenCJKAndASCII = autoSpaceBetweenCJKAndASCII
        self.isTraditionalChinese = traditionalChineseEnabled
        self.unicodeFontStyle = unicodeFontStyle
        self.suppressedAutoSpaceAfterBackspace = false
        start(
            forceBundled: false,
            preferredBuiltinSchemaId: preferredBuiltinSchemaId,
            autoPairPunctuation: autoPairPunctuation,
            enableEmojiCandidates: enableEmojiCandidates,
            fuzzyPinyin: fuzzyPinyin
        )
    }

    private func start(
        forceBundled: Bool,
        preferredBuiltinSchemaId: String? = nil,
        autoPairPunctuation: Bool = true,
        enableEmojiCandidates: Bool = true,
        fuzzyPinyin: FuzzyPinyinConfig = .none
    ) {
        guard engine == nil, warmupTask == nil else { return }
        let fm = FileManager.default
        let bundledDir = Bundle.main.builtInPlugInsURL?
            .appendingPathComponent("FreeKeyExtension.appex/RimeData", isDirectory: true)

        var selectedDir: URL?
        var selectedSchema = preferredBuiltinSchemaId ?? BuiltinRimeSchema.pinyin.rawValue
        var selectedPackName: String?
        var usingExternal = false

        let rootURL = PresetGalleryStore.defaultStorageRootURL()
        let packStore = RimePackStore(rootDirectory: rootURL)
        let index = packStore.loadIndex()

        if !forceBundled, preferredBuiltinSchemaId == nil {
            if let activeID = index.activePackId,
               let summary = index.packs.first(where: { $0.id == activeID }) {
                let packDir = packStore.packDirectory(id: activeID)
                if fm.fileExists(atPath: packDir.appendingPathComponent("default.yaml").path),
                   summary.compiledSizeBytes <= RimePackStore.maxCompiledPackBytes {
                    selectedDir = packDir
                    selectedSchema = summary.schemaId
                    selectedPackName = summary.name
                    usingExternal = true
                }
            } else {
                selectedSchema = index.activeBuiltinSchemaId
            }
        }

        if selectedDir == nil,
           let bundledDir,
           fm.fileExists(atPath: bundledDir.appendingPathComponent("default.yaml").path) {
            selectedDir = bundledDir
            usingExternal = false
        }

        guard let sharedDataDir = selectedDir else {
            warmupFailed = true
            statusText = "未找到内置拼音词库，当前为直输模式"
            return
        }

        statusText = usingExternal ? "正在加载外部词库「\(selectedPackName ?? selectedSchema)」…" : "正在加载拼音引擎…"
        let config = RimeEngineConfiguration(
            sharedDataDir: sharedDataDir,
            userDataDir: tempUserDataDir,
            schemaId: selectedSchema,
            isEphemeral: true
        )
        let newEngine = RimeInputEngine(configuration: config)
        let newCoordinator = InputCoordinator(engine: newEngine)
        let phraseStore = CustomPhraseStore(rootDirectory: rootURL)
        newCoordinator.customPhrases = FileManager.default.fileExists(atPath: phraseStore.fileURL.path)
            ? phraseStore.loadAll()
            : CustomPhraseStore.starterItems
        newCoordinator.autoPairPunctuation = autoPairPunctuation
        newCoordinator.enableEmojiCandidates = enableEmojiCandidates
        newCoordinator.traditionalChineseEnabled = isTraditionalChinese
        newCoordinator.unicodeFontStyle = unicodeFontStyle
        newCoordinator.fuzzyPinyin = fuzzyPinyin
        newCoordinator.isChineseActive = isChineseActive
        engine = newEngine
        coordinator = newCoordinator

        warmupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await newEngine.prepareIfNeeded()
                guard !Task.isCancelled else { return }
                self.isEngineReady = true
                newCoordinator.fuzzyPinyin = fuzzyPinyin
                if usingExternal {
                    self.statusText = "外部词库「\(selectedPackName ?? selectedSchema)」已就绪（试打不影响系统词库）"
                } else {
                    self.statusText = "临时拼音引擎已就绪（不影响系统词库）"
                }
                self.drainPendingActions()
                self.warmupTask = nil
            } catch {
                guard !Task.isCancelled else { return }
                self.warmupTask = nil
                if usingExternal {
                    self.coordinator = nil
                    self.engine = nil
                    self.isEngineReady = false
                    self.start(
                        forceBundled: true,
                        preferredBuiltinSchemaId: preferredBuiltinSchemaId,
                        autoPairPunctuation: autoPairPunctuation,
                        enableEmojiCandidates: enableEmojiCandidates,
                        fuzzyPinyin: fuzzyPinyin
                    )
                } else {
                    self.warmupFailed = true
                    self.statusText = "拼音引擎加载失败，当前为直输模式"
                    self.drainPendingActionsAsDirectFallback()
                }
            }
        }
    }

    func stop() {
        warmupTask?.cancel()
        warmupTask = nil
        coordinator?.clearComposition()
        preedit = ""
        candidates = []
        hasMoreCandidates = false
        pendingActions.removeAll()
        isEngineReady = false
        warmupFailed = false
        coordinator = nil
        engine = nil
        statusText = "未启动"
    }

    func clearText() {
        coordinator?.clearComposition()
        text = ""
        cursorOffset = 0
        preedit = ""
        candidates = []
        hasMoreCandidates = false
        pendingActions.removeAll()
    }

    func handleKeyAction(
        _ action: KeyAction,
        onSwitchLayer: (LayerId) -> Void,
        onDismiss: () -> Void
    ) {
        switch action {
        case .switchLayer(let layer):
            onSwitchLayer(layer)
        case .dismissKeyboard:
            onDismiss()
        case .nextKeyboard, .switchPreset, .toggleOneHanded, .openSnippets,
             .openClipboardHistory, .openEmojiPanel, .cycleInputSchema, .toggleTrackpad,
             .openTextEditPanel, .toggleFloatingMode, .openTranslationPanel, .openAIAssistPanel:
            break
        case .toggleTraditionalChinese:
            isTraditionalChinese.toggle()
            coordinator?.traditionalChineseEnabled = isTraditionalChinese
        case .cycleUnicodeFontStyle:
            unicodeFontStyle = unicodeFontStyle.nextCycled
            coordinator?.unicodeFontStyle = unicodeFontStyle
        case .shift:
            handleShiftTap()
        case .moveCursor(let delta):
            moveCursor(delta: delta)
        case .pasteClipboard:
            if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                forwardToEngineOrQueue(.insertText(pasted))
            }
        case .toggleLanguage:
            if isEngineReady, let coordinator {
                apply(coordinator.handle(.toggleLanguage))
            } else {
                isChineseActive.toggle()
                if !warmupFailed {
                    pendingActions.append(.toggleLanguage)
                }
            }
        case .character(let value):
            let shouldUppercase = (isShifted || isCapsLocked)
                && value.count == 1
                && (value.first?.isASCII == true)
                && (value.first?.isLetter == true)
            if shouldUppercase {
                if isShifted && !isCapsLocked {
                    isShifted = false
                }
                forwardToEngineOrQueue(.insertText(value.uppercased()))
            } else {
                forwardToEngineOrQueue(.character(value))
            }
        case .macro(let steps):
            if isEngineReady, let coordinator {
                apply(coordinator.handle(.macro(steps)))
            }
            let plan = MacroExecutor.buildPlan(
                steps: steps,
                clipboardTextProvider: { UIPasteboard.general.string }
            )
            for op in plan.operations {
                switch op {
                case let .insertText(value):
                    insertAtCursor(value)
                case let .deleteBackward(count):
                    deleteBeforeCursor(count: count)
                case let .moveCursor(delta):
                    moveCursor(delta: delta)
                }
            }
        case .insertText, .backspace, .space, .enter:
            forwardToEngineOrQueue(action)
        }
    }

    func selectCandidate(at index: Int) {
        guard isEngineReady, let coordinator else { return }
        apply(coordinator.selectCandidate(at: index))
    }

    func selectCandidateCharacter(at index: Int, pickFirst: Bool) {
        guard isEngineReady, let coordinator else { return }
        apply(coordinator.selectCandidateCharacter(at: index, pickFirst: pickFirst))
    }

    func deleteCandidate(at index: Int) {
        guard isEngineReady, let coordinator else { return }
        apply(coordinator.deleteCandidate(at: index))
    }

    func loadMoreCandidates() {
        guard isEngineReady, let coordinator else { return }
        apply(coordinator.loadMoreCandidates(pageSize: 9))
    }

    func moveCursor(delta: Int) {
        cursorOffset = max(0, min(text.count, cursorOffset + delta))
    }

    func moveCursorVertical(steps: Int) {
        guard steps != 0 else { return }
        let direction: TrackpadVerticalDirection = steps < 0 ? .up : .down
        for _ in 0..<abs(steps) {
            let clamped = max(0, min(text.count, cursorOffset))
            let splitIdx = text.index(text.startIndex, offsetBy: clamped)
            let before = String(text[..<splitIdx])
            let after = String(text[splitIdx...])
            let offset = TrackpadLineNavigator.characterOffset(
                direction: direction,
                beforeCursor: before,
                afterCursor: after
            )
            guard offset != 0 else { break }
            moveCursor(delta: offset)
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
    }

    private func forwardToEngineOrQueue(_ action: KeyAction) {
        if isEngineReady, let coordinator {
            apply(coordinator.handle(action))
            return
        }
        if warmupFailed || (pendingActions.isEmpty && !isChineseActive) {
            applyDirectFallback(for: action)
            return
        }
        pendingActions.append(action)
    }

    private func drainPendingActions() {
        guard let coordinator else { return }
        let queued = pendingActions
        pendingActions.removeAll()
        // Derive starting language from final UI state so clearText() dropping a queued toggle stays in sync.
        let toggleCount = queued.reduce(0) { $0 + ($1 == .toggleLanguage ? 1 : 0) }
        coordinator.isChineseActive = toggleCount.isMultiple(of: 2) ? isChineseActive : !isChineseActive
        for action in queued {
            apply(coordinator.handle(action))
        }
    }

    private func drainPendingActionsAsDirectFallback() {
        let queued = pendingActions
        pendingActions.removeAll()
        for action in queued {
            applyDirectFallback(for: action)
        }
    }

    private func applyDirectFallback(for action: KeyAction) {
        switch action {
        case .character(let value), .insertText(let value):
            let styled = UnicodeStyleTransformer.transform(value, style: unicodeFontStyle, isAsciiContext: false)
            insertAtCursor(styled)
        case .space:
            suppressedAutoSpaceAfterBackspace = false
            insertAtCursor(" ", allowAutoSpace: false)
        case .enter:
            suppressedAutoSpaceAfterBackspace = false
            insertAtCursor("\n", allowAutoSpace: false)
        case .backspace:
            deleteBeforeCursor(count: 1)
        default:
            break
        }
    }

    private func apply(_ output: CoordinatorOutput) {
        if output.deleteBackwardCount > 0 {
            deleteBeforeCursor(count: output.deleteBackwardCount)
        }
        if let inserted = output.textToInsert, !inserted.isEmpty {
            insertAtCursor(inserted)
            if output.cursorOffsetAfterInsert != 0 {
                moveCursor(delta: output.cursorOffsetAfterInsert)
            }
        }
        preedit = output.preedit
        candidates = output.candidates
        hasMoreCandidates = output.hasMoreCandidates
        isChineseActive = output.isChineseActive
    }

    private func insertAtCursor(_ value: String, allowAutoSpace: Bool = true) {
        let clamped = max(0, min(text.count, cursorOffset))
        let index = text.index(text.startIndex, offsetBy: clamped)
        let preceding = String(text[..<index])
        let formatted: String
        if allowAutoSpace && autoSpaceBetweenCJKAndASCII {
            formatted = AutoSpacingFormatter.formatInsertion(
                beforeContext: preceding,
                inserting: value,
                enabled: true,
                isAsciiContext: false,
                suppressedAfterBackspace: suppressedAutoSpaceAfterBackspace
            )
        } else {
            formatted = value
        }
        suppressedAutoSpaceAfterBackspace = false
        text.insert(contentsOf: formatted, at: index)
        cursorOffset = clamped + formatted.count
    }

    private func deleteBeforeCursor(count: Int) {
        guard count > 0, cursorOffset > 0 else { return }
        let endOffset = max(0, min(text.count, cursorOffset))
        let startOffset = max(0, endOffset - count)
        let start = text.index(text.startIndex, offsetBy: startOffset)
        let end = text.index(text.startIndex, offsetBy: endOffset)
        let removed = String(text[start..<end])
        if count == 1 && removed == " " {
            suppressedAutoSpaceAfterBackspace = true
        }
        text.removeSubrange(start..<end)
        cursorOffset = startOffset
    }
}

/// Complete WYSIWYG free-canvas DIY editor with top toolbar, multi-select batch align/distribute,
/// interactive/edit canvas, heatmap visualization, and 3-tab property drawer.
struct FreeCanvasEditorView: View {
    let store: PresetGalleryStore

    @State private var viewModel: EditorViewModel
    @State private var testSession = LiveTestSession()
    @State private var workspaceWidth: CGFloat = 0
    @Environment(\.dismiss) private var dismiss

    init(preset: KeyboardPreset, store: PresetGalleryStore) {
        self.store = store
        _viewModel = State(
            initialValue: EditorViewModel(
                preset: preset,
                assetURLProvider: { [store] presetId, assetName in
                    store.assetURL(presetId: presetId, assetName: assetName)
                }
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            editorTopToolbar
            Divider()

            if !viewModel.isTestMode && viewModel.isMultiSelectMode {
                multiSelectToolbar
                Divider()
            }

            if viewModel.isTestMode {
                liveTestHeader
            }

            canvasWorkspace
                .frame(maxWidth: .infinity)
                .background(Color(.systemGroupedBackground))

            if !viewModel.isTestMode {
                Divider()
                inspectorDrawer
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.systemGroupedBackground))
            } else {
                Spacer(minLength: 0)
                    .background(Color(.systemGroupedBackground))
            }
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: viewModel.isTestMode) { _, enteringTest in
            if enteringTest {
                viewModel.endKeyTransform()
                viewModel.endBatchEdit()
                testSession.start(
                    preferredBuiltinSchemaId: viewModel.draft.canvas.defaultSchemaId,
                    autoPairPunctuation: viewModel.draft.canvas.autoPairPunctuation,
                    enableEmojiCandidates: viewModel.draft.canvas.enableEmojiCandidates,
                    autoSpaceBetweenCJKAndASCII: viewModel.draft.canvas.autoSpaceBetweenCJKAndASCII,
                    traditionalChineseEnabled: viewModel.draft.canvas.traditionalChineseEnabled,
                    unicodeFontStyle: viewModel.draft.canvas.unicodeFontStyle,
                    fuzzyPinyin: viewModel.draft.canvas.fuzzyPinyin
                )
            } else {
                testSession.stop()
                viewModel.reloadHeatmap()
            }
        }
        .onDisappear {
            testSession.stop()
        }
        .alert(
            "提示",
            isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { presented in
                    if !presented { viewModel.errorMessage = nil }
                }
            )
        ) {
            Button("确定", role: .cancel) {
                viewModel.errorMessage = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .alert(
            "完成",
            isPresented: Binding(
                get: { viewModel.infoMessage != nil },
                set: { presented in
                    if !presented { viewModel.infoMessage = nil }
                }
            )
        ) {
            Button("确定", role: .cancel) {
                viewModel.infoMessage = nil
            }
        } message: {
            Text(viewModel.infoMessage ?? "")
        }
    }

    // MARK: - Top Toolbar

    private var editorTopToolbar: some View {
        HStack(spacing: 6) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 30, height: 32)
            }
            .accessibilityLabel("返回")

            Button {
                viewModel.undo()
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .frame(width: 28, height: 32)
            }
            .disabled(!viewModel.canUndo || viewModel.isTestMode)
            .accessibilityLabel("撤销")

            Button {
                viewModel.redo()
            } label: {
                Image(systemName: "arrow.uturn.forward")
                    .frame(width: 28, height: 32)
            }
            .disabled(!viewModel.canRedo || viewModel.isTestMode)
            .accessibilityLabel("重做")

            Button {
                viewModel.magneticSnapEnabled.toggle()
            } label: {
                Image(systemName: viewModel.magneticSnapEnabled ? "magnet.fill" : "magnet")
                    .foregroundStyle(viewModel.magneticSnapEnabled ? Color.cyan : Color.secondary)
                    .frame(width: 28, height: 32)
            }
            .disabled(viewModel.isTestMode)
            .accessibilityLabel(viewModel.magneticSnapEnabled ? "关闭磁吸" : "开启磁吸")

            Button {
                viewModel.isMultiSelectMode.toggle()
            } label: {
                Text("多选")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(viewModel.isMultiSelectMode ? .cyan : .secondary)
            .controlSize(.small)
            .disabled(viewModel.isTestMode)

            Spacer(minLength: 4)

            Button {
                viewModel.isTestMode.toggle()
            } label: {
                Label(
                    viewModel.isTestMode ? "编辑" : "试打",
                    systemImage: viewModel.isTestMode ? "pencil.and.ruler" : "keyboard"
                )
                .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(viewModel.isTestMode ? .orange : .accentColor)
            .controlSize(.small)

            Button {
                saveAndApply()
            } label: {
                Text("保存并应用")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    // MARK: - Multi-Select Align & Distribute Bar

    private var multiSelectToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("已选 \(viewModel.selectedKeyIDs.count) 键")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 4)

                Button("全选") { viewModel.selectAllKeysInActiveLayer() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                Button("清空") { viewModel.clearMultiSelection() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(viewModel.selectedKeyIDs.isEmpty)

                if viewModel.selectedKeyIDs.count >= 2 {
                    Divider().frame(height: 16)

                    Button("左对齐") { viewModel.alignSelectedKeys(.left) }
                    Button("水平居中") { viewModel.alignSelectedKeys(.centerX) }
                    Button("右对齐") { viewModel.alignSelectedKeys(.right) }
                    Button("顶对齐") { viewModel.alignSelectedKeys(.top) }
                    Button("垂直居中") { viewModel.alignSelectedKeys(.centerY) }
                    Button("底对齐") { viewModel.alignSelectedKeys(.bottom) }

                    Divider().frame(height: 16)

                    Button("水平均分") { viewModel.distributeSelectedKeys(.horizontal) }
                        .disabled(viewModel.selectedKeyIDs.count < 3)
                    Button("垂直均分") { viewModel.distributeSelectedKeys(.vertical) }
                        .disabled(viewModel.selectedKeyIDs.count < 3)
                    Button("同宽") { viewModel.distributeSelectedKeys(.equalWidth) }
                    Button("同高") { viewModel.distributeSelectedKeys(.equalHeight) }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .font(.caption2)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(Color(.secondarySystemBackground))
    }

    // MARK: - Live Test Header

    private var liveTestHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("实时试打区")
                    .font(.headline)
                Spacer()
                Button("清空", role: .destructive) {
                    testSession.clearText()
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            ScrollView {
                Text(attributedTestBuffer)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(minHeight: 88, maxHeight: 140)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            }

            HStack {
                Text(testSession.statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(testSession.isChineseActive ? "中文" : "英文")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tint)
            }
        }
        .padding(14)
        .background(Color(.systemGroupedBackground))
    }

    private var attributedTestBuffer: AttributedString {
        let clamped = max(0, min(testSession.text.count, testSession.cursorOffset))
        let splitIdx = testSession.text.index(testSession.text.startIndex, offsetBy: clamped)
        let prefix = String(testSession.text[..<splitIdx])
        let suffix = String(testSession.text[splitIdx...])

        var result = AttributedString(prefix)
        var cursor = AttributedString("▏")
        cursor.foregroundColor = .accentColor
        result.append(cursor)
        result.append(AttributedString(suffix))
        if testSession.text.isEmpty {
            var hint = AttributedString(" 点击下方键盘试打中文拼音或测试手势…")
            hint.foregroundColor = .secondary
            result.append(hint)
        }
        return result
    }

    // MARK: - WYSIWYG Canvas Workspace

    private var canvasWorkspace: some View {
        let topBarHeight = CGFloat(viewModel.draft.canvas.topBarHeight)
        let keyAreaHeight = CGFloat(
            viewModel.isLandscapePreview
                ? viewModel.draft.canvas.landscapeHeight
                : viewModel.draft.canvas.portraitHeight
        )
        let virtualTotalHeight = topBarHeight + keyAreaHeight

        return GeometryReader { proxy in
            let containerWidth = max(300, proxy.size.width)
            let virtualWidth: CGFloat = viewModel.isLandscapePreview
                ? 680
                : min(containerWidth - 16, 430)
            let maxFitWidth = max(1, containerWidth - 16)
            let scale = min(1.0, maxFitWidth / max(1, virtualWidth))
            let scaledWidth = virtualWidth * scale
            let scaledHeight = virtualTotalHeight * scale

            ZStack {
                ZStack(alignment: .topLeading) {
                    KeyboardRendererRepresentable(
                        preset: viewModel.draft,
                        activeLayer: viewModel.activeLayer,
                        isDarkAppearance: viewModel.isPreviewDark,
                        renderMode: viewModel.isTestMode ? .interactive : .editorPreview,
                        isShifted: viewModel.isTestMode ? testSession.isShifted : false,
                        isCapsLocked: viewModel.isTestMode ? testSession.isCapsLocked : false,
                        preedit: viewModel.isTestMode ? testSession.preedit : "",
                        candidates: viewModel.isTestMode ? testSession.candidates : [],
                        hasMoreCandidates: viewModel.isTestMode ? testSession.hasMoreCandidates : false,
                        isChineseActive: viewModel.isTestMode ? testSession.isChineseActive : true,
                        isTraditionalChinese: viewModel.isTestMode ? testSession.isTraditionalChinese : viewModel.draft.canvas.traditionalChineseEnabled,
                        unicodeFontStyle: viewModel.isTestMode ? testSession.unicodeFontStyle : viewModel.draft.canvas.unicodeFontStyle,
                        assetResolver: { assetName in
                            viewModel.assetURL(for: assetName)
                        },
                        onKeyAction: { action in
                            testSession.handleKeyAction(
                                action,
                                onSwitchLayer: { viewModel.selectLayer($0) },
                                onDismiss: { viewModel.isTestMode = false }
                            )
                        },
                        onSelectCandidate: { index in
                            testSession.selectCandidate(at: index)
                        },
                        onSelectCandidateCharacter: { index, pickFirst in
                            testSession.selectCandidateCharacter(at: index, pickFirst: pickFirst)
                        },
                        onDeleteCandidate: { index in
                            testSession.deleteCandidate(at: index)
                        },
                        onRequestMoreCandidates: {
                            testSession.loadMoreCandidates()
                        },
                        onCursorMove: { delta in
                            testSession.moveCursor(delta: delta)
                        },
                        onMoveCursorVertical: { steps in
                            testSession.moveCursorVertical(steps: steps)
                        },
                        onTouchSample: { keyId, dx, dy in
                            viewModel.recordLiveTestTouchSample(keyId: keyId, dx: dx, dy: dy)
                        }
                    )
                    .frame(width: virtualWidth, height: virtualTotalHeight)

                    if !viewModel.isTestMode {
                        CanvasEditOverlay(
                            viewModel: viewModel,
                            canvasSize: CGSize(width: virtualWidth, height: keyAreaHeight)
                        )
                        .frame(width: virtualWidth, height: keyAreaHeight)
                        .offset(y: topBarHeight)
                    }
                }
                .frame(width: virtualWidth, height: virtualTotalHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                }
                .scaleEffect(scale)
                .frame(width: scaledWidth, height: scaledHeight)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { newWidth in
            workspaceWidth = newWidth
        }
        .frame(height: canvasWorkspaceHeight(for: virtualTotalHeight))
    }

    private func canvasWorkspaceHeight(for virtualTotalHeight: CGFloat) -> CGFloat {
        if viewModel.isLandscapePreview {
            let containerWidth = max(300, workspaceWidth > 0 ? workspaceWidth : 393)
            let availableWidth = max(1, containerWidth - 16)
            let scale = min(1.0, availableWidth / 680.0)
            return max(170, virtualTotalHeight * scale + 24)
        }
        return virtualTotalHeight + 20
    }

    // MARK: - Bottom Inspector Drawer

    private var inspectorDrawer: some View {
        VStack(spacing: 0) {
            Picker("属性面板", selection: $viewModel.inspectorTab) {
                ForEach(EditorInspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 6)

            ScrollView {
                switch viewModel.inspectorTab {
                case .key:
                    KeyInspectorPanel(viewModel: viewModel)
                case .skin:
                    SkinInspectorPanel(viewModel: viewModel)
                case .canvas:
                    CanvasInspectorPanel(viewModel: viewModel)
                }
            }
        }
    }

    // MARK: - Save & Apply

    private func saveAndApply() {
        viewModel.endKeyTransform()
        viewModel.endBatchEdit()
        let assets = viewModel.assetsToPersist()
        var finalPreset = viewModel.draft
        finalPreset.updatedAt = Date()
        store.saveAndSync(finalPreset, assets: assets)
        if let err = store.lastErrorMessage {
            viewModel.errorMessage = err
            return
        }
        store.apply(id: finalPreset.id)
        if let err = store.lastErrorMessage {
            viewModel.errorMessage = err
            return
        }
        dismiss()
    }
}

/// Transparent gesture layer above `keyAreaFrame` providing tap-to-select, multi-select outlines,
/// drag-to-move, 8-handle resize, cyan alignment guides, orange overlap outlines, and heatmap vectors.
private struct CanvasEditOverlay: View {
    private static let canvasCoordinateSpace = "freekeyCanvas"

    @Bindable var viewModel: EditorViewModel
    let canvasSize: CGSize
    @GestureState private var isDraggingKey = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            viewModel.selectKey(at: value.location, in: canvasSize)
                        }
                )

            // Alignment guide lines (cyan).
            ForEach(Array(viewModel.alignmentGuides.enumerated()), id: \.offset) { _, guide in
                switch guide.axis {
                case .vertical:
                    Path { path in
                        let x = CGFloat(guide.position) * canvasSize.width
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: canvasSize.height))
                    }
                    .stroke(Color.cyan, lineWidth: 1.2)
                    .allowsHitTesting(false)
                case .horizontal:
                    Path { path in
                        let y = CGFloat(guide.position) * canvasSize.height
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: canvasSize.width, y: y))
                    }
                    .stroke(Color.cyan, lineWidth: 1.2)
                    .allowsHitTesting(false)
                }
            }

            // Optional local touch-offset heatmap overlay (center-to-landing vector + warm dot).
            if viewModel.showHeatmapOverlay {
                let statsByKey = Dictionary(
                    viewModel.activeLayerHeatmapStats.map { ($0.keyId, $0) },
                    uniquingKeysWith: { first, _ in first }
                )
                ForEach(viewModel.currentLayerKeys) { key in
                    if let stat = statsByKey[key.id], stat.sampleCount > 0 {
                        let rect = denormalizedRect(key.frame)
                        let center = CGPoint(x: rect.midX, y: rect.midY)
                        let landing = CGPoint(
                            x: rect.midX + CGFloat(stat.meanDxNormalized) * rect.width,
                            y: rect.midY + CGFloat(stat.meanDyNormalized) * rect.height
                        )
                        Path { path in
                            path.move(to: center)
                            path.addLine(to: landing)
                        }
                        .stroke(Color.red.opacity(0.8), lineWidth: 1.8)
                        .allowsHitTesting(false)

                        Circle()
                            .fill(Color.orange.opacity(0.85))
                            .overlay {
                                Circle().stroke(Color.red, lineWidth: 1)
                            }
                            .frame(width: 8, height: 8)
                            .position(landing)
                            .allowsHitTesting(false)
                    }
                }
            }

            // Overlap warning outlines (orange).
            ForEach(viewModel.currentLayerKeys.filter { viewModel.overlappingKeyIDs.contains($0.id) }) { key in
                let rect = denormalizedRect(key.frame)
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.orange, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .allowsHitTesting(false)
            }

            // Multi-select highlights.
            if viewModel.isMultiSelectMode {
                ForEach(viewModel.currentLayerKeys.filter { viewModel.selectedKeyIDs.contains($0.id) }) { key in
                    let rect = denormalizedRect(key.frame)
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.cyan.opacity(0.14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.cyan, lineWidth: 2)
                        }
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                        .allowsHitTesting(false)
                }
            }

            // Single-selection box + drag body + 8 resize handles.
            if !viewModel.isMultiSelectMode, let selected = viewModel.selectedKey {
                let rect = denormalizedRect(selected.frame)
                let borderColor: Color = viewModel.overlappingKeyIDs.isEmpty ? .cyan : .orange

                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.cyan.opacity(0.08))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(borderColor, lineWidth: 2)
                    }
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .updating($isDraggingKey) { _, state, _ in
                                state = true
                            }
                            .onChanged { value in
                                viewModel.beginKeyTransform()
                                viewModel.moveSelectedKey(translation: value.translation, canvasSize: canvasSize)
                            }
                            .onEnded { _ in
                                viewModel.endKeyTransform()
                            }
                            .exclusively(
                                before: SpatialTapGesture(coordinateSpace: .named(Self.canvasCoordinateSpace))
                                    .onEnded { value in
                                        viewModel.selectKey(at: value.location, in: canvasSize)
                                    }
                            )
                    )

                ForEach(ResizeHandle.allCases, id: \.self) { handle in
                    let point = handlePosition(handle, in: rect)
                    Circle()
                        .fill(Color.white)
                        .overlay {
                            Circle().stroke(borderColor, lineWidth: 1.5)
                        }
                        .frame(width: 10, height: 10)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                        .position(point)
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 0)
                                .updating($isDraggingKey) { _, state, _ in
                                    state = true
                                }
                                .onChanged { value in
                                    viewModel.beginKeyTransform()
                                    viewModel.resizeSelectedKey(
                                        handle: handle,
                                        translation: value.translation,
                                        canvasSize: canvasSize
                                    )
                                }
                                .onEnded { _ in
                                    viewModel.endKeyTransform()
                                }
                        )
                }
            }
        }
        .coordinateSpace(name: Self.canvasCoordinateSpace)
        .onChange(of: isDraggingKey) { _, dragging in
            if !dragging {
                viewModel.endKeyTransform()
            }
        }
    }

    private func denormalizedRect(_ frame: NormalizedRect) -> CGRect {
        CGRect(
            x: CGFloat(frame.x) * canvasSize.width,
            y: CGFloat(frame.y) * canvasSize.height,
            width: CGFloat(frame.width) * canvasSize.width,
            height: CGFloat(frame.height) * canvasSize.height
        )
    }

    private func handlePosition(_ handle: ResizeHandle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }
}
