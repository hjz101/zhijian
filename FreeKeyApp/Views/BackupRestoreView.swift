import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// Offline full-workspace backup and restore screen (`.freekeybackup`, zero CloudKit / zero network).
struct BackupRestoreView: View {
    @Bindable var store: PresetGalleryStore

    @State private var includeRimePacks = true
    @State private var exportDocument: FreeKeyBackupDocument?
    @State private var exportFilename: String = "FreeKeyBackup.freekeybackup"
    @State private var isShowingExporter = false
    @State private var isShowingImporter = false
    @State private var isBusy = false

    @State private var stagedRestoreURL: URL?
    @State private var inspectedManifest: BackupManifest?
    @State private var isConfirmingReplaceAll = false
    @State private var statusBanner: String?
    @State private var errorMessage: String?

    var body: some View {
        let inventory = store.workspaceInventory()

        List {
            Section {
                LabeledContent("键盘方案", value: "\(inventory.presetCount) 个")
                LabeledContent("常用语与模板", value: "\(inventory.snippetCount) 条")
                LabeledContent("个人快捷码", value: "\(inventory.customPhraseCount) 条")
                LabeledContent("外部 Rime 词库包", value: "\(inventory.rimePackCount) 个")
            } header: {
                Text("当前本地数据概览")
            } footer: {
                Text("全量备份 100% 本地离线打包，不含剪贴板历史与触控热力图等隐私数据。")
            }

            Section("导出全量离线备份") {
                Toggle("包含外部 Rime 词库包", isOn: $includeRimePacks)

                Button {
                    startExport()
                } label: {
                    Label(isBusy ? "正在打包…" : "导出 .freekeybackup 文件", systemImage: "archivebox.fill")
                }
                .disabled(isBusy)
            }

            Section("从备份文件恢复") {
                Button {
                    isShowingImporter = true
                } label: {
                    Label("选择 .freekeybackup 文件…", systemImage: "folder")
                }
                .disabled(isBusy)

                if let manifest = inspectedManifest, let backupURL = stagedRestoreURL {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("备份内容预览")
                            .font(.subheadline.weight(.semibold))

                        LabeledContent("备份时间", value: manifest.createdAt.formatted(date: .abbreviated, time: .shortened))
                        LabeledContent("应用版本", value: "v\(manifest.appVersion)")
                        LabeledContent("方案数量", value: "\(manifest.presetCount) 个")
                        LabeledContent("常用语 / 快捷码", value: "\(manifest.snippetCount) / \(manifest.customPhraseCount) 条")
                        LabeledContent("外部词库包", value: manifest.includesRimePacks ? "\(manifest.rimePackCount) 个" : "未包含")

                        HStack(spacing: 10) {
                            Button {
                                performRestore(from: backupURL, mode: .merge)
                            } label: {
                                Text("合并恢复")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isBusy)

                            Button(role: .destructive) {
                                isConfirmingReplaceAll = true
                            } label: {
                                Text("完全替换")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .disabled(isBusy)
                        }
                        .padding(.top, 4)
                    }
                    .padding(.vertical, 4)
                }
            }

            if let statusBanner {
                Section("操作结果") {
                    Label(statusBanner, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                }
            }

            if let errorMessage {
                Section("错误提示") {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.subheadline)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("备份与恢复")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $isShowingExporter,
            document: exportDocument,
            contentType: .freeKeyBackup,
            defaultFilename: exportFilename
        ) { result in
            switch result {
            case .success:
                statusBanner = "已成功导出全量备份文件。"
                errorMessage = nil
            case let .failure(error):
                errorMessage = "保存备份失败：\(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: [.freeKeyBackup],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                inspectBackup(at: url)
            case let .failure(error):
                errorMessage = "选择备份文件失败：\(error.localizedDescription)"
            }
        }
        .alert("确认完全替换本地数据？", isPresented: $isConfirmingReplaceAll) {
            Button("取消", role: .cancel) {}
            Button("确认替换", role: .destructive) {
                if let url = stagedRestoreURL {
                    performRestore(from: url, mode: .replaceAll)
                }
            }
        } message: {
            if inspectedManifest?.includesRimePacks == true {
                Text("「完全替换」将用备份中的方案、常用语、快捷码以及外部 Rime 词库包覆盖当前本地数据（不会删除您的剪贴板历史或触控热力图）。此操作无法撤销。")
            } else {
                Text("「完全替换」将用备份中的方案、常用语与快捷码覆盖当前本地数据（不会删除您的剪贴板历史或触控热力图）。此操作无法撤销。")
            }
        }
        .onAppear {
            consumePendingBackupIfPresent()
        }
        .onChange(of: store.pendingBackupURL) { _, _ in
            consumePendingBackupIfPresent()
        }
        .onDisappear {
            cleanupStagedRestoreFile()
        }
    }

    private func consumePendingBackupIfPresent() {
        guard let pending = store.pendingBackupURL else { return }
        store.pendingBackupURL = nil
        inspectBackup(at: pending)
    }

    private func cleanupStagedRestoreFile() {
        if let url = stagedRestoreURL {
            try? FileManager.default.removeItem(at: url)
            stagedRestoreURL = nil
        }
    }

    private func startExport() {
        errorMessage = nil
        statusBanner = nil
        isBusy = true
        let shouldIncludeRime = includeRimePacks
        let rootDir = store.rootDirectory
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.0"

        Task {
            defer { isBusy = false }
            do {
                let result: (url: URL, manifest: BackupManifest) = try await Task.detached(priority: .userInitiated) {
                    let fm = FileManager.default
                    let exportDir = fm.temporaryDirectory.appendingPathComponent("FreeKeyBackups", isDirectory: true)
                    if fm.fileExists(atPath: exportDir.path) {
                        try? fm.removeItem(at: exportDir)
                    }
                    try fm.createDirectory(at: exportDir, withIntermediateDirectories: true)
                    let dest = exportDir.appendingPathComponent("FreeKeyBackup-\(UUID().uuidString.prefix(8)).freekeybackup", isDirectory: false)
                    let manifest = try FullBackupCodec.exportBackup(
                        rootDirectory: rootDir,
                        includeRimePacks: shouldIncludeRime,
                        appVersion: appVersion,
                        to: dest
                    )
                    return (url: dest, manifest: manifest)
                }.value

                exportDocument = FreeKeyBackupDocument(fileURL: result.url)
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.dateFormat = "yyyyMMdd-HHmm"
                exportFilename = "FreeKey-\(formatter.string(from: result.manifest.createdAt)).freekeybackup"
                isShowingExporter = true
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func inspectBackup(at url: URL) {
        errorMessage = nil
        statusBanner = nil
        cleanupStagedRestoreFile()

        // Copy security-scoped file into local temp storage while access is guaranteed.
        let accessed = url.startAccessingSecurityScopedResource()
        let tempCopyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-restore-import-\(UUID().uuidString).freekeybackup", isDirectory: false)
        do {
            try FileManager.default.copyItem(at: url, to: tempCopyURL)
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        } catch {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
            errorMessage = "读取备份文件失败：\(error.localizedDescription)"
            return
        }

        do {
            let manifest = try FullBackupCodec.inspectBackup(at: tempCopyURL)
            stagedRestoreURL = tempCopyURL
            inspectedManifest = manifest
        } catch {
            try? FileManager.default.removeItem(at: tempCopyURL)
            stagedRestoreURL = nil
            inspectedManifest = nil
            errorMessage = "备份文件校验失败：\(error.localizedDescription)"
        }
    }

    private func performRestore(from url: URL, mode: RestoreMode) {
        errorMessage = nil
        statusBanner = nil
        isBusy = true
        let rootDir = store.rootDirectory

        Task {
            defer { isBusy = false }
            do {
                let summary = try await Task.detached(priority: .userInitiated) {
                    try FullBackupCodec.restoreBackup(from: url, to: rootDir, mode: mode)
                }.value
                store.reloadFromStore()
                let modeTitle = (mode == .merge) ? "合并恢复" : "完全替换"
                statusBanner = "\(modeTitle)完成：已恢复 \(summary.importedPresets) 个方案、\(summary.importedSnippets) 条常用语、\(summary.importedCustomPhrases) 条快捷码"
                    + (summary.importedRimePacks > 0 ? "、\(summary.importedRimePacks) 个词库包。" : "。")
                inspectedManifest = nil
                cleanupStagedRestoreFile()
            } catch {
                errorMessage = "恢复失败：\(error.localizedDescription)"
            }
        }
    }
}

private struct FreeKeyBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.freeKeyBackup] }
    let fileURL: URL?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    init(configuration: ReadConfiguration) throws {
        self.fileURL = nil
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        guard let fileURL else {
            return FileWrapper(regularFileWithContents: Data())
        }
        return try FileWrapper(url: fileURL, options: .immediate)
    }
}
