import Foundation
import KeyboardCore
import Observation

/// Manages user-defined custom abbreviation shortcuts (`custom_phrases.json`) synced to the keyboard extension.
@MainActor
@Observable
final class CustomPhrasesViewModel {
    private let store: CustomPhraseStore

    private(set) var items: [CustomPhrase] = []
    var lastErrorMessage: String?

    init(store: CustomPhraseStore) {
        self.store = store
        do {
            self.items = try store.seedStarterItemsIfEmpty()
        } catch {
            self.items = store.loadAll()
            self.lastErrorMessage = "加载个人快捷码失败：\(error.localizedDescription)"
        }
    }

    convenience init() {
        self.init(store: CustomPhraseStore(rootDirectory: PresetGalleryStore.defaultStorageRootURL()))
    }

    func reload() {
        items = store.loadAll()
    }

    func add(code: String, text: String, priority: Int = 200) {
        let candidate = CustomPhrase(code: code, text: text, priority: priority).sanitized()
        guard !candidate.code.isEmpty else {
            lastErrorMessage = "快捷码仅支持英文字母或数字（例如 yx、dz、rq）。"
            return
        }
        guard !candidate.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            lastErrorMessage = "上屏文本不能为空。"
            return
        }
        do {
            lastErrorMessage = nil
            try store.upsert(candidate)
            reload()
        } catch {
            lastErrorMessage = "保存快捷码失败：\(error.localizedDescription)"
        }
    }

    func update(_ item: CustomPhrase) {
        let candidate = item.sanitized()
        guard !candidate.code.isEmpty else {
            lastErrorMessage = "快捷码仅支持英文字母或数字。"
            return
        }
        guard !candidate.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            lastErrorMessage = "上屏文本不能为空。"
            return
        }
        do {
            lastErrorMessage = nil
            try store.upsert(candidate)
            reload()
        } catch {
            lastErrorMessage = "更新快捷码失败：\(error.localizedDescription)"
        }
    }

    func delete(id: UUID) {
        do {
            lastErrorMessage = nil
            try store.delete(id: id)
            reload()
        } catch {
            lastErrorMessage = "删除快捷码失败：\(error.localizedDescription)"
        }
    }
}
