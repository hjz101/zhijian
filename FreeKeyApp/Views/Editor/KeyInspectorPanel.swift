import KeyboardCore
import SwiftUI

/// Property inspector for the selected key: labels, primary/gesture actions, z-order, and style overrides.
struct KeyInspectorPanel: View {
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

                DisclosureGroup("手势动作（上划 / 下划 / 长按）") {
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
                            title: "长按",
                            label: nil,
                            showsLabelField: false,
                            action: key.longPressAction,
                            onLabelChange: { _ in },
                            onActionChange: { action in
                                viewModel.updateSelectedKey { $0.longPressAction = action }
                            }
                        )
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))

                DisclosureGroup("单键样式覆写") {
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
                    Text("点选画布上的按键即可编辑标签、手势与外观")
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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

            case .backspace, .space, .enter, .shift, .toggleLanguage,
                 .switchPreset, .nextKeyboard, .dismissKeyboard, .pasteClipboard,
                 .toggleOneHanded, .openSnippets, .openClipboardHistory,
                 .openEmojiPanel, .cycleInputSchema:
                EmptyView()
            }
        }
    }
}
