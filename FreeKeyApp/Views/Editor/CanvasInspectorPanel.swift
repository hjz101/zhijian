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

                    Toggle(
                        isOn: Binding(
                            get: { viewModel.draft.canvas.autoHideRedundantGlobe },
                            set: { enabled in
                                viewModel.mutateDraft { $0.canvas.autoHideRedundantGlobe = enabled }
                            }
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全面屏自动隐藏重复 🌐 键")
                                .font(.subheadline)
                            Text("在 Face ID 机型自动替换为逗号/顿号/00，减少底栏双地球键")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(
                        isOn: Binding(
                            get: { viewModel.draft.canvas.autoPairPunctuation },
                            set: { enabled in
                                viewModel.mutateDraft { $0.canvas.autoPairPunctuation = enabled }
                            }
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("括号与引号自动配对居中")
                                .font(.subheadline)
                            Text("输入 （、【、\" 等左符号时自动补齐右符号并居中光标")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Toggle(
                        isOn: Binding(
                            get: { viewModel.draft.canvas.enableEmojiCandidates },
                            set: { enabled in
                                viewModel.mutateDraft { $0.canvas.enableEmojiCandidates = enabled }
                            }
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("中文拼音联想 Emoji")
                                .font(.subheadline)
                            Text("在候选栏第 2–3 位智能推荐匹配 Emoji，不抢占中文首选")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Picker(
                        "预设专属输入方案",
                        selection: Binding(
                            get: { viewModel.draft.canvas.defaultSchemaId ?? "" },
                            set: { newValue in
                                viewModel.mutateDraft {
                                    $0.canvas.defaultSchemaId = newValue.isEmpty ? nil : newValue
                                }
                            }
                        )
                    ) {
                        Text("跟随全局词库设置").tag("")
                        ForEach(BuiltinRimeSchema.allCases) { schema in
                            Text(schema.displayName).tag(schema.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                }
                .padding(.vertical, 4)
            }

            GroupBox("顶栏快捷按钮") {
                VStack(alignment: .leading, spacing: 8) {
                    let mergedItems = ToolbarItemSpec.mergedWithAllKinds(viewModel.draft.canvas.toolbarItems)
                    ForEach(mergedItems) { item in
                        Toggle(
                            isOn: Binding(
                                get: { item.isEnabled },
                                set: { enabled in
                                    viewModel.mutateDraft { draft in
                                        var updated = ToolbarItemSpec.mergedWithAllKinds(draft.canvas.toolbarItems)
                                        if let idx = updated.firstIndex(where: { $0.kind == item.kind }) {
                                            updated[idx].isEnabled = enabled
                                        }
                                        draft.canvas.toolbarItems = updated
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

            GroupBox("人体工学热力图（纯本地）") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(
                        isOn: Binding(
                            get: { viewModel.draft.canvas.touchHeatmapEnabled },
                            set: { enabled in
                                viewModel.mutateDraft { $0.canvas.touchHeatmapEnabled = enabled }
                            }
                        )
                    ) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启用本地落点统计")
                                .font(.subheadline)
                            Text("仅记录按键相对落点偏移，不保存输入文字或时间，且不参与备份导出")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    let totalSamples = viewModel.touchHeatmap?.totalSampleCount ?? 0
                    let activeLayerKeyCount = viewModel.activeLayerHeatmapStats.count
                    HStack {
                        Text("累计采样：\(totalSamples) 次（当前层 \(activeLayerKeyCount) 个按键）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("刷新") {
                            viewModel.reloadHeatmap()
                        }
                        .font(.caption)
                        .buttonStyle(.borderless)
                    }

                    Toggle("在画布上显示落点偏移向量", isOn: $viewModel.showHeatmapOverlay)
                        .font(.subheadline)

                    HStack(spacing: 10) {
                        Button {
                            _ = viewModel.applyErgonomicAdjustment()
                        } label: {
                            Label("一键人体工学微调", systemImage: "wand.and.stars")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(totalSamples < 5)

                        Button(role: .destructive) {
                            viewModel.resetHeatmap()
                        } label: {
                            Label("清空热力图数据", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(totalSamples == 0)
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
