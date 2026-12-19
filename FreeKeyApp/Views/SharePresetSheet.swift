import KeyboardCore
import SwiftUI
import UIKit

/// Sheet for sharing a keyboard preset as a compact `FK1:` text code or scannable QR code.
struct SharePresetSheet: View {
    let preset: KeyboardPreset
    let store: PresetGalleryStore

    @Environment(\.dismiss) private var dismiss
    @State private var shareCode: String = ""
    @State private var qrImage: UIImage?
    @State private var kbPackURL: URL?
    @State private var errorMessage: String?
    @State private var didCopyCode = false

    private var exceedsQRRecommendation: Bool {
        shareCode.utf8.count > PresetShareCodec.maxRecommendedQRBytes
    }

    private var hasImageAssets: Bool {
        for palette in [preset.skin.light, preset.skin.dark] {
            if case .image = palette.background { return true }
            if palette.keyStyle.textureAssetName != nil { return true }
            if palette.specialKeyStyle.textureAssetName != nil { return true }
        }
        return preset.layers.values.contains { layer in
            layer.keys.contains { $0.styleOverride?.textureAssetName != nil }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 4) {
                        Text(preset.name)
                            .font(.title3.weight(.semibold))
                        Text("100% 本地编码 · 无需联网即可分享")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let errorMessage {
                        ContentUnavailableView(
                            "无法生成分享码",
                            systemImage: "exclamationmark.triangle",
                            description: Text(errorMessage)
                        )
                    } else {
                        qrPreviewCard

                        if hasImageAssets {
                            Label(
                                "分享码与二维码仅包含布局、手势、宏与配色，不含自定义背景图和键帽贴图；如需携带图片请使用「分享 .kbpack」。",
                                systemImage: "info.circle"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("文本分享码（FK1）")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(shareCode.utf8.count) 字节")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }

                            Text(shareCode)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
                        }

                        VStack(spacing: 10) {
                            HStack(spacing: 12) {
                                Button {
                                    UIPasteboard.general.string = shareCode
                                    didCopyCode = true
                                } label: {
                                    Label(didCopyCode ? "已复制" : "复制分享码", systemImage: didCopyCode ? "checkmark" : "doc.on.doc")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)

                                ShareLink(item: shareCode) {
                                    Label("转发文字", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                            }

                            HStack(spacing: 12) {
                                if !exceedsQRRecommendation, let qrImage {
                                    let swiftUIImage = Image(uiImage: qrImage)
                                    ShareLink(
                                        item: swiftUIImage,
                                        preview: SharePreview("\(preset.name) 二维码", image: swiftUIImage)
                                    ) {
                                        Label("保存/分享二维码", systemImage: "qrcode")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.bordered)
                                }

                                if let kbPackURL {
                                    ShareLink(
                                        item: kbPackURL,
                                        preview: SharePreview("\(preset.name).kbpack", image: Image(systemName: "keyboard"))
                                    ) {
                                        Label("导出完整 .kbpack", systemImage: "doc.zipper")
                                            .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("分享方案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                generateCodeIfNeeded()
            }
        }
    }

    @ViewBuilder
    private var qrPreviewCard: some View {
        VStack(spacing: 12) {
            if !exceedsQRRecommendation, let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 240, height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.08), radius: 6, y: 2)

                Text("使用其他设备上的 FreeKey 扫码或从相册识别即可导入")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else if !shareCode.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "qrcode")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("方案较复杂（超过 \(PresetShareCodec.maxRecommendedQRBytes) 字节）")
                        .font(.subheadline.weight(.medium))
                    Text("为保证识别率，建议直接复制下方文本分享码或导出 .kbpack 文件分享。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    private func generateCodeIfNeeded() {
        guard shareCode.isEmpty else { return }
        do {
            let code = try store.exportShareCode(id: preset.id)
            shareCode = code
            if code.utf8.count <= PresetShareCodec.maxRecommendedQRBytes {
                qrImage = QRCodeUtility.generateQRImage(from: code, scale: 6.0)
            }
            kbPackURL = try? store.exportKBPack(id: preset.id)
        } catch {
            errorMessage = store.lastErrorMessage ?? error.localizedDescription
        }
    }
}
