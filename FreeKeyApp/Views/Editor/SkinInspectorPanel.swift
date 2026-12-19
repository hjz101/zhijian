import AudioToolbox
import KeyboardCore
import KeyboardRenderer
import PhotosUI
import SwiftUI
import UIKit

/// Skin studio panel for light/dark palettes, solid/gradient/photo backgrounds, global key styling, and feedback.
struct SkinInspectorPanel: View {
    private enum BackgroundMode: String, CaseIterable, Identifiable {
        case solid = "纯色"
        case linearGradient = "渐变"
        case image = "图片"

        var id: String { rawValue }
    }

    private enum KeyStyleTarget: String, CaseIterable, Identifiable {
        case normal = "普通键"
        case special = "特殊键"

        var id: String { rawValue }
    }

    private static let solidSwatches = [
        "#D1D5DB", "#E2E8F0", "#FDE68A", "#DBEAFE", "#FCE7F3", "#1C1C1E", "#0F172A",
    ]

    @Bindable var viewModel: EditorViewModel
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var keyStyleTarget: KeyStyleTarget = .normal

    private var isDark: Bool { viewModel.isPreviewDark }

    private var palette: ThemePalette {
        isDark ? viewModel.draft.skin.dark : viewModel.draft.skin.light
    }

    private var backgroundMode: BackgroundMode {
        switch palette.background {
        case .solid: return .solid
        case .linearGradient: return .linearGradient
        case .image: return .image
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("外观预览", selection: $viewModel.isPreviewDark) {
                Text("浅色外观").tag(false)
                Text("深色外观").tag(true)
            }
            .pickerStyle(.segmented)

            GroupBox("背景模式（\(isDark ? "深色" : "浅色")）") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker(
                        "背景类型",
                        selection: Binding(
                            get: { backgroundMode },
                            set: { switchBackgroundMode(to: $0) }
                        )
                    ) {
                        ForEach(BackgroundMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    backgroundControls
                }
                .padding(.vertical, 4)
            }

            GroupBox("全局按键样式") {
                VStack(alignment: .leading, spacing: 10) {
                    Picker("样式目标", selection: $keyStyleTarget) {
                        ForEach(KeyStyleTarget.allCases) { target in
                            Text(target.rawValue).tag(target)
                        }
                    }
                    .pickerStyle(.segmented)

                    let style = (keyStyleTarget == .normal) ? palette.keyStyle : palette.specialKeyStyle

                    colorPickerRow("按键填充", hex: style.fillColor) { hex in
                        updateKeyStyle { $0.fillColor = hex }
                    }
                    colorPickerRow("按下高亮", hex: style.pressedFillColor) { hex in
                        updateKeyStyle { $0.pressedFillColor = hex }
                    }
                    colorPickerRow("文字颜色", hex: style.textColor) { hex in
                        updateKeyStyle { $0.textColor = hex }
                    }

                    sliderRow(
                        title: "透明度",
                        value: style.opacity,
                        range: 0.2...1.0,
                        format: "%.0f%%",
                        displayMultiplier: 100
                    ) { value in
                        updateKeyStyle(recordUndo: false) { $0.opacity = value }
                    }

                    sliderRow(
                        title: "圆角",
                        value: style.cornerRadius,
                        range: 0...24,
                        format: "%.0f pt"
                    ) { value in
                        updateKeyStyle(recordUndo: false) { $0.cornerRadius = value }
                    }

                    sliderRow(
                        title: "字号",
                        value: style.fontSize,
                        range: 10...30,
                        format: "%.0f pt"
                    ) { value in
                        updateKeyStyle(recordUndo: false) { $0.fontSize = value }
                    }

                    Toggle(
                        "按键阴影",
                        isOn: Binding(
                            get: { style.shadowEnabled },
                            set: { enabled in updateKeyStyle { $0.shadowEnabled = enabled } }
                        )
                    )

                    Toggle(
                        "显示上下划副标",
                        isOn: Binding(
                            get: { palette.showSwipeSubLabels },
                            set: { enabled in updatePalette { $0.showSwipeSubLabels = enabled } }
                        )
                    )
                }
                .padding(.vertical, 4)
            }

            GroupBox("反馈设置（需开启完全访问）") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        "触感反馈",
                        isOn: Binding(
                            get: { viewModel.draft.skin.feedback.hapticEnabled },
                            set: { enabled in
                                viewModel.mutateDraft { $0.skin.feedback.hapticEnabled = enabled }
                            }
                        )
                    )

                    if viewModel.draft.skin.feedback.hapticEnabled {
                        Picker(
                            "震动强度",
                            selection: Binding(
                                get: { viewModel.draft.skin.feedback.hapticStrength },
                                set: { strength in
                                    viewModel.mutateDraft { $0.skin.feedback.hapticStrength = strength }
                                }
                            )
                        ) {
                            Text("轻").tag(FeedbackConfig.HapticStrength.light)
                            Text("中").tag(FeedbackConfig.HapticStrength.medium)
                            Text("重").tag(FeedbackConfig.HapticStrength.heavy)
                        }
                        .pickerStyle(.segmented)
                    }

                    Toggle(
                        "按键音效",
                        isOn: Binding(
                            get: { viewModel.draft.skin.feedback.soundEnabled },
                            set: { enabled in
                                viewModel.mutateDraft { $0.skin.feedback.soundEnabled = enabled }
                            }
                        )
                    )

                    if viewModel.draft.skin.feedback.soundEnabled {
                        HStack(spacing: 10) {
                            Picker(
                                "按键音色",
                                selection: Binding(
                                    get: { viewModel.draft.skin.feedback.soundProfile },
                                    set: { profile in
                                        viewModel.mutateDraft { $0.skin.feedback.soundProfile = profile }
                                    }
                                )
                            ) {
                                ForEach(FeedbackConfig.SoundProfile.allCases, id: \.self) { profile in
                                    Text(soundProfileTitle(profile)).tag(profile)
                                }
                            }
                            .pickerStyle(.menu)

                            Spacer()

                            Button {
                                auditionSound(viewModel.draft.skin.feedback.soundProfile)
                            } label: {
                                Label("试听", systemImage: "speaker.wave.2")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            let targetIsLight = !viewModel.isPreviewDark
            Task {
                defer { selectedPhotoItem = nil }
                do {
                    guard let data = try await newItem.loadTransferable(type: Data.self) else {
                        viewModel.errorMessage = BackgroundImageError.invalidImageData.localizedDescription
                        return
                    }
                    try await viewModel.setBackgroundImage(data, forLight: targetIsLight)
                } catch {
                    viewModel.errorMessage = error.localizedDescription
                }
            }
        }
    }

    @ViewBuilder
    private var backgroundControls: some View {
        switch palette.background {
        case let .solid(hex):
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.solidSwatches, id: \.self) { swatchHex in
                            Button {
                                updatePalette { $0.background = .solid(swatchHex) }
                            } label: {
                                Circle()
                                    .fill(Color.fromHex(swatchHex))
                                    .frame(width: 28, height: 28)
                                    .overlay {
                                        Circle()
                                            .strokeBorder(
                                                hex.caseInsensitiveCompare(swatchHex) == .orderedSame
                                                    ? Color.accentColor
                                                    : Color.primary.opacity(0.2),
                                                lineWidth: hex.caseInsensitiveCompare(swatchHex) == .orderedSame ? 2.5 : 1
                                            )
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                colorPickerRow("自定义颜色", hex: hex) { newHex in
                    updatePalette { $0.background = .solid(newHex) }
                }
            }

        case let .linearGradient(startHex, endHex, angle):
            VStack(alignment: .leading, spacing: 10) {
                colorPickerRow("起始颜色", hex: startHex) { newHex in
                    updatePalette { $0.background = .linearGradient(startHex: newHex, endHex: endHex, angle: angle) }
                }
                colorPickerRow("结束颜色", hex: endHex) { newHex in
                    updatePalette { $0.background = .linearGradient(startHex: startHex, endHex: newHex, angle: angle) }
                }
                sliderRow(
                    title: "渐变角度",
                    value: angle,
                    range: 0...360,
                    format: "%.0f°"
                ) { newAngle in
                    updatePalette(recordUndo: false) {
                        $0.background = .linearGradient(startHex: startHex, endHex: endHex, angle: newAngle)
                    }
                }
            }

        case let .image(assetName, contentMode, blurRadius, dimOpacity):
            VStack(alignment: .leading, spacing: 10) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Label("从相册选择背景图", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Text(assetName.isEmpty ? "自动降采样至 ≤ 1290 px 且 ≤ 1 MB（尚未选择图片）" : "自动降采样至 ≤ 1290 px 且 ≤ 1 MB（当前：\(assetName)）")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Picker(
                    "填充模式",
                    selection: Binding(
                        get: { contentMode },
                        set: { newMode in
                            updatePalette {
                                $0.background = .image(
                                    assetName: assetName,
                                    contentMode: newMode,
                                    blurRadius: blurRadius,
                                    dimOpacity: dimOpacity
                                )
                            }
                        }
                    )
                ) {
                    Text("填充裁剪").tag(BackgroundContentMode.fill)
                    Text("完整适应").tag(BackgroundContentMode.fit)
                }
                .pickerStyle(.segmented)

                sliderRow(
                    title: "背景模糊",
                    value: blurRadius,
                    range: 0...40,
                    format: "%.1f"
                ) { newBlur in
                    updatePalette(recordUndo: false) {
                        $0.background = .image(
                            assetName: assetName,
                            contentMode: contentMode,
                            blurRadius: newBlur,
                            dimOpacity: dimOpacity
                        )
                    }
                }

                sliderRow(
                    title: "暗化遮罩",
                    value: dimOpacity,
                    range: 0...0.95,
                    format: "%.0f%%",
                    displayMultiplier: 100
                ) { newDim in
                    updatePalette(recordUndo: false) {
                        $0.background = .image(
                            assetName: assetName,
                            contentMode: contentMode,
                            blurRadius: blurRadius,
                            dimOpacity: newDim
                        )
                    }
                }
            }
        }
    }

    private func switchBackgroundMode(to mode: BackgroundMode) {
        guard mode != backgroundMode else { return }
        switch mode {
        case .solid:
            updatePalette { $0.background = .solid(isDark ? "#1C1C1E" : "#D1D5DB") }
        case .linearGradient:
            updatePalette {
                $0.background = .linearGradient(
                    startHex: isDark ? "#1E1B4B" : "#DBEAFE",
                    endHex: isDark ? "#3B0764" : "#FCE7F3",
                    angle: 135
                )
            }
        case .image:
            let existingName = (palette.background.imageAssetName) ?? ""
            updatePalette {
                $0.background = .image(
                    assetName: existingName,
                    contentMode: .fill,
                    blurRadius: 0,
                    dimOpacity: 0.2
                )
            }
        }
    }

    private func updatePalette(recordUndo: Bool = true, _ mutate: (inout ThemePalette) -> Void) {
        viewModel.mutateDraft(recordUndo: recordUndo) { preset in
            if isDark {
                mutate(&preset.skin.dark)
            } else {
                mutate(&preset.skin.light)
            }
        }
    }

    private func updateKeyStyle(recordUndo: Bool = true, _ mutate: (inout KeyStyle) -> Void) {
        updatePalette(recordUndo: recordUndo) { palette in
            if keyStyleTarget == .normal {
                mutate(&palette.keyStyle)
            } else {
                mutate(&palette.specialKeyStyle)
            }
        }
    }

    private func colorPickerRow(
        _ title: String,
        hex: HexColor,
        onChange: @escaping (HexColor) -> Void
    ) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
            Spacer()
            Text(hex.uppercased())
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            ColorPicker(
                "",
                selection: Binding(
                    get: { Color.fromHex(hex) },
                    set: { newColor in
                        if let encoded = newColor.toHexString(includeAlpha: true) {
                            onChange(encoded)
                        }
                    }
                )
            )
            .labelsHidden()
        }
    }

    private func sliderRow(
        title: String,
        value: Double,
        range: ClosedRange<Double>,
        format: String,
        displayMultiplier: Double = 1.0,
        onChange: @escaping @MainActor @Sendable (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(String(format: format, value * displayMultiplier))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: Binding(get: { value }, set: onChange),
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

    private func soundProfileTitle(_ profile: FeedbackConfig.SoundProfile) -> String {
        switch profile {
        case .system:
            return "系统默认"
        case .mechanicalClick:
            return "清脆青轴"
        case .mechanicalThock:
            return "麻将闷响"
        case .typewriter:
            return "老式打字机"
        case .softPop:
            return "轻柔水滴"
        }
    }

    private func auditionSound(_ profile: FeedbackConfig.SoundProfile) {
        if profile == .system {
            AudioServicesPlaySystemSound(1104)
        } else {
            KeySoundPlayer.shared.play(profile)
        }
    }
}

private extension KeyboardCore.BackgroundStyle {
    var imageAssetName: String? {
        if case let .image(assetName, _, _, _) = self {
            return assetName
        }
        return nil
    }
}

extension Color {
    static func fromHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            return .gray
        }
        switch cleaned.count {
        case 6:
            return Color(
                red: Double((value >> 16) & 0xFF) / 255.0,
                green: Double((value >> 8) & 0xFF) / 255.0,
                blue: Double(value & 0xFF) / 255.0
            )
        case 8:
            return Color(
                red: Double((value >> 24) & 0xFF) / 255.0,
                green: Double((value >> 16) & 0xFF) / 255.0,
                blue: Double((value >> 8) & 0xFF) / 255.0,
                opacity: Double(value & 0xFF) / 255.0
            )
        default:
            return .gray
        }
    }

    func toHexString(includeAlpha: Bool = false) -> String? {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return nil
        }
        let red = Int((min(max(r, 0), 1) * 255.0).rounded())
        let green = Int((min(max(g, 0), 1) * 255.0).rounded())
        let blue = Int((min(max(b, 0), 1) * 255.0).rounded())
        if includeAlpha && a < 0.999 {
            let alpha = Int((min(max(a, 0), 1) * 255.0).rounded())
            return String(format: "#%02X%02X%02X%02X", red, green, blue, alpha)
        }
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}
