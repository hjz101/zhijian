import Contacts
import Foundation
import KeyboardCore
import Observation

/// Manages user-defined custom abbreviation shortcuts (`custom_phrases.json`) synced to the keyboard extension.
@MainActor
@Observable
final class CustomPhrasesViewModel {
    private let store: CustomPhraseStore

    private(set) var items: [CustomPhrase] = []
    private(set) var isImportingContacts: Bool = false
    var lastErrorMessage: String?
    var statusMessage: String?

    var contactImportedCount: Int {
        items.filter(\.isContactImported).count
    }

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

    /// Explicitly requests Contacts access (Main App only), reads ONLY name fields
    /// (familyName / givenName / nickname; never phone/email/address), and merges
    /// deduplicated full-pinyin + initials entries into local `CustomPhraseStore`.
    func importContactNames() async {
        guard !isImportingContacts else { return }
        isImportingContacts = true
        defer { isImportingContacts = false }

        lastErrorMessage = nil
        statusMessage = nil

        let status = CNContactStore.authorizationStatus(for: .contacts)
        switch status {
        case .denied, .restricted:
            lastErrorMessage = "未获得通讯录权限，请在「系统设置 → 隐私与安全性 → 通讯录」中允许 FreeKey 访问。"
            return
        case .notDetermined:
            do {
                let granted = try await CNContactStore().requestAccess(for: .contacts)
                guard granted else {
                    lastErrorMessage = "您未授权访问通讯录，本次未读取任何联系人。"
                    return
                }
            } catch {
                lastErrorMessage = "请求通讯录权限失败：\(error.localizedDescription)"
                return
            }
        case .authorized, .limited:
            break
        @unknown default:
            break
        }

        do {
            let records = try await Task.detached(priority: .userInitiated) {
                try Self.fetchContactNameRecords()
            }.value
            let added = importContactRecords(records)
            if added > 0 {
                statusMessage = "已成功导入 \(added) 条联系人姓名词条（仅姓名，纯本地存储）。"
            } else {
                statusMessage = "未发现新的可导入中文联系人姓名（已自动去重）。"
            }
        } catch {
            lastErrorMessage = "读取通讯录失败：\(error.localizedDescription)"
        }
    }

    /// Merges pre-extracted contact name records into `CustomPhraseStore` (also used by unit tests).
    @discardableResult
    func importContactRecords(_ records: [ContactNameRecord]) -> Int {
        let generated = ContactNameImporter.buildPhrases(from: records, existing: items)
        guard !generated.isEmpty else { return 0 }
        do {
            lastErrorMessage = nil
            var merged = items
            merged.append(contentsOf: generated)
            try store.saveAll(merged)
            reload()
            return generated.count
        } catch {
            lastErrorMessage = "保存联系人词条失败：\(error.localizedDescription)"
            return 0
        }
    }

    /// Removes all phrases previously imported from Contacts while keeping manually created phrases intact.
    func removeContactImportedPhrases() {
        do {
            lastErrorMessage = nil
            let removed = try store.removeContactImported()
            reload()
            statusMessage = removed > 0
                ? "已清空 \(removed) 条通讯录导入的联系人词条。"
                : "当前没有通讯录导入的词条。"
        } catch {
            lastErrorMessage = "清空联系人词条失败：\(error.localizedDescription)"
        }
    }

    private nonisolated static func fetchContactNameRecords() throws -> [ContactNameRecord] {
        let contactStore = CNContactStore()
        // Privacy boundary: strictly request ONLY name fields, never phone/email/address/notes.
        let keysToFetch: [CNKeyDescriptor] = [
            CNContactFamilyNameKey as CNKeyDescriptor,
            CNContactGivenNameKey as CNKeyDescriptor,
            CNContactNicknameKey as CNKeyDescriptor,
        ]
        let request = CNContactFetchRequest(keysToFetch: keysToFetch)
        var records: [ContactNameRecord] = []
        try contactStore.enumerateContacts(with: request) { contact, _ in
            records.append(
                ContactNameRecord(
                    familyName: contact.familyName,
                    givenName: contact.givenName,
                    nickname: contact.nickname
                )
            )
        }
        return records
    }
}
