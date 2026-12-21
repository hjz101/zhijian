import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// Main preset gallery listing starter templates, saved user presets, QR/`FK1:`/`.kbpack` sharing, offline backup, and editor routing.
struct GalleryView: View {
    private enum GalleryAlert: Equatable {
        case rename(KeyboardPreset)
        case importSuccess(String)
        case error(String)

        var title: String {
            switch self {
            case .rename:
                return "重命名方案"
            case .importSuccess:
                return "已导入方案"
            case .error:
                return "操作提示"
            }
        }
    }

    @Bindable var store: PresetGalleryStore

    @State private var isShowingOnboarding = false
    @State private var isShowingFileImporter = false
    @State private var isShowingImportCodeSheet = false
    @State private var isShowingBackupRestore = false
    @State private var sharingPreset: KeyboardPreset?
    @State private var editingPreset: KeyboardPreset?
    @State private var activeAlert: GalleryAlert?
    @State private var renameDraft = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        isShowingOnboarding = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "keyboard.badge.ellipsis")
                                .font(.title2)
                                .foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("启用 FreeKey 系统键盘")
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("查看系统设置开启步骤与「完全访问」隐私说明")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("常用语、词库与备份") {
                    NavigationLink {
                        SnippetsView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("常用语与 Prompt 模板")
                                    .font(.subheadline.weight(.medium))
                                Text("在键盘顶栏一键上屏，无需开启完全访问")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "text.quote")
                                .foregroundStyle(.tint)
                        }
                    }

                    NavigationLink {
                        CustomPhrasesView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("个人快捷码与造词")
                                    .font(.subheadline.weight(.medium))
                                Text("输入缩写直出首位候选，支持 {{date}}/{{time}} 动态变量")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "bolt.badge.a")
                                .foregroundStyle(.tint)
                        }
                    }

                    NavigationLink {
                        DictionaryManagerView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("词库与多方案管理（Rime）")
                                    .font(.subheadline.weight(.medium))
                                Text("内置全拼/小鹤/自然码/九宫格 · 支持 .zip / .dict.yaml / .txt 细胞词库")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "books.vertical")
                                .foregroundStyle(.tint)
                        }
                    }

                    NavigationLink {
                        AISettingsView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("AI 助手与边打边译")
                                    .font(.subheadline.weight(.medium))
                                Text("端侧优先 / BYOK 自带密钥 · 实时翻译、润色与自定义 Prompt")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "sparkles")
                                .foregroundStyle(.tint)
                        }
                    }

                    NavigationLink {
                        BackupRestoreView(store: store)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("离线全量备份与恢复")
                                    .font(.subheadline.weight(.medium))
                                Text("一键打包方案、常用语与快捷码为 .freekeybackup，零云端上传")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "archivebox")
                                .foregroundStyle(.tint)
                        }
                    }
                }

                Section("我的方案（\(store.presets.count)）") {
                    ForEach(store.presets) { preset in
                        PresetCardRow(
                            preset: preset,
                            isApplied: preset.id == store.appliedPresetId,
                            canDelete: store.presets.count > 1,
                            store: store,
                            onApply: { store.apply(id: preset.id) },
                            onEdit: { editingPreset = preset },
                            onShareCode: { sharingPreset = preset },
                            onDuplicate: { _ = store.duplicate(id: preset.id) },
                            onRename: {
                                renameDraft = preset.name
                                activeAlert = .rename(preset)
                            },
                            onDelete: { store.delete(id: preset.id) }
                        )
                    }
                }

                Section("内置起手模板") {
                    ForEach(StarterTemplates.all) { template in
                        StarterTemplateRow(template: template) {
                            let created = store.createFromTemplate(template)
                            editingPreset = created
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("FreeKey")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            isShowingImportCodeSheet = true
                        } label: {
                            Label("导入分享码 / 二维码", systemImage: "qrcode.viewfinder")
                        }

                        Button {
                            isShowingFileImporter = true
                        } label: {
                            Label("导入 .kbpack 文件", systemImage: "doc.badge.plus")
                        }

                        Divider()

                        Button {
                            isShowingBackupRestore = true
                        } label: {
                            Label("备份与恢复 (.freekeybackup)", systemImage: "archivebox")
                        }
                    } label: {
                        Label("导入与备份", systemImage: "square.and.arrow.down")
                    }

                    Button {
                        isShowingOnboarding = true
                    } label: {
                        Label("开启键盘指南", systemImage: "questionmark.circle")
                    }
                }
            }
            .sheet(isPresented: $isShowingOnboarding) {
                OnboardingSheet()
            }
            .sheet(item: $sharingPreset) { preset in
                SharePresetSheet(preset: preset, store: store)
            }
            .sheet(isPresented: $isShowingImportCodeSheet) {
                ImportPresetSheet(store: store)
            }
            .navigationDestination(isPresented: $isShowingBackupRestore) {
                BackupRestoreView(store: store)
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.kbpack],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case let .success(urls):
                    guard let url = urls.first else { return }
                    _ = try? store.importKBPack(from: url)
                case let .failure(error):
                    store.lastErrorMessage = "选择文件失败：\(error.localizedDescription)"
                }
            }
            .navigationDestination(item: $editingPreset) { preset in
                FreeCanvasEditorView(preset: preset, store: store)
            }
            .alert(
                activeAlert?.title ?? "",
                isPresented: Binding(
                    get: { activeAlert != nil },
                    set: { isPresented in
                        if !isPresented {
                            clearActiveAlert()
                        }
                    }
                ),
                presenting: activeAlert
            ) { alert in
                switch alert {
                case let .rename(preset):
                    TextField("方案名称", text: $renameDraft)
                    Button("取消", role: .cancel) {
                        clearActiveAlert()
                    }
                    Button("保存") {
                        store.rename(id: preset.id, to: renameDraft)
                        clearActiveAlert()
                    }
                case .importSuccess:
                    Button("好的", role: .cancel) {
                        clearActiveAlert()
                    }
                case .error:
                    Button("确定", role: .cancel) {
                        clearActiveAlert()
                    }
                }
            } message: { alert in
                switch alert {
                case .rename:
                    EmptyView()
                case let .importSuccess(name):
                    Text("已将「\(name)」保存为新方案，当前键盘方案保持不变。")
                case let .error(message):
                    Text(message)
                }
            }
            .onAppear {
                syncStoreAlerts()
                if store.pendingBackupURL != nil {
                    isShowingBackupRestore = true
                }
            }
            .onChange(of: store.pendingBackupURL) { _, newValue in
                if newValue != nil {
                    isShowingBackupRestore = true
                }
            }
            .onChange(of: store.lastImportedPresetName) { _, newValue in
                guard let name = newValue else { return }
                isShowingOnboarding = false
                activeAlert = .importSuccess(name)
            }
            .onChange(of: store.lastErrorMessage) { _, newValue in
                guard let message = newValue else { return }
                isShowingOnboarding = false
                activeAlert = .error(message)
            }
        }
    }

    private func syncStoreAlerts() {
        if let message = store.lastErrorMessage {
            isShowingOnboarding = false
            activeAlert = .error(message)
        } else if let name = store.lastImportedPresetName {
            isShowingOnboarding = false
            activeAlert = .importSuccess(name)
        }
    }

    private func clearActiveAlert() {
        switch activeAlert {
        case .importSuccess:
            store.lastImportedPresetName = nil
        case .error:
            store.lastErrorMessage = nil
        case .rename, .none:
            break
        }
        activeAlert = nil
    }
}

