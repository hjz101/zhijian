import KeyboardCore
import PhotosUI
import SwiftUI
import UIKit
#if canImport(VisionKit)
import VisionKit
#endif

/// Sheet for importing a preset from a pasted `FK1:` share code, photo QR code, or live camera QR scan.
/// Strictly zero silent pasteboard reads: `UIPasteboard.general` is only read when the user taps the explicit button.
struct ImportPresetSheet: View {
    let store: PresetGalleryStore
    var onImported: ((KeyboardPreset) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var codeText: String = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isShowingCameraScanner = false
    @State private var localError: String?

    private var isCameraScannerAvailable: Bool {
        #if canImport(VisionKit)
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
        #else
        false
        #endif
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        Button {
                            // Explicit user action only — never read UIPasteboard silently on appear.
                            if let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !pasted.isEmpty {
                                codeText = pasted
                                localError = nil
                            } else {
                                localError = "剪贴板中没有可用的文本内容。"
                            }
                        } label: {
                            Label("从剪贴板粘贴", systemImage: "doc.on.clipboard")
                                .font(.subheadline)
                        }
                        .buttonStyle(.bordered)

                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Label("相册二维码", systemImage: "photo")
                                .font(.subheadline)
                        }
                        .buttonStyle(.bordered)
                    }

                    if isCameraScannerAvailable {
                        Button {
                            isShowingCameraScanner = true
                        } label: {
                            Label("相机扫描二维码", systemImage: "qrcode.viewfinder")
                        }
                    }
                } header: {
                    Text("快捷获取")
                } footer: {
                    Text("为保护隐私，FreeKey 不会自动读取剪贴板；仅在您点击「从剪贴板粘贴」时读取一次。")
                }

                Section("分享码内容（以 FK1: 开头）") {
                    TextEditor(text: $codeText)
                        .font(.caption.monospaced())
                        .frame(minHeight: 120)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if let localError {
                    Section {
                        Text(localError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("导入分享码 / 二维码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        performImport()
                    }
                    .disabled(codeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    defer { selectedPhotoItem = nil }
                    do {
                        guard let data = try await newItem.loadTransferable(type: Data.self) else {
                            localError = "无法读取所选图片。"
                            return
                        }
                        if let decoded = QRCodeUtility.decodeQRCode(from: data) {
                            codeText = decoded
                            localError = nil
                        } else {
                            localError = "未在所选图片中识别到有效二维码。"
                        }
                    } catch {
                        localError = "读取图片失败：\(error.localizedDescription)"
                    }
                }
            }
            .sheet(isPresented: $isShowingCameraScanner) {
                #if canImport(VisionKit)
                QRCodeScannerSheet { scannedPayload in
                    codeText = scannedPayload
                    localError = nil
                    isShowingCameraScanner = false
                }
                #endif
            }
        }
    }

    private func performImport() {
        localError = nil
        do {
            let imported = try store.importShareCode(codeText)
            onImported?(imported)
            dismiss()
        } catch {
            localError = store.lastErrorMessage ?? error.localizedDescription
        }
    }
}

#if canImport(VisionKit)
private struct QRCodeScannerSheet: View {
    let onDetected: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            QRDataScannerRepresentable(onDetected: onDetected)
                .ignoresSafeArea()
                .navigationTitle("扫描方案二维码")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { dismiss() }
                    }
                }
        }
    }
}

private struct QRDataScannerRepresentable: UIViewControllerRepresentable {
    let onDetected: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onDetected: onDetected)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let controller = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        controller.delegate = context.coordinator
        try? controller.startScanning()
        return controller
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: DataScannerViewController, coordinator: Coordinator) {
        uiViewController.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onDetected: (String) -> Void
        private var hasDelivered = false

        init(onDetected: @escaping (String) -> Void) {
            self.onDetected = onDetected
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            guard !hasDelivered else { return }
            for item in addedItems {
                if case let .barcode(barcode) = item,
                   let payload = barcode.payloadStringValue,
                   !payload.isEmpty {
                    hasDelivered = true
                    dataScanner.stopScanning()
                    onDetected(payload)
                    return
                }
            }
        }
    }
}
#endif
