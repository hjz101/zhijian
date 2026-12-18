import KeyboardCore
import SwiftUI

/// Canvas-level settings: preset name, active layer, preview orientation, height/snap sliders, toolbar items, and reset.
struct CanvasInspectorPanel: View {
    @Bindable var viewModel: EditorViewModel
    @State private var isShowingResetConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("方案信息") {
                HStack {
                    Text("方案名称")
                        .font(.subheadline)
                    TextField(
                        "输入方案名称",
                        text: Binding(
                            get: { viewModel.draft.name },
                            set: { newName in
                                viewModel.draft.name = newName
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                }
                .padding(.vertical, 4)
            }

            GroupBox("画布与层") {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("当前编辑层")
                            .font(.subheadline)
                        Picker(
                            "编辑层",
                            selection: Binding(
                                get: { viewModel.activeLayer },
                                set: { viewModel.selectLayer($0) }
                            )
                        ) {
                            Text("主层").tag(LayerId.main)
                            Text("符号层").tag(LayerId.symbols)
                            Text("数字层").tag(LayerId.numbers)
                        }
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("方向预览")
                            .font(.subheadline)
                        Picker("方向预览", selection: $viewModel.isLandscapePreview) {
                            Text("竖屏").tag(false)
                            Text("横屏").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }

                    sliderRow(
                        title: "竖屏键盘高度",
                        value: viewModel.draft.canvas.portraitHeight,
                        range: CanvasConfig.portraitHeightRange,
                        format: "%.0f pt"
                    ) { height in
                        viewModel.mutateDraft(recordUndo: false) { $0.canvas.portraitHeight = height }
                    }

                    sliderRow(
                        title: "横屏键盘高度",
                        value: viewModel.draft.canvas.landscapeHeight,
                        range: CanvasConfig.landscapeHeightRange,
                        format: "%.0f pt"
                    ) { height in
                        viewModel.mutateDraft(recordUndo: false) { $0.canvas.landscapeHeight = height }
                    }

                    sliderRow(
                        title: "空隙热区吸附半径",
                        value: viewModel.draft.canvas.snapGapRadius,
                        range: CanvasConfig.snapGapRadiusRange,
                        format: "%.0f pt"
                    ) { radius in
                        viewModel.mutateDraft(recordUndo: false) { $0.canvas.snapGapRadius = radius }
                    }
                }
                .padding(.vertical, 4)
            }

            GroupBox("顶栏快捷按钮") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(viewModel.draft.canvas.toolbarItems.enumerated()), id: \.element.id) { index, item in
                        Toggle(
                            isOn: Binding(
                                get: { item.isEnabled },
                                set: { enabled in
                                    viewModel.mutateDraft {
                                        guard $0.canvas.toolbarItems.indices.contains(index) else { return }
                                        $0.canvas.toolbarItems[index].isEnabled = enabled
                                    }
                                }
                            )
                        ) {
                            Label(item.title, systemImage: item.systemImage)
                                .font(.subheadline)
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            Button(role: .destructive) {
                isShowingResetConfirm = true
            } label: {
                Label("恢复默认安全布局", systemImage: "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .confirmationDialog(
                "恢复默认安全布局？",
                isPresented: $isShowingResetConfirm,
                titleVisibility: .visible
            ) {
                Button("恢复为标准 26 键模板", role: .destructive) {
                    viewModel.resetToSafeDefault()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将保留当前方案名称与 ID，并把布局、高度和皮肤重置为标准 26 键模板（可撤销）。")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func sliderRow(
        title: String,
        value: Double,
        range: ClosedRange<Double>,
        format: String,
        onChange: @escaping @MainActor @Sendable (Double) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(String(format: format, value))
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
}
