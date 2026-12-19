import KeyboardCore
import SwiftUI

/// Management screen for personal custom phrases / abbreviation codes synced read-only to the keyboard.
struct CustomPhrasesView: View {
    @State private var viewModel = CustomPhrasesViewModel()
    @State private var editingItem: CustomPhrase?
    @State private var isAddingNew = false

    var body: some View {
        List {
            Section {
                Text("输入对应快捷码（如 yx、rq、sj）时，候选栏第 1 位会立即置顶显示对应文本。支持动态变量：{{date}}、{{time}}、{{datetime}}、{{weekday}}、{{clipboard}}。无需开启完全访问。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("个人快捷码（\(viewModel.items.count)）") {
                if viewModel.items.isEmpty {
                    Text("暂无快捷码，点击右上角「+」新增。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.items) { item in
                        Button {
                            editingItem = item
                        } label: {
                            HStack(spacing: 12) {
                                Text(item.code)
                                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                                    .foregroundStyle(.tint)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.text)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Text("优先级 \(item.priority)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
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
        .navigationTitle("个人快捷码")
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
            CustomPhraseEditorSheet(initialItem: nil) { code, text, priority in
                viewModel.add(code: code, text: text, priority: priority)
            }
        }
        .sheet(item: $editingItem) { item in
            CustomPhraseEditorSheet(initialItem: item) { code, text, priority in
                var updated = item
                updated.code = code
                updated.text = text
                updated.priority = priority
                viewModel.update(updated)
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
}

private struct CustomPhraseEditorSheet: View {
    let initialItem: CustomPhrase?
    let onSave: (String, String, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var code: String
    @State private var text: String
    @State private var priority: Int

    init(initialItem: CustomPhrase?, onSave: @escaping (String, String, Int) -> Void) {
        self.initialItem = initialItem
        self.onSave = onSave
        _code = State(initialValue: initialItem?.code ?? "")
        _text = State(initialValue: initialItem?.text ?? "")
        _priority = State(initialValue: initialItem?.priority ?? 200)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("触发编码") {
                    TextField("英文字母或数字（如 yx / dz / rq）", text: $code)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Stepper("优先级：\(priority)", value: $priority, in: 1...999, step: 10)
                }
                Section("上屏内容（支持 {{date}} / {{time}} / {{weekday}}）") {
                    TextEditor(text: $text)
                        .frame(minHeight: 100)
                }
            }
            .navigationTitle(initialItem == nil ? "新增快捷码" : "编辑快捷码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(code, text, priority)
                        dismiss()
                    }
                    .disabled(
                        CustomPhrase(code: code, text: text).sanitized().code.isEmpty
                            || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}
