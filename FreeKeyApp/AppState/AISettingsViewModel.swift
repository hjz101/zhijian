import Foundation
import KeyboardCore
import Observation

/// Manages F12 Live Translation & F13 AI Writing Assistant configuration in `FreeKeyApp`.
/// Non-secret settings persist to App Group `ai_settings.json`; API keys persist strictly via `AISecretVault`.
@MainActor
@Observable
final class AISettingsViewModel {
    private let store: AISettingsStore
    private let rootDirectory: URL

    var config: AISettingsConfig
    var apiKeyDraft: String = ""
    private(set) var hasSavedAPIKey: Bool = false
    private(set) var isTesting: Bool = false
    var statusMessage: String?
    var errorMessage: String?

    init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
        self.store = AISettingsStore(rootDirectory: rootDirectory)
        self.config = store.load()
        self.hasSavedAPIKey = AISecretVault.hasAIKey(rootDirectory: rootDirectory)
    }

    convenience init() {
        self.init(rootDirectory: PresetGalleryStore.defaultStorageRootURL())
    }

    func saveConfig() {
        do {
            let clean = config.sanitized()
            try store.save(clean)
            config = clean
            errorMessage = nil
        } catch {
            errorMessage = "保存 AI 配置失败：\(error.localizedDescription)"
        }
    }

    func saveAPIKey() {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = "请输入非空 API Key，或点击「清除密钥」。"
            return
        }
        if AISecretVault.saveAIKey(trimmed, rootDirectory: rootDirectory) {
            apiKeyDraft = ""
            hasSavedAPIKey = true
            errorMessage = nil
            statusMessage = "API Key 已安全加密保存（不会写入方案文件或备份包）。"
        } else {
            errorMessage = "保存 API Key 失败，请重试。"
        }
    }

    func clearAPIKey() {
        _ = AISecretVault.deleteAIKey(rootDirectory: rootDirectory)
        apiKeyDraft = ""
        hasSavedAPIKey = false
        errorMessage = nil
        statusMessage = "已清除本地保存的 API Key。"
    }

    func addPrompt(title: String, instruction: String) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty, !cleanInstruction.isEmpty else {
            errorMessage = "请填写指令标题与提示词内容。"
            return
        }
        guard config.customPrompts.count < AISettingsConfig.maxCustomPrompts else {
            errorMessage = "最多支持 \(AISettingsConfig.maxCustomPrompts) 条快捷指令。"
            return
        }
        config.customPrompts.append(AIPromptPreset(title: cleanTitle, instruction: cleanInstruction))
        saveConfig()
        statusMessage = "已添加快捷指令「\(cleanTitle)」。"
    }

    func deletePrompts(at offsets: IndexSet) {
        var updated = config.customPrompts
        for idx in offsets.sorted(by: >) where updated.indices.contains(idx) {
            updated.remove(at: idx)
        }
        config.customPrompts = updated.isEmpty ? AIPromptPreset.defaultPresets : updated
        saveConfig()
    }

    func resetDefaultPrompts() {
        config.customPrompts = AIPromptPreset.defaultPresets
        saveConfig()
        statusMessage = "已恢复默认 5 条 AI 快捷指令。"
    }

    func runQuickConnectionTest() async {
        guard !isTesting else { return }
        saveConfig()
        isTesting = true
        statusMessage = nil
        errorMessage = nil
        defer { isTesting = false }

        let key = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? AISecretVault.loadAIKey(rootDirectory: rootDirectory)
            : apiKeyDraft
        do {
            let result = try await AIAssistService.translate(
                text: "你好，这是 FreeKey 键盘测试。",
                targetLanguage: config.targetLanguage,
                config: config,
                apiKey: key,
                hasFullAccess: true
            )
            statusMessage = "连接成功（\(result.engineLabel)）：\(result.outputText)"
        } catch let aiErr as AIServiceError {
            errorMessage = aiErr.userMessage
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