private struct PresetCardRow: View {
    let preset: KeyboardPreset
    let isApplied: Bool
    let canDelete: Bool
    let store: PresetGalleryStore
    let onApply: () -> Void
    let onEdit: () -> Void
    let onShareCode: () -> Void
    let onDuplicate: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                PresetSwatchView(palette: preset.skin.light)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(preset.name)
                            .font(.headline)
                            .lineLimit(1)

                        if isApplied {
                            Text("当前应用")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                                .foregroundStyle(.tint)
                        }
                    }

                    let mainKeyCount = preset.layers[.main]?.keys.count ?? 0
                    Text("\(mainKeyCount) 个主键 · 竖屏高度 \(Int(preset.canvas.portraitHeight)) pt")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                Menu {
                    Button(action: onRename) {
                        Label("重命名", systemImage: "pencil")
                    }
                    Button(action: onDuplicate) {
                        Label("复制副本", systemImage: "doc.on.doc")
                    }
                    Button(action: onShareCode) {
                        Label("分享二维码 / 分享码", systemImage: "qrcode")
                    }
                    ShareLink(
                        item: KBPackTransferable(presetId: preset.id, store: store),
                        preview: SharePreview(preset.name, image: Image(systemName: "keyboard"))
                    ) {
                        Label("分享 .kbpack", systemImage: "square.and.arrow.up")
                    }
                    if canDelete {
                        Divider()
                        Button(role: .destructive, action: onDelete) {
                            Label("删除方案", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
            }

            HStack(spacing: 10) {
                Button(action: onApply) {
                    Text(isApplied ? "已应用到键盘" : "应用到键盘")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isApplied)

                Button(action: onEdit) {
                    Label("编辑", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct StarterTemplateRow: View {
    let template: KeyboardPreset
    let onUseTemplate: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PresetSwatchView(palette: template.skin.light)

            VStack(alignment: .leading, spacing: 3) {
                Text(template.name)
                    .font(.headline)
                Text(subtitle(for: template))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("新建", action: onUseTemplate)
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.vertical, 4)
    }

    private func subtitle(for template: KeyboardPreset) -> String {
        switch template.id {
        case StarterTemplates.standard26Key().id:
            return "经典 26 键，均衡易用"
        case StarterTemplates.largeKeyAntiMistouch().id:
            return "加高键区与间距，减少误触"
        case StarterTemplates.oneHandedRight().id:
            return "单手偏右 + 左侧快捷栏"
        case StarterTemplates.translucentGlass().id:
            return "渐变毛玻璃半透明质感"
        case StarterTemplates.t9NineKey().id:
            return "经典九宫格拼音（2–9 合键）"
        case StarterTemplates.compact14Key().id:
            return "14 键双字母合键大热区，单手大键位"
        case StarterTemplates.compact18Key().id:
            return "18 键紧凑布局，兼顾键宽与定位"
        case StarterTemplates.wubi86Reference().id:
            return "五笔 86 键位参考（25 字根区 + Z 键）"
        case StarterTemplates.stroke5Key().id:
            return "一丨丿丶乙五笔画大键布局"
        default:
            return "起手布局模板"
        }
    }
}

private struct PresetSwatchView: View {
    let palette: ThemePalette

    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(backdropFill)
            .overlay {
                HStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.fromHex(palette.keyStyle.fillColor))
                            .frame(width: 10, height: 14)
                    }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            }
            .frame(width: 52, height: 38)
    }

    private var backdropFill: AnyShapeStyle {
        switch palette.background {
        case let .solid(hex):
            return AnyShapeStyle(Color.fromHex(hex))
        case let .linearGradient(startHex, endHex, _):
            return AnyShapeStyle(
                LinearGradient(
                    colors: [Color.fromHex(startHex), Color.fromHex(endHex)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .image:
            return AnyShapeStyle(Color.secondary.opacity(0.25))
        }
    }
}

private struct KBPackTransferable: Transferable {
    let presetId: UUID
    let store: PresetGalleryStore

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .kbpack) { item in
            let url = try await item.store.exportKBPack(id: item.presetId)
            return SentTransferredFile(url)
        }
    }
}
