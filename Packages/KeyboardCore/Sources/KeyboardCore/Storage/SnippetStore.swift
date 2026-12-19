import Foundation

/// A user-defined reusable phrase or Prompt template synced read-only to the keyboard extension.
public struct SnippetItem: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var content: String
    public var category: String
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        content: String,
        category: String = "常用",
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.category = category
        self.updatedAt = updatedAt
    }

    public func sanitized() -> SnippetItem {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        return SnippetItem(
            id: id,
            title: cleanTitle.isEmpty ? String(content.prefix(16)) : cleanTitle,
            content: content,
            category: cleanCategory.isEmpty ? "常用" : cleanCategory,
            updatedAt: updatedAt
        )
    }
}

private struct SnippetLibraryPayload: Codable, Sendable {
    var version: Int = 1
    var items: [SnippetItem]
}

/// Atomic App Group store for user snippets (`snippets.json`).
/// Main App writes atomically; Keyboard Extension reads read-only without requiring Full Access.
public final class SnippetStore: Sendable {
    public let fileURL: URL

    public init(rootDirectory: URL) {
        self.fileURL = rootDirectory.appendingPathComponent("snippets.json", isDirectory: false)
    }

    public static let starterItems: [SnippetItem] = [
        SnippetItem(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111101")!,
            title: "邮箱地址",
            content: "name@example.com",
            category: "个人信息"
        ),
        SnippetItem(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111102")!,
            title: "收货地址",
            content: "请在主 App「常用语」中替换为你的常用收货地址",
            category: "个人信息"
        ),
        SnippetItem(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111103")!,
            title: "礼貌回复",
            content: "好的，收到！我稍后处理完回复你。",
            category: "常用回复"
        ),
        SnippetItem(
            id: UUID(uuidString: "11111111-1111-4111-8111-111111111104")!,
            title: "AI 润色 Prompt",
            content: "请帮我把下面这段话改得更简洁专业，保留原意：",
            category: "Prompt"
        ),
    ]

    public func loadAll() -> [SnippetItem] {
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? makeDecoder().decode(SnippetLibraryPayload.self, from: data) else {
            return []
        }
        return payload.items
    }

    public func saveAll(_ items: [SnippetItem]) throws {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let payload = SnippetLibraryPayload(items: items.map { $0.sanitized() })
        let data = try makeEncoder().encode(payload)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    public func seedStarterItemsIfEmpty() throws -> [SnippetItem] {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            return loadAll()
        }
        try saveAll(Self.starterItems)
        return Self.starterItems
    }

    public func upsert(_ item: SnippetItem) throws {
        var items = loadAll()
        let clean = item.sanitized()
        if let idx = items.firstIndex(where: { $0.id == clean.id }) {
            items[idx] = clean
        } else {
            items.insert(clean, at: 0)
        }
        try saveAll(items)
    }

    public func delete(id: UUID) throws {
        var items = loadAll()
        items.removeAll { $0.id == id }
        try saveAll(items)
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
