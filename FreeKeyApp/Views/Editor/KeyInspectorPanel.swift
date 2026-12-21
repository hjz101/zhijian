import KeyboardCore
import PhotosUI
import SwiftUI

/// Property inspector for the selected key: labels, SF Symbol icons, 4-way gestures,
/// long-press candidate bubbles, z-order, and per-key style/shape/texture overrides.
struct KeyInspectorPanel: View {
    private static let quickSymbols = [
        "delete.left", "return", "globe", "hand.draw",
        "face.smiling", "doc.on.clipboard", "sparkles", "space",
    ]

    private static let candidatePresets: [(title: String, items: [String])] = [
        ("标点变体", ["。", "，", "？", "！", "；", "："]),
        ("拼音声调", ["ā", "á", "ǎ", "à"]),
        ("货币符号", ["¥", "$", "€", "£"]),
    ]

    @Bindable var viewModel: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let key = viewModel.selectedKey {
                actionToolbar

                GroupBox("基础属性") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("主标签")
                                .font(.subheadline)
                                .frame(width: 60, alignment: .leading)
                            TextField(
                                "按键文字",
                                text: Binding(
                                    get: { key.label },
                                    set: { newValue in
                                        viewModel.updateSelectedKey { $0.label = newValue }
                                    }
                                )
                            )
                            .textFieldStyle(.roundedBorder)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("图标")
                                    .font(.subheadline)
                                    .frame(width: 60, alignment: .leading)
                                TextField(
                                    "SF Symbol 名称（可选）",
                                    text: Binding(
                                        get: { key.symbolName ?? "" },
                                        set: { newValue in
                                            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                            viewModel.updateSelectedKey {
                                                $0.symbolName = trimmed.isEmpty ? nil : trimmed
                                            }
                                        }
                                    )
                                )
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                                if key.symbolName != nil {
                                    Button("清除") {
                                        viewModel.updateSelectedKey { $0.symbolName = nil }
                                    }
                                    .font(.caption)
                                    .buttonStyle(.borderless)
                                }
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(Self.quickSymbols, id: \.self) { symbol in
                                        Button {
                                            viewModel.updateSelectedKey { $0.symbolName = symbol }
                                        } label: {
                                            Image(systemName: symbol)
                                                .font(.caption)
                                                .frame(width: 28, height: 24)
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(key.symbolName == symbol ? .accentColor : .secondary)
                                        .controlSize(.mini)
                                    }
                                }
                            }
                        }

                        KeyActionEditor(
                            title: "主动作",
                            action: Binding(
                                get: { key.primaryAction },
                                set: { newAction in
                                    viewModel.updateSelectedKey { $0.primaryAction = newAction }
                                }
                            )
                        )

                        Text("图层顺序 zIndex：\(key.zIndex)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                DisclosureGroup("手势动作（四向划动 / 长按 / 多候选）") {
                    VStack(alignment: .leading, spacing: 12) {
                        OptionalGestureEditor(
                            title: "上划",
                            label: key.swipeUpLabel,
                            action: key.swipeUpAction,
                            onLabelChange: { text in
                                viewModel.updateSelectedKey {
                                    $0.swipeUpLabel = text.isEmpty ? nil : text
                                }
                            },
                            onActionChange: { action in
                                viewModel.updateSelectedKey { $0.swipeUpAction = action }
                            }
                        )

                        Divider()

                        OptionalGestureEditor(
                            title: "下划",
                            label: key.swipeDownLabel,
                            action: key.swipeDownAction,
                            onLabelChange: { text in
                                viewModel.updateSelectedKey {
                                    $0.swipeDownLabel = text.isEmpty ? nil : text
                                }
                            },
                            onActionChange: { action in
                                viewModel.updateSelectedKey { $0.swipeDownAction = action }
                            }
                        )

                        Divider()

                        OptionalGestureEditor(
                            title: "左划",
                            label: key.swipeLeftLabel,
                            action: key.swipeLeftAction,
                            onLabelChange: { text in
                                viewModel.updateSelectedKey {
                                    $0.swipeLeftLabel = text.isEmpty ? nil : text
                                }
                            },
                            onActionChange: { action in
                                viewModel.updateSelectedKey { $0.swipeLeftAction = action }
                            }
                        )

                        Divider()

                        OptionalGestureEditor(
                            title: "右划",
                            label: key.swipeRightLabel,
                            action: key.swipeRightAction,
                            onLabelChange: { text in
                                viewModel.updateSelectedKey {
                                    $0.swipeRightLabel = text.isEmpty ? nil : text
                                }
                            },
                            onActionChange: { action in
                                viewModel.updateSelectedKey { $0.swipeRightAction = action }
                            }
                        )

                        Divider()

                        OptionalGestureEditor(
                            title: "长按",
                            label: nil,
                            showsLabelField: false,
                            action: key.longPressAction,
                            onLabelChange: { _ in },
                            onActionChange: { action in
                                viewModel.updateSelectedKey { $0.longPressAction = action }
                            }
                        )

                        Divider()

                        longPressCandidatesEditor(for: key)
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                DisclosureGroup("单键样式覆写（含形状与贴图）") {
                    StyleOverrideEditor(
                        viewModel: viewModel,
                        override: key.styleOverride,
                        baseStyle: viewModel.activePalette.keyStyle
                    )
                    .padding(.top, 8)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "hand.tap")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text("点选画布上的按键即可编辑标签、图标、四向手势与外观")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        viewModel.addCustomKey()
                    } label: {
                        Label("新增自定义按键", systemImage: "plus.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func longPressCandidatesEditor(for key: CanvasKeySpec) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("长按多候选气泡（最多 10 项）")
                    .font(.subheadline.weight(.medium))
                Spacer()
                if let items = key.longPressCandidates, !items.isEmpty {
                    Button("清除") {
                        viewModel.updateSelectedKey { $0.longPressCandidates = nil }
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }

            TextField(
                "用空格分隔，如：。 ， ？ ！",
                text: Binding(
                    get: { (key.longPressCandidates ?? []).joined(separator: " ") },
                    set: { raw in
                        let parsed = raw
                            .split(whereSeparator: { $0.isWhitespace })
                            .map(String.init)
                        viewModel.updateSelectedKey {
                            $0.longPressCandidates = parsed.isEmpty ? nil : parsed
                        }
                    }
                )
            )
            .textFieldStyle(.roundedBorder)

            Text("配置长按多候选后，长按该键将优先弹出多候选气泡（覆盖单步长按动作）。")
                .font(.caption2)
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.candidatePresets, id: \.title) { preset in
                        Button(preset.title) {
                            viewModel.updateSelectedKey { $0.longPressCandidates = preset.items }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
    }

    private var actionToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    viewModel.addCustomKey()
                } label: {
                    Label("新增", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.duplicateSelectedKey()
                } label: {
                    Label("复制", systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.bringSelectedKeyToFront()
                } label: {
                    Label("置顶", systemImage: "square.3.layers.3d.top.filled")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.sendSelectedKeyToBack()
                } label: {
                    Label("置底", systemImage: "square.3.layers.3d.bottom.filled")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(role: .destructive) {
                    viewModel.deleteSelectedKey()
                } label: {
                    Label("删除", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}

private struct StyleOverrideEditor: View {
    @Bindable var viewModel: EditorViewModel
    let override: KeyStyleOverride?
    let baseStyle: KeyStyle
    @State private var selectedTextureItem: PhotosPickerItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("按键形状")
                    .font(.subheadline)
                Spacer()
                Picker(
                    "按键形状",
                    selection: Binding(
                        get: { override?.keyShape },
                        set: { shape in updateOverride { $0.keyShape = shape } }
                    )
                ) {
                    Text("继承全局").tag(KeyShape?.none)
                    Text("圆角矩形").tag(KeyShape?.some(.roundedRect))
                    Text("胶囊").tag(KeyShape?.some(.capsule))
                    Text("圆形").tag(KeyShape?.some(.circle))
                }
                .pickerStyle(.menu)
            }

            HStack {
                Text("键帽贴图")
                    .font(.subheadline)
                Spacer()
                if let tex = override?.textureAssetName, !tex.isEmpty {
                    Text("已设置")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("清除") {
                        updateOverride { $0.textureAssetName = nil }
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
                PhotosPicker(selection: $selectedTextureItem, matching: .images) {
                    Text(override?.textureAssetName == nil ? "选择贴图" : "更换")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            optionalColorRow(
                title: "填充色",
                value: override?.fillColor,
                fallbackHex: baseStyle.fillColor,
                apply: { hex in updateOverride { $0.fillColor = hex } }
            )
            optionalColorRow(
                title: "按下色",
                value: override?.pressedFillColor,
                fallbackHex: baseStyle.pressedFillColor,
                apply: { hex in updateOverride { $0.pressedFillColor = hex } }
            )
            optionalColorRow(
                title: "文字色",
                value: override?.textColor,
                fallbackHex: baseStyle.textColor,
                apply: { hex in updateOverride { $0.textColor = hex } }
            )
            optionalSliderRow(
                title: "圆角",
                value: override?.cornerRadius,
                fallback: baseStyle.cornerRadius,
                range: 0...24,
                format: "%.0f pt",
                apply: { val in updateOverride(recordUndo: false) { $0.cornerRadius = val } },
                clear: { updateOverride { $0.cornerRadius = nil } }
            )
            optionalSliderRow(
                title: "字号",
                value: override?.fontSize,
                fallback: baseStyle.fontSize,
                range: 10...30,
                format: "%.0f pt",
                apply: { val in updateOverride(recordUndo: false) { $0.fontSize = val } },
                clear: { updateOverride { $0.fontSize = nil } }
            )
            optionalSliderRow(
                title: "透明度",
                value: override?.opacity,
                fallback: baseStyle.opacity,
                range: 0.2...1.0,
                format: "%.0f%%",
                displayMultiplier: 100,
                apply: { val in updateOverride(recordUndo: false) { $0.opacity = val } },
                clear: { updateOverride { $0.opacity = nil } }
            )

            if override != nil {
                Button("清除全部单键覆写", role: .destructive) {
                    viewModel.updateSelectedKey { $0.styleOverride = nil }
                }
                .font(.caption)
            }
        }
        .onChange(of: selectedTextureItem) { _, newItem in
            guard let newItem, let targetKeyID = viewModel.selectedKeyID else { return }
            let targetLayer = viewModel.activeLayer
            Task {
                defer { selectedTextureItem = nil }
                do {
                    guard let data = try await newItem.loadTransferable(type: Data.self) else {
                        viewModel.errorMessage = BackgroundImageError.invalidImageData.localizedDescription
                        return
                    }
                    try await viewModel.setKeycapTexture(data, target: .key(id: targetKeyID, layer: targetLayer))
                } catch {
                    viewModel.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func updateOverride(recordUndo: Bool = true, _ mutate: (inout KeyStyleOverride) -> Void) {
        viewModel.updateSelectedKey(recordUndo: recordUndo) { key in
            var next = key.styleOverride ?? KeyStyleOverride()
            mutate(&next)
            key.styleOverride = Self.isEmpty(next) ? nil : next
        }
    }

    private func optionalColorRow(
        title: String,
        value: HexColor?,
        fallbackHex: HexColor,
        apply: @escaping @MainActor @Sendable (HexColor?) -> Void
    ) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            if let hex = value {
                ColorPicker(
                    "",
                    selection: Binding(
                        get: { Color.fromHex(hex) },
                        set: { newColor in
                            if let encoded = newColor.toHexString(includeAlpha: true) {
                                apply(encoded)
                            }
                        }
                    )
                )
                .labelsHidden()
                Button("继承") {
                    apply(nil)
                }
                .font(.caption)
                .buttonStyle(.borderless)
            } else {
                Button("自定义") {
                    apply(fallbackHex)
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
    }

    private func optionalSliderRow(
        title: String,
        value: Double?,
        fallback: Double,
        range: ClosedRange<Double>,
        format: String,
        displayMultiplier: Double = 1.0,
        apply: @escaping @MainActor @Sendable (Double) -> Void,
        clear: @escaping @MainActor @Sendable () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                if let current = value {
                    Text(String(format: format, current * displayMultiplier))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    Button("继承", action: clear)
                        .font(.caption)
                        .buttonStyle(.borderless)
                } else {
                    Button("自定义") {
                        viewModel.beginBatchEdit()
                        apply(fallback)
                        viewModel.endBatchEdit()
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
            if let current = value {
                Slider(
                    value: Binding(get: { current }, set: apply),
                    in: range,
                    onEditingChanged: { editing in
                        if editing {
                            viewModel.beginBatchEdit()
                        } else {
                            viewModel.endBatchEdit()
                        }
                    }
                )
            }
        }
    }

    private static func isEmpty(_ override: KeyStyleOverride) -> Bool {
        override.fillColor == nil
            && override.pressedFillColor == nil
            && override.textColor == nil
            && override.subLabelColor == nil
            && override.borderColor == nil
            && override.borderWidth == nil
            && override.opacity == nil
            && override.cornerRadius == nil
            && override.fontSize == nil
            && override.subFontSize == nil
            && override.keyShape == nil
            && override.textureAssetName == nil
    }
}

private struct OptionalGestureEditor: View {
    let title: String
    let label: String?
    var showsLabelField: Bool = true
    let action: KeyAction?
    let onLabelChange: @MainActor @Sendable (String) -> Void
    let onActionChange: @MainActor @Sendable (KeyAction?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if action != nil {
                    Button("清除") {
                        onLabelChange("")
                        onActionChange(nil)
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                } else {
                    Button("启用") {
                        onActionChange(.insertText(""))
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            if let action {
                if showsLabelField {
                    HStack {
                        Text("副标")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, alignment: .leading)
                        TextField(
                            "角标文字（可选）",
                            text: Binding(
                                get: { label ?? "" },
                                set: onLabelChange
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                    }
                }
                KeyActionEditor(
                    title: "动作",
                    action: Binding(
                        get: { action },
                        set: { onActionChange($0) }
                    )
                )
            }
        }
    }
}

private enum KeyActionKind: String, CaseIterable, Identifiable {
    case character = "字符"
    case insertText = "短语 / 文本"
    case backspace = "退格"
    case space = "空格"
    case enter = "回车"
    case shift = "Shift"
    case switchLayer = "切换层"
    case toggleLanguage = "中/英"
    case switchPreset = "切换方案"
    case nextKeyboard = "地球键"
    case dismissKeyboard = "收起键盘"
    case moveCursor = "光标移动"
    case pasteClipboard = "粘贴"
    case toggleOneHanded = "单手模式"
    case openSnippets = "常用语"
    case openClipboardHistory = "剪贴板历史"
    case openEmojiPanel = "表情面板"
    case cycleInputSchema = "切换输入方案"
    case toggleTrackpad = "触控板模式"
    case toggleTraditionalChinese = "简/繁切换"
    case cycleUnicodeFontStyle = "花样字体"
    case openTextEditPanel = "快捷编辑面板"
    case toggleFloatingMode = "悬浮键盘模式"
    case openTranslationPanel = "边打边译"
    case openAIAssistPanel = "AI 润色助手"
    case macro = "多步宏"

    var id: String { rawValue }

    init(action: KeyAction) {
        switch action {
        case .character: self = .character
        case .insertText: self = .insertText
        case .backspace: self = .backspace
        case .space: self = .space
        case .enter: self = .enter
        case .shift: self = .shift
        case .switchLayer: self = .switchLayer
        case .toggleLanguage: self = .toggleLanguage
        case .switchPreset: self = .switchPreset
        case .nextKeyboard: self = .nextKeyboard
        case .dismissKeyboard: self = .dismissKeyboard
        case .moveCursor: self = .moveCursor
        case .pasteClipboard: self = .pasteClipboard
        case .toggleOneHanded: self = .toggleOneHanded
        case .openSnippets: self = .openSnippets
        case .openClipboardHistory: self = .openClipboardHistory
        case .openEmojiPanel: self = .openEmojiPanel
        case .cycleInputSchema: self = .cycleInputSchema
        case .toggleTrackpad: self = .toggleTrackpad
        case .toggleTraditionalChinese: self = .toggleTraditionalChinese
        case .cycleUnicodeFontStyle: self = .cycleUnicodeFontStyle
        case .openTextEditPanel: self = .openTextEditPanel
        case .toggleFloatingMode: self = .toggleFloatingMode
        case .openTranslationPanel: self = .openTranslationPanel
        case .openAIAssistPanel: self = .openAIAssistPanel
        case .macro: self = .macro
        }
    }

    var defaultAction: KeyAction {
        switch self {
        case .character: return .character("a")
        case .insertText: return .insertText("你好")
        case .backspace: return .backspace
        case .space: return .space
        case .enter: return .enter
        case .shift: return .shift
        case .switchLayer: return .switchLayer(.symbols)
        case .toggleLanguage: return .toggleLanguage
        case .switchPreset: return .switchPreset
        case .nextKeyboard: return .nextKeyboard
        case .dismissKeyboard: return .dismissKeyboard
        case .moveCursor: return .moveCursor(-1)
        case .pasteClipboard: return .pasteClipboard
        case .toggleOneHanded: return .toggleOneHanded
        case .openSnippets: return .openSnippets
        case .openClipboardHistory: return .openClipboardHistory
        case .openEmojiPanel: return .openEmojiPanel
        case .cycleInputSchema: return .cycleInputSchema
        case .toggleTrackpad: return .toggleTrackpad
        case .toggleTraditionalChinese: return .toggleTraditionalChinese
        case .cycleUnicodeFontStyle: return .cycleUnicodeFontStyle
        case .openTextEditPanel: return .openTextEditPanel
        case .toggleFloatingMode: return .toggleFloatingMode
        case .openTranslationPanel: return .openTranslationPanel
        case .openAIAssistPanel: return .openAIAssistPanel
        case .macro: return .macro([.insertText("（）"), .moveCursor(-1)])
        }
    }
}

private struct KeyActionEditor: View {
    let title: String
    @Binding var action: KeyAction

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline)
                    .frame(width: 60, alignment: .leading)
                Picker(
                    title,
                    selection: Binding(
                        get: { KeyActionKind(action: action) },
                        set: { action = $0.defaultAction }
                    )
                ) {
                    ForEach(KeyActionKind.allCases) { kind in
                        Text(kind.rawValue).tag(kind)
                    }
                }
                .pickerStyle(.menu)
                Spacer()
            }

            switch action {
            case let .character(value):
                TextField(
                    "输入单字符（如 a）",
                    text: Binding(
                        get: { value },
                        set: { action = .character($0) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            case let .insertText(phrase):
                TextField(
                    "输入直接上屏文本 / 短语",
                    text: Binding(
                        get: { phrase },
                        set: { action = .insertText($0) }
                    )
                )
                .textFieldStyle(.roundedBorder)

            case let .switchLayer(layer):
                Picker(
                    "目标层",
                    selection: Binding(
                        get: { layer },
                        set: { action = .switchLayer($0) }
                    )
                ) {
                    Text("主层").tag(LayerId.main)
                    Text("符号层").tag(LayerId.symbols)
                    Text("数字层").tag(LayerId.numbers)
                }
                .pickerStyle(.segmented)

            case let .moveCursor(delta):
                Stepper(
                    "光标偏移：\(delta >= 0 ? "+\(delta)" : "\(delta)")",
                    value: Binding(
                        get: { delta },
                        set: { action = .moveCursor($0) }
                    ),
                    in: -10...10
                )
                .font(.caption)

            case let .macro(steps):
                MacroStepsEditor(
                    steps: Binding(
                        get: { steps },
                        set: { action = .macro(MacroStep.sanitizedSteps($0)) }
                    )
                )

            case .backspace, .space, .enter, .shift, .toggleLanguage,
                 .switchPreset, .nextKeyboard, .dismissKeyboard, .pasteClipboard,
                 .toggleOneHanded, .openSnippets, .openClipboardHistory,
                 .openEmojiPanel, .cycleInputSchema, .toggleTrackpad,
                 .toggleTraditionalChinese, .cycleUnicodeFontStyle,
                 .openTextEditPanel, .toggleFloatingMode,
                 .openTranslationPanel, .openAIAssistPanel:
                EmptyView()
            }
        }
    }
}

private struct MacroStepsEditor: View {
    private static let starterMacros: [(title: String, steps: [MacroStep])] = [
        ("代码块", [.insertText("```\n\n```"), .moveCursor(-4)]),
        ("括号居中", [.insertText("（）"), .moveCursor(-1)]),
        ("日期签", [.insertText("{{date}} {{weekday}} "), .enter]),
        ("粘贴链接", [.insertText("[链接]({{clipboard}})")]),
    ]

    @Binding var steps: [MacroStep]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Self.starterMacros, id: \.title) { preset in
                        Button(preset.title) {
                            steps = preset.steps
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }

            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("\(index + 1).")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Text(stepLabel(step))
                            .font(.caption.weight(.medium))
                        Spacer()

                        Button {
                            moveStep(at: index, direction: -1)
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.caption2)
                        }
                        .buttonStyle(.borderless)
                        .disabled(index == 0)

                        Button {
                            moveStep(at: index, direction: 1)
                        } label: {
                            Image(systemName: "arrow.down")
                                .font(.caption2)
                        }
                        .buttonStyle(.borderless)
                        .disabled(index == steps.count - 1)

                        Button(role: .destructive) {
                            var updated = steps
                            updated.remove(at: index)
                            steps = updated
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption2)
                        }
                        .buttonStyle(.borderless)
                    }

                    stepField(for: step, at: index)
                }
                .padding(8)
                .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack(spacing: 6) {
                Menu {
                    Button("插入文本（支持 {{date}}/{{clipboard}}）") {
                        appendStep(.insertText("文本"))
                    }
                    Button("移动光标") {
                        appendStep(.moveCursor(-1))
                    }
                    Button("向前删除") {
                        appendStep(.deleteBackward(1))
                    }
                    Button("回车换行") {
                        appendStep(.enter)
                    }
                } label: {
                    Label("添加步骤", systemImage: "plus.circle")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(steps.count >= MacroStep.maxStepCount)

                Spacer()

                Text("\(steps.count)/\(MacroStep.maxStepCount) 步")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func stepField(for step: MacroStep, at index: Int) -> some View {
        switch step {
        case let .insertText(text):
            MacroTextStepField(initialText: text) { newValue in
                if !newValue.isEmpty {
                    updateStep(at: index, with: .insertText(newValue))
                }
            }

        case let .moveCursor(delta):
            Stepper(
                "偏移：\(delta >= 0 ? "+\(delta)" : "\(delta)") 字",
                value: Binding(
                    get: { delta },
                    set: { newValue in
                        let nonZero = (newValue == 0) ? (delta < 0 ? 1 : -1) : newValue
                        updateStep(at: index, with: .moveCursor(nonZero))
                    }
                ),
                in: -200...200
            )
            .font(.caption)

        case let .deleteBackward(count):
            Stepper(
                "删除：\(count) 字",
                value: Binding(
                    get: { count },
                    set: { newValue in
                        updateStep(at: index, with: .deleteBackward(newValue))
                    }
                ),
                in: 1...50
            )
            .font(.caption)

        case .enter:
            Text("插入换行符（\\n）")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func stepLabel(_ step: MacroStep) -> String {
        switch step {
        case .insertText: return "插入文本"
        case .moveCursor: return "移动光标"
        case .deleteBackward: return "向前删除"
        case .enter: return "回车换行"
        }
    }

    private func appendStep(_ step: MacroStep) {
        guard steps.count < MacroStep.maxStepCount else { return }
        var updated = steps
        updated.append(step)
        steps = updated
    }

    private func updateStep(at index: Int, with step: MacroStep) {
        guard steps.indices.contains(index) else { return }
        var updated = steps
        updated[index] = step
        steps = updated
    }

    private func moveStep(at index: Int, direction: Int) {
        let target = index + direction
        guard steps.indices.contains(index), steps.indices.contains(target) else { return }
        var updated = steps
        updated.swapAt(index, target)
        steps = updated
    }
}

private struct MacroTextStepField: View {
    let initialText: String
    let onCommitNonEmpty: (String) -> Void
    @State private var draftText: String

    init(initialText: String, onCommitNonEmpty: @escaping (String) -> Void) {
        self.initialText = initialText
        self.onCommitNonEmpty = onCommitNonEmpty
        _draftText = State(initialValue: initialText)
    }

    var body: some View {
        TextField("文本或模板，如 {{date}} / {{clipboard}}", text: $draftText)
            .textFieldStyle(.roundedBorder)
            .font(.caption)
            .onChange(of: draftText) { _, newValue in
                onCommitNonEmpty(newValue)
            }
            .onChange(of: initialText) { _, newValue in
                if !draftText.isEmpty && draftText != newValue {
                    draftText = newValue
                }
            }
    }
}
