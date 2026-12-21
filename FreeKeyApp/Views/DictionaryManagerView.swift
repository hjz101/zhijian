import KeyboardCore
import SwiftUI
import UniformTypeIdentifiers

/// Management screen for built-in MIT Simplified Pinyin and user-imported external Rime packs.
struct DictionaryManagerView: View {
    private enum DictAlert: Equatable {
        case success(String)
        case error(String)

        var title: String {
            switch self {
            case .success: return "导入成功"
            case .error: return "词库提示"
            }
        }

        var message: String {
            switch self {
            case let .success(msg), let .error(msg): return msg
            }
        }
    }

    @State private var viewModel = DictionaryManagerViewModel()
    @State private var isShowingImporter = false
    @State private var activeAlert: DictAlert?

    private var importContentTypes: [UTType] {
        var types: [UTType] = [.zip, .plainText, .data]
        if let yamlType = UTType(filenameExtension: "yaml") {
            types.insert(yamlType, at: 1)
        }
        return types
    }

    var body: some View {
        List {
            if viewModel.isImporting {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("正在编译并校验 Rime 词库…")
                                .font(.subheadline.weight(.medium))
                            Text("大型词库可能需要几秒钟，请勿关闭页面")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section("内置多模态方案（共享 6.5 万 MIT 词库）") {
                ForEach(BuiltinRimeSchema.allCases) { schema in
                    let slot = RimeSchemaSlot.builtin(schemaId: schema.rawValue, name: schema.displayName)
                    let isSelected = (viewModel.activePackId == nil && viewModel.activeBuiltinSchemaId == schema.rawValue)
                    let isInSlots = viewModel.quickSlots.contains(slot)
                    HStack(spacing: 10) {
                        Button {
                            viewModel.activateBuiltinSchema(schema)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(schema.displayName)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Text(schema.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                        .disabled(viewModel.isImporting)

                        Button {
                            viewModel.toggleQuickSlot(slot)
                        } label: {
                            Image(systemName: isInSlots ? "star.fill" : "star")
                                .foregroundStyle(isInSlots ? .orange : .secondary)
                        }
                        .buttonStyle(.borderless)
                        .disabled(viewModel.isImporting)
                        .accessibilityLabel(isInSlots ? "移出快捷轮切槽位" : "加入快捷轮切槽位")
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("快捷轮切槽位（\(viewModel.quickSlots.count)/3）") {
                Text("星标选中的方案可在键盘顶栏或自定义按键中一键轮切（最多 3 个，可混排内置与外部方案）。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("外部导入词库（\(viewModel.packs.count)）") {
                if viewModel.packs.isEmpty {
                    Text("支持导入 Rime 方案压缩包（.zip）、单个词库（.dict.yaml）或纯文本细胞词库（.txt，每行「词条 拼音 词频」或纯汉字词表）。主 App 会离线编译校验后安全同步给键盘。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.packs) { pack in
                        let slot = RimeSchemaSlot.external(packId: pack.id)
                        let isInSlots = viewModel.quickSlots.contains(slot)
                        HStack(spacing: 10) {
                            Button {
                                viewModel.activate(id: pack.id)
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(pack.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                        Text("方案：\(pack.schemaId) · \(DictionaryManagerViewModel.formatBytes(pack.compiledSizeBytes))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if viewModel.activePackId == pack.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                            .disabled(viewModel.isImporting)

                            Button {
                                viewModel.toggleQuickSlot(slot)
                            } label: {
                                Image(systemName: isInSlots ? "star.fill" : "star")
                                    .foregroundStyle(isInSlots ? .orange : .secondary)
                            }
                            .buttonStyle(.borderless)
                            .disabled(viewModel.isImporting)
                        }
                        .padding(.vertical, 2)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                viewModel.delete(id: pack.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .disabled(viewModel.isImporting)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("词库管理")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingImporter = true
                } label: {
                    Label("导入词库", systemImage: "square.and.arrow.down")
                }
                .disabled(viewModel.isImporting)
            }
        }
        .fileImporter(
            isPresented: $isShowingImporter,
            allowedContentTypes: importContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case let .success(urls):
                guard let url = urls.first else { return }
                Task {
                    await viewModel.importPack(from: url)
                }
            case let .failure(error):
                viewModel.lastErrorMessage = "选择词库文件失败：\(error.localizedDescription)"
            }
        }
        .onChange(of: viewModel.lastErrorMessage) { _, msg in
            if let msg { activeAlert = .error(msg) }
        }
        .onChange(of: viewModel.lastSuccessMessage) { _, msg in
            if let msg { activeAlert = .success(msg) }
        }
        .alert(
            activeAlert?.title ?? "",
            isPresented: Binding(
                get: { activeAlert != nil },
                set: { if !$0 { clearAlert() } }
            ),
            presenting: activeAlert
        ) { _ in
            Button("确定", role: .cancel) { clearAlert() }
        } message: { alert in
            Text(alert.message)
        }
    }

    private func clearAlert() {
        viewModel.lastErrorMessage = nil
        viewModel.lastSuccessMessage = nil
        activeAlert = nil
    }
}
