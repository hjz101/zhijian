import Foundation

/// A captured clipboard text entry stored locally in the Keyboard Extension sandbox.
public struct ClipboardEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var text: String
    public var isPinned: Bool
    public var capturedAt: Date

    public init(
        id: UUID = UUID(),
        text: String,
        isPinned: Bool = false,
        capturedAt: Date = Date()
    ) {
        self.id = id
        self.text = text
        self.isPinned = isPinned
        self.capturedAt = capturedAt
    }
}

/// Extension-private clipboard history store (`Library/Application Support/clipboard_history.json`).
/// Enforces max entry cap (default 30), per-entry character cap (default 4,000), deduplication, and pin priority.
public final class ClipboardHistoryStore: Sendable {
    public let fileURL: URL
    public let maxEntries: Int
    public let maxCharacterCount: Int

    public init(
        fileURL: URL,
        maxEntries: Int = 30,
        maxCharacterCount: Int = 4_000
    ) {
        self.fileURL = fileURL
        self.maxEntries = max(1, maxEntries)
        self.maxCharacterCount = max(1, maxCharacterCount)
    }

    public func loadEntries() -> [ClipboardEntry] {
        guard let data = try? Data(contentsOf: fileURL),
              let entries = try? makeDecoder().decode([ClipboardEntry].self, from: data) else {
            return []
        }
        return sorted(entries)
    }

    @discardableResult
    public func record(_ rawText: String, now: Date = Date()) throws -> ClipboardEntry? {
        guard !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        let normalized = rawText.count > maxCharacterCount
            ? String(rawText.prefix(maxCharacterCount))
            : rawText

        var entries = loadEntries()
        let entry: ClipboardEntry
        if let existingIndex = entries.firstIndex(where: { $0.text == normalized }) {
            var existing = entries.remove(at: existingIndex)
            existing.capturedAt = now
            entry = existing
        } else {
            entry = ClipboardEntry(text: normalized, isPinned: false, capturedAt: now)
        }
        entries.insert(entry, at: 0)
        entries = trimToCapacity(sorted(entries))
        try write(entries)
        return entry
    }

    public func togglePin(id: UUID) throws {
        var entries = loadEntries()
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isPinned.toggle()
        try write(sorted(entries))
    }

    public func delete(id: UUID) throws {
        var entries = loadEntries()
        entries.removeAll { $0.id == id }
        try write(entries)
    }

    public func clearUnpinned() throws {
        let pinned = loadEntries().filter(\.isPinned)
        try write(pinned)
    }

    private func sorted(_ entries: [ClipboardEntry]) -> [ClipboardEntry] {
        entries.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            return lhs.capturedAt > rhs.capturedAt
        }
    }

    private func trimToCapacity(_ sortedEntries: [ClipboardEntry]) -> [ClipboardEntry] {
        var result = sortedEntries
        while result.count > maxEntries {
            if let lastUnpinned = result.lastIndex(where: { !$0.isPinned }) {
                result.remove(at: lastUnpinned)
            } else {
                result.removeLast()
            }
        }
        return result
    }

    private func write(_ entries: [ClipboardEntry]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try makeEncoder().encode(entries)
        try data.write(to: fileURL, options: .atomic)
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
