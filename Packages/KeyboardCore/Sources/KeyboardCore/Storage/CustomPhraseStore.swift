import Foundation

/// A user-defined abbreviation-to-text shortcut injected at candidate #0 across all Rime schemas.
public struct CustomPhrase: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var code: String
    public var text: String
    public var priority: Int
    public var updatedAt: Date
    public var isContactImported: Bool

    public init(
        id: UUID = UUID(),
        code: String,
        text: String,
        priority: Int = 100,
        updatedAt: Date = Date(),
        isContactImported: Bool = false
    ) {
        self.id = id
        self.code = code
        self.text = text
        self.priority = priority
        self.updatedAt = updatedAt
        self.isContactImported = isContactImported
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.code = try container.decode(String.self, forKey: .code)
        self.text = try container.decode(String.self, forKey: .text)
        self.priority = try container.decode(Int.self, forKey: .priority)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        self.isContactImported = try container.decodeIfPresent(Bool.self, forKey: .isContactImported) ?? false
    }

    public func sanitized() -> CustomPhrase {
        let normalizedCode = code
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return CustomPhrase(
            id: id,
            code: String(normalizedCode.prefix(24)),
            text: text,
            priority: max(1, min(priority, 9999)),
            updatedAt: updatedAt,
            isContactImported: isContactImported
        )
    }
}

private struct CustomPhrasePayload: Codable, Sendable {
    var version: Int = 1
    var items: [CustomPhrase]
}

/// Atomic App Group store for personal custom phrases (`custom_phrases.json`).
/// Main App writes atomically; Keyboard Extension reads strictly read-only (no Full Access needed).
public final class CustomPhraseStore: Sendable {
    public let fileURL: URL

    public init(rootDirectory: URL) {
        self.fileURL = rootDirectory.appendingPathComponent("custom_phrases.json", isDirectory: false)
    }

    public static let starterItems: [CustomPhrase] = [
        CustomPhrase(
            id: UUID(uuidString: "33333333-3333-4333-8333-333333333301")!,
            code: "rq",
            text: "{{date}}",
            priority: 300
        ),
        CustomPhrase(
            id: UUID(uuidString: "33333333-3333-4333-8333-333333333302")!,
            code: "sj",
            text: "{{time}}",
            priority: 290
        ),
        CustomPhrase(
            id: UUID(uuidString: "33333333-3333-4333-8333-333333333303")!,
            code: "yx",
            text: "name@example.com",
            priority: 200
        ),
    ]

    public func loadAll() -> [CustomPhrase] {
        guard let data = try? Data(contentsOf: fileURL),
              let payload = try? makeDecoder().decode(CustomPhrasePayload.self, from: data) else {
            return []
        }
        return payload.items.sorted { lhs, rhs in
            if lhs.priority != rhs.priority {
                return lhs.priority > rhs.priority
            }
            return lhs.code < rhs.code
        }
    }

    public func saveAll(_ items: [CustomPhrase]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let valid = items.map { $0.sanitized() }.filter { !$0.code.isEmpty && !$0.text.isEmpty }
        let payload = CustomPhrasePayload(items: valid)
        let data = try makeEncoder().encode(payload)
        try data.write(to: fileURL, options: .atomic)
    }

    @discardableResult
    public func seedStarterItemsIfEmpty() throws -> [CustomPhrase] {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            return loadAll()
        }
        try saveAll(Self.starterItems)
        return Self.starterItems
    }

    public func upsert(_ item: CustomPhrase) throws {
        let clean = item.sanitized()
        guard !clean.code.isEmpty, !clean.text.isEmpty else { return }
        var items = loadAll()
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

    /// Removes all phrases previously imported from Contacts, preserving user-created phrases.
    @discardableResult
    public func removeContactImported() throws -> Int {
        var items = loadAll()
        let before = items.count
        items.removeAll { $0.isContactImported }
        let removed = before - items.count
        if removed > 0 {
            try saveAll(items)
        }
        return removed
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
