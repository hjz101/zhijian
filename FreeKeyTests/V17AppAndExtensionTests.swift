import CoreGraphics
import Foundation
import InputEngine
import KeyboardCore
import KeyboardRenderer
import Testing
@testable import FreeKeyApp

@Suite("FreeKey v1.7 AI Settings, Overlays & Cell Dict Integration Tests")
@MainActor
struct V17AppAndExtensionTests {
    @Test("AISettingsViewModel persists non-secret config, isolates API key in AISecretVault, and manages prompts")
    func testAISettingsViewModelCRUDAndSecretIsolation() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v17-app-ai-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let vm = AISettingsViewModel(rootDirectory: dir)
        vm.config.provider = .openAICompatible
        vm.config.endpointURL = "https://api.example.com/v1"
        vm.config.modelName = "gpt-4o-mini"
        vm.config.targetLanguage = .ja
        vm.config.maxContextCharacters = 250
        vm.saveConfig()

        vm.apiKeyDraft = "sk-v17-secret-never-in-json"
        vm.saveAPIKey()
        #expect(vm.hasSavedAPIKey == true)
        #expect(vm.apiKeyDraft.isEmpty)

        // Verify ai_settings.json never contains the secret.
        let settingsJSON = try String(contentsOf: dir.appendingPathComponent("ai_settings.json"), encoding: .utf8)
        #expect(!settingsJSON.contains("sk-v17-secret-never-in-json"))

        // Verify FullBackupCodec never exports API secrets.
        let backupURL = dir.appendingPathComponent("test.freekeybackup")
        _ = try FullBackupCodec.exportBackup(
            rootDirectory: dir,
            includeRimePacks: false,
            appVersion: "1.7.0",
            to: backupURL
        )
        let backupBytes = try Data(contentsOf: backupURL)
        #expect(backupBytes.range(of: Data("sk-v17-secret-never-in-json".utf8)) == nil)

        // Add & reset custom prompt.
        let baseCount = vm.config.customPrompts.count
        vm.addPrompt(title: "小红书体", instruction: "改写为活泼短句风格")
        #expect(vm.config.customPrompts.count == baseCount + 1)

        // Reload in fresh ViewModel instance.
        let reloaded = AISettingsViewModel(rootDirectory: dir)
        #expect(reloaded.config.provider == .openAICompatible)
        #expect(reloaded.config.targetLanguage == .ja)
        #expect(reloaded.config.maxContextCharacters == 250)
        #expect(reloaded.hasSavedAPIKey == true)
        #expect(reloaded.config.customPrompts.contains(where: { $0.title == "小红书体" }))

        reloaded.clearAPIKey()
        #expect(reloaded.hasSavedAPIKey == false)
    }

    @Test("FreeCanvasKeyboardView presents Translation and AI Assist overlays mutually exclusively beneath top bar")
    func testV17OverlaysMutualExclusionAndLayout() {
        let view = FreeCanvasKeyboardView(
            preset: StarterTemplates.standard26Key(),
            activeLayer: .main,
            isDarkAppearance: false,
            needsInputModeSwitchKey: false,
            renderMode: .interactive,
            assetResolver: { _ in nil },
            availablePresets: []
        )
        view.frame = CGRect(x: 0, y: 0, width: 393, height: 300)
        view.layoutIfNeeded()

        view.presentTranslationOverlay()
        view.layoutIfNeeded()
        #expect(!view.translationOverlay.isHidden)
        #expect(view.aiAssistOverlay.isHidden)
        #expect(view.textEditOverlay.isHidden)
        #expect(view.translationOverlay.frame.minY >= view.topBarView.frame.maxY - 0.5)

        view.presentAIAssistOverlay()
        view.layoutIfNeeded()
        #expect(view.translationOverlay.isHidden)
        #expect(!view.aiAssistOverlay.isHidden)
        #expect(view.aiAssistOverlay.frame.minY >= view.topBarView.frame.maxY - 0.5)

        view.dismissAllOverlays()
        #expect(view.translationOverlay.isHidden)
        #expect(view.aiAssistOverlay.isHidden)
    }

    @Test("DictionaryManagerViewModel imports a .txt cell dictionary end-to-end")
    func testDictionaryManagerImportsTxtCellDict() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v17-dict-vm-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = RimePackStore(rootDirectory: dir.appendingPathComponent("store", isDirectory: true))
        let vm = DictionaryManagerViewModel(store: store)

        let txtURL = dir.appendingPathComponent("finance_terms.txt")
        let content = """
        啊\ta\t1000
        资产负债表\tzi chan fu zhai biao\t8000
        现金流 xian jin liu 7500
        """
        try Data(content.utf8).write(to: txtURL)

        await vm.importPack(from: txtURL, displayName: "财务专业词库")
        #expect(vm.lastErrorMessage == nil)
        #expect(vm.packs.count == 1)
        #expect(vm.packs.first?.name == "财务专业词库")
    }
}
