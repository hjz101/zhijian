import KeyboardCore
import SwiftUI

/// Management screen for reusable phrases and Prompt templates synced to the keyboard extension.
struct SnippetsView: View {
    @State private var viewModel = SnippetLibraryViewModel()
    @State private var selectedCategory: String?
    @State private var editingSnippet: SnippetItem?
    @State private var isAddingNew = false

    private var filteredItems: [SnippetItem] {
        guard let selectedCategory else { return viewModel.items }
        return viewModel.items.filter { $0.category == selectedCategory }
    }

    var body: some View {
        List {
            Section {
                Text("在此编辑的常用语与 Prompt 模板会立即同步到系统键盘顶栏「常用语」面板，无需开启「完全访问」。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if viewModel.categories.count > 1 {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            categoryChip(title: "全部", isSelected: selectedCategory == nil) {
                                selectedCategory = nil
                            }
                            ForEach(viewModel.categories, id: \.self) { category in
                                categoryChip(title: category, isSelected: selectedCategory == category) {
                                    selectedCategory = category
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section("常用语列表（\(filteredItems.count)）") {
                if filteredItems.isEmpty {
                    Text("暂无常用语，点击右上角「+」新增。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredItems) { item in
                        Button {
                            editingSnippet = item
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.title)
                                        .font(.headline)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text(item.category)
                                        .font(.caption2)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.secondary.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }
                                Text(item.content)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 2)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                viewModel.delete(id: item.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("常用语与模板")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isAddingNew = true
                } label: {
                    Label("新增", systemImage: "plus")
                }
            }
        }
        .sheet(isPresented: $isAddingNew) {
            SnippetEditorSheet(initialItem: nil) { title, content, category in
                viewModel.add(title: title, content: content, category: category)
            }
        }
        .sheet(item: $editingSnippet) { item in
            SnippetEditorSheet(initialItem: item) { title, content, category in
                var updated = item
                updated.title = title
                updated.content = content
                updated.category = category
                viewModel.update(updated)
            }
        }
        .onChange(of: viewModel.categories) { _, newCategories in
            if let selected = selectedCategory, !newCategories.contains(selected) {
                selectedCategory = nil
            }
        }
        .alert(
            "提示",
            isPresented: Binding(
                get: { viewModel.lastErrorMessage != nil },
                set: { if !$0 { viewModel.lastErrorMessage = nil } }
            )
        ) {
            Button("确定", role: .cancel) {
                viewModel.lastErrorMessage = nil
            }
        } message: {
            Text(viewModel.lastErrorMessage ?? "")
        }
    }

    private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    isSelected ? Color.accentColor : Color.secondary.opacity(0.14),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

private struct SnippetEditorSheet: View {
    let initialItem: SnippetItem?
    let onSave: (String, String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var category: String
    @State private var content: String

    init(initialItem: SnippetItem?, onSave: @escaping (String, String, String) -> Void) {
        self.initialItem = initialItem
        self.onSave = onSave
        _title = State(initialValue: initialItem?.title ?? "")
        _category = State(initialValue: initialItem?.category ?? "常用")
        _content = State(initialValue: initialItem?.content ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("标题（如：收货地址、AI 润色）", text: $title)
                    TextField("分类（如：个人信息、Prompt）", text: $category)
                }
                Section("上屏内容") {
                    TextEditor(text: $content)
                        .frame(minHeight: 120)
                }
            }
            .navigationTitle(initialItem == nil ? "新增常用语" : "编辑常用语")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(title, content, category)
                        dismiss()
                    }
                    .disabled(content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}
