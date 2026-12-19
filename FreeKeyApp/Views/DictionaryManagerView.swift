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

            Section("内置词库（默认）") {
                Button {
                    viewModel.activate(id: nil)
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("FreeKey 自由拼音（MIT 6.5 万高频词）")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("内置简体全拼 · 含真实语料词频 · 离线零依赖")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if viewModel.activePackId == nil {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.tint)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("外部导入词库（\(viewModel.packs.count)）") {
                if viewModel.packs.isEmpty {
                    Text("支持导入 Rime 方案压缩包（.zip）或单个词库文件（.dict.yaml），如雾凇拼音、小鹤双拼、五笔等。主 App 会离线编译后安全同步给键盘。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.packs) { pack in
                        Button {
                            viewModel.activate(id: pack.id)
                        } label: {
                            HStack(spacing: 12) {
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
                            .padding(.vertical, 2)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                viewModel.delete(id: pack.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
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
