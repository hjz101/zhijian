import SwiftUI
import UIKit

/// Two-step setup guide explaining how to enable FreeKey in iOS Settings and what Open Access unlocks.
struct OnboardingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    stepCard(
                        stepNumber: "1",
                        title: "在系统设置中启用 FreeKey 键盘",
                        systemImage: "keyboard",
                        tint: .blue
                    ) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("打开「系统设置 → 通用 → 键盘 → 键盘 → 添加新键盘…」，选择 FreeKey。")
                            Text("开启后，在任意输入框中长按地球键 🌐 即可切换至 FreeKey 自由画布键盘。")
                                .foregroundStyle(.secondary)
                        }
                        .font(.subheadline)

                        Button {
                            if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                openURL(settingsURL)
                            }
                        } label: {
                            Label("前往系统设置", systemImage: "gearshape")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                    }

                    stepCard(
                        stepNumber: "2",
                        title: "可选：开启「允许完全访问」",
                        systemImage: "lock.shield",
                        tint: .green
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            Label {
                                Text("不开启也能完整使用：离线拼音输入、自由画布编辑、自定义皮肤与方案切换全部本地运行，绝不联网上传输入内容。")
                            } icon: {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }

                            Label {
                                Text("仅以下能力需要开启「允许完全访问」：按键触感震动、按键音效，以及工具栏「粘贴」读取系统剪贴板。")
                            } icon: {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(.blue)
                            }
                        }
                        .font(.subheadline)
                    }
                }
                .padding()
            }
            .navigationTitle("开启 FreeKey 键盘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func stepCard<Content: View>(
        stepNumber: String,
        title: String,
        systemImage: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 32, height: 32)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text("第 \(stepNumber) 步")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                    Text(title)
                        .font(.headline)
                }
            }

            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}
