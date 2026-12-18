import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// Main preset gallery listing starter templates, saved user presets, `.kbpack` sharing/import, and editor routing.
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

                Section("我的方案（\(store.presets.count)）") {
                    ForEach(store.presets) { preset in
                        PresetCardRow(
                            preset: preset,
                            isApplied: preset.id == store.appliedPresetId,
                            canDelete: store.presets.count > 1,
                            store: store,
                            onApply: { store.apply(id: preset.id) },
                            onEdit: { editingPreset = preset },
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
                    Button {
                        isShowingFileImporter = true
                    } label: {
                        Label("导入", systemImage: "square.and.arrow.down")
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
                PresetEditorPlaceholderView(preset: preset, store: store)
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

private struct PresetEditorPlaceholderView: View {
    let preset: KeyboardPreset
    let store: PresetGalleryStore

    @State private var nameDraft: String
    @Environment(\.dismiss) private var dismiss

    init(preset: KeyboardPreset, store: PresetGalleryStore) {
        self.preset = preset
        self.store = store
        _nameDraft = State(initialValue: preset.name)
    }

    var body: some View {
        Form {
            Section("方案名称") {
                TextField("输入方案名称", text: $nameDraft)
            }

            Section("当前参数摘要") {
                LabeledContent("主键数量", value: "\(preset.layers[.main]?.keys.count ?? 0)")
                LabeledContent("竖屏高度", value: "\(Int(preset.canvas.portraitHeight)) pt")
                LabeledContent("吸附容差", value: "\(Int(preset.canvas.snapGapRadius)) pt")
            }

            Section {
                Text("自由画布可视化编辑器（拖拽键位、缩放大小、换肤与工具栏配置）将在下一步接入。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("编辑方案")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    var updated = preset
                    updated.name = nameDraft
                    store.saveAndSync(updated)
                    dismiss()
                }
            }
        }
    }
}

private extension Color {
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
}
