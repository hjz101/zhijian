import Foundation
import KeyboardCore
import Observation

/// Manages user-defined snippets and Prompt templates synced via App Group `snippets.json`.
@MainActor
@Observable
final class SnippetLibraryViewModel {
    private let store: SnippetStore

    private(set) var items: [SnippetItem] = []
    var lastErrorMessage: String?

    init(store: SnippetStore) {
        self.store = store
        do {
            self.items = try store.seedStarterItemsIfEmpty()
        } catch {
            self.items = store.loadAll()
            self.lastErrorMessage = "加载常用语失败：\(error.localizedDescription)"
        }
    }

    convenience init() {
        self.init(store: SnippetStore(rootDirectory: PresetGalleryStore.defaultStorageRootURL()))
    }

    var categories: [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for item in items {
            if seen.insert(item.category).inserted {
                ordered.append(item.category)
            }
        }
        return ordered
    }

    func reload() {
        items = store.loadAll()
    }

    func add(title: String, content: String, category: String = "常用") {
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContent.isEmpty else {
            lastErrorMessage = "常用语内容不能为空。"
            return
        }
        let item = SnippetItem(
            title: title,
            content: content,
            category: category,
            updatedAt: Date()
        )
        do {
            lastErrorMessage = nil
            try store.upsert(item)
            reload()
        } catch {
            lastErrorMessage = "保存常用语失败：\(error.localizedDescription)"
        }
    }

    func update(_ item: SnippetItem) {
        let trimmedContent = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContent.isEmpty else {
            lastErrorMessage = "常用语内容不能为空。"
            return
        }
        var updated = item
        updated.updatedAt = Date()
        do {
            lastErrorMessage = nil
            try store.upsert(updated)
            reload()
        } catch {
            lastErrorMessage = "更新常用语失败：\(error.localizedDescription)"
        }
    }

    func delete(id: UUID) {
        do {
            lastErrorMessage = nil
            try store.delete(id: id)
            reload()
        } catch {
            lastErrorMessage = "删除常用语失败：\(error.localizedDescription)"
        }
    }
}
