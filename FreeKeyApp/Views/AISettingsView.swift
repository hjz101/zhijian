import KeyboardCore
import SwiftUI

/// Settings screen for F12 Live Translation and F13 AI Writing Assistant.
struct AISettingsView: View {
    @State private var viewModel = AISettingsViewModel()
    @State private var newPromptTitle = ""
    @State private var newPromptInstruction = ""
    @State private var isShowingAddPrompt = false

    var body: some View {
        Form {
            Section("推理引擎与默认翻译语言") {
                Picker("推理后端", selection: $viewModel.config.provider) {
                    ForEach(AIProviderKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .onChange(of: viewModel.config.provider) { _, _ in
                    viewModel.saveConfig()
                }

                Picker("默认目标语言（F12）", selection: $viewModel.config.targetLanguage) {
                    ForEach(TranslationLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }
                .onChange(of: viewModel.config.targetLanguage) { _, _ in
                    viewModel.saveConfig()
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("上下文最大截取字数")
                        Spacer()
                        Text("\(viewModel.config.maxContextCharacters) 字")
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(viewModel.config.maxContextCharacters) },
                            set: { viewModel.config.maxContextCharacters = Int($0.rounded()) }
                        ),
                        in: Double(AISettingsConfig.contextCharRange.lowerBound)...Double(AISettingsConfig.contextCharRange.upperBound),
                        step: 50,
                        onEditingChanged: { editing in
                            if !editing { viewModel.saveConfig() }
                        }
                    )
                }
            }

            Section {
                TextField("API Endpoint（留空使用官方默认地址）", text: $viewModel.config.endpointURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onChange(of: viewModel.config.endpointURL) { _, _ in viewModel.saveConfig() }
                    .onSubmit { viewModel.saveConfig() }

                TextField("模型名称（如 gpt-4o-mini / gemini-2.5-flash）", text: $viewModel.config.modelName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: viewModel.config.modelName) { _, _ in viewModel.saveConfig() }
                    .onSubmit { viewModel.saveConfig() }

                HStack {
                    SecureField(
                        viewModel.hasSavedAPIKey ? "已保存密钥（输入新密钥可覆盖）" : "输入个人 API Key（BYOK）",
                        text: $viewModel.apiKeyDraft
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    Button("保存") {
                        viewModel.saveAPIKey()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if viewModel.hasSavedAPIKey {
                    Button(role: .destructive) {
                        viewModel.clearAPIKey()
                    } label: {
                        Label("清除已保存的 API Key", systemImage: "key.slash")
                    }
                }

                Button {
                    Task {
                        await viewModel.runQuickConnectionTest()
                    }
                } label: {
                    HStack {
                        if viewModel.isTesting {
                            ProgressView()
                                .padding(.trailing, 4)
                        }
                        Text(viewModel.isTesting ? "正在测试连接…" : "测试翻译连接")
                    }
                }
                .disabled(viewModel.isTesting)
            } header: {
                Text("BYOK 接口配置（自带密钥）")
            } footer: {
                Text("隐私红线：FreeKey 不内置任何开发者密钥，仅在您主动点击键盘上的翻译/AI 按钮时才读取光标前有限文本。API Key 加密隔离保存，绝不写入 preset.json、.kbpack 或 .freekeybackup。")
            }

            if let status = viewModel.statusMessage {
                Section("状态") {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }

            if let error = viewModel.errorMessage {
                Section("提示") {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }

            Section {
                ForEach(viewModel.config.customPrompts) { preset in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(preset.title)
                            .font(.subheadline.weight(.medium))
                        Text(preset.instruction)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }
                .onDelete(perform: viewModel.deletePrompts)

                Button {
                    isShowingAddPrompt = true
                } label: {
                    Label("新增自定义 Prompt 指令", systemImage: "plus.circle")
                }
                .disabled(viewModel.config.customPrompts.count >= AISettingsConfig.maxCustomPrompts)

                Button("恢复默认 5 条指令") {
                    viewModel.resetDefaultPrompts()
                }
            } header: {
                Text("AI 润色快捷指令（\(viewModel.config.customPrompts.count)/\(AISettingsConfig.maxCustomPrompts)）")
            } footer: {
                Text("在方案编辑器中将「边打边译」或「AI 润色助手」加入顶栏工具栏或任意按键，即可在打字时一键呼出。")
            }
        }
        .navigationTitle("AI 助手与边打边译")
        .onDisappear {
            viewModel.saveConfig()
        }
        .sheet(isPresented: $isShowingAddPrompt) {
            NavigationStack {
                Form {
                    TextField("指令简称（如：转小红书风）", text: $newPromptTitle)
                    TextField("完整提示词（最多 300 字）", text: $newPromptInstruction, axis: .vertical)
                        .lineLimit(3...6)
                }
                .navigationTitle("新增 AI 指令")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") {
                            newPromptTitle = ""
                            newPromptInstruction = ""
                            isShowingAddPrompt = false
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("添加") {
                            viewModel.addPrompt(title: newPromptTitle, instruction: newPromptInstruction)
                            newPromptTitle = ""
                            newPromptInstruction = ""
                            isShowingAddPrompt = false
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}
