import Foundation

/// A single parsed word entry from a plain-text cell dictionary (`.txt` / `.dict.yaml`) for F14.
public struct CellDictEntry: Hashable, Sendable {
    public let word: String
    public let code: String
    public let weight: Int

    public init(word: String, code: String, weight: Int = 100) {
        self.word = word
        self.code = code
        self.weight = weight
    }
}

/// Parses plain-text professional cell dictionaries (`词条\t拼音\t词频`, `词条 拼音`, or Chinese-only word lists)
/// and merges them cleanly with an optional MIT base Rime `.dict.yaml` for offline compilation (F14).
public enum CellDictParser: Sendable {
    public static let maxEntries = 100_000
    public static let defaultWeight = 100

    /// Parses raw `.txt` or `.dict.yaml` text into deduplicated `CellDictEntry` records.
    public static func parse(_ rawText: String, maxCount: Int = maxEntries) -> [CellDictEntry] {
        let lines = rawText.components(separatedBy: .newlines)
        var inYamlHeader = false
        var seenHeaderStart = false
        var bestByKey: [String: CellDictEntry] = [:]
        var orderedKeys: [String] = []
        let cap = max(1, min(maxCount, maxEntries))

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

            // Skip optional Rime YAML header (`---` ... `...`) before any entries are parsed.
            if orderedKeys.isEmpty && trimmed == "---" && !seenHeaderStart {
                inYamlHeader = true
                seenHeaderStart = true
                continue
            }
            if inYamlHeader {
                if trimmed == "..." {
                    inYamlHeader = false
                }
                continue
            }

            guard let entry = parseLine(trimmed) else { continue }
            let dedupKey = "\(entry.word)\t\(entry.code)"
            if let existing = bestByKey[dedupKey] {
                if entry.weight > existing.weight {
                    bestByKey[dedupKey] = entry
                }
            } else {
                guard orderedKeys.count < cap else { break }
                bestByKey[dedupKey] = entry
                orderedKeys.append(dedupKey)
            }
        }

        return orderedKeys.compactMap { bestByKey[$0] }
    }

    /// Renders a valid Rime `.dict.yaml` file merging parsed cell entries with an optional base `.dict.yaml`
    /// or precompiled `import_tables` references.
    public static func renderMergedRimeDictYAML(
        dictName: String,
        cellEntries: [CellDictEntry],
        baseDictYAML: String? = nil,
        importTables: [String] = []
    ) -> String {
        var lines: [String] = [
            "---",
            "name: \(dictName)",
            "version: \"1.0\"",
            "sort: by_weight",
        ]
        if !importTables.isEmpty {
            lines.append("import_tables:")
            for table in importTables where !table.isEmpty {
                lines.append("  - \(table)")
            }
        }
        lines.append("...")

        var seenPairs = Set<String>()
        seenPairs.reserveCapacity(cellEntries.count + 1024)

        // 1. Put cell entries first so domain vocabulary gets clean priority.
        for entry in cellEntries {
            let key = "\(entry.word)\t\(entry.code)"
            if seenPairs.insert(key).inserted {
                lines.append("\(entry.word)\t\(entry.code)\t\(entry.weight)")
            }
        }

        // 2. Append non-conflicting entries from the bundled MIT base dict if supplied.
        if let baseDictYAML, !baseDictYAML.isEmpty {
            let baseEntries = parse(baseDictYAML, maxCount: maxEntries)
            for entry in baseEntries {
                let key = "\(entry.word)\t\(entry.code)"
                if seenPairs.insert(key).inserted {
                    lines.append("\(entry.word)\t\(entry.code)\t\(entry.weight)")
                }
            }
        }

        return lines.joined(separator: "\n") + "\n"
    }

    private static func parseLine(_ line: String) -> CellDictEntry? {
        let hasTab = line.contains("\t")
        let parts: [String]
        if hasTab {
            parts = line.split(separator: "\t", omittingEmptySubsequences: true).map {
                String($0).trimmingCharacters(in: .whitespaces)
            }
        } else {
            parts = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        }

        guard let rawWord = parts.first,
              !rawWord.isEmpty,
              rawWord.count <= 32,
              !rawWord.hasSuffix(":") else {
            return nil
        }

        let code: String
        let weight: Int

        if parts.count >= 2 {
            if hasTab {
                if let numeric = Int(parts[1]), parts.count == 2 {
                    let autoSyllables = ContactNameImporter.pinyinSyllables(for: rawWord)
                    guard !autoSyllables.isEmpty else { return nil }
                    code = autoSyllables.joined(separator: " ")
                    weight = max(1, min(numeric, 1_000_000))
                } else {
                    let normalizedCode = normalizeCode(parts[1])
                    guard !normalizedCode.isEmpty else { return nil }
                    code = normalizedCode
                    if parts.count >= 3, let parsedWeight = Int(parts[2]) {
                        weight = max(1, min(parsedWeight, 1_000_000))
                    } else {
                        weight = defaultWeight
                    }
                }
            } else {
                // Space-separated format: `word pinyin1 pinyin2 ... [weight]`
                let lastIsWeight = parts.count >= 3 && Int(parts.last ?? "") != nil
                let codeEnd = lastIsWeight ? (parts.count - 1) : parts.count
                if parts.count == 2, let numeric = Int(parts[1]) {
                    let autoSyllables = ContactNameImporter.pinyinSyllables(for: rawWord)
                    guard !autoSyllables.isEmpty else { return nil }
                    code = autoSyllables.joined(separator: " ")
                    weight = max(1, min(numeric, 1_000_000))
                } else {
                    let rawCode = parts[1..<codeEnd].joined(separator: " ")
                    let normalizedCode = normalizeCode(rawCode)
                    guard !normalizedCode.isEmpty else { return nil }
                    code = normalizedCode
                    if lastIsWeight, let parsedWeight = Int(parts.last ?? "") {
                        weight = max(1, min(parsedWeight, 1_000_000))
                    } else {
                        weight = defaultWeight
                    }
                }
            }
        } else {
            // Word-only line: auto-generate pinyin syllables using Foundation transform.
            let autoSyllables = ContactNameImporter.pinyinSyllables(for: rawWord)
            guard !autoSyllables.isEmpty else { return nil }
            code = autoSyllables.joined(separator: " ")
            weight = defaultWeight
        }

        return CellDictEntry(word: rawWord, code: code, weight: weight)
    }

    private static func normalizeCode(_ raw: String) -> String {
        var normalized = raw.lowercased()
        for uChar in ["ü", "ǖ", "ǘ", "ǚ", "ǜ"] {
            normalized = normalized.replacingOccurrences(of: uChar, with: "v")
        }
        normalized = normalized
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "'", with: " ")
        let tokens = normalized
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.filter { $0.isASCII && $0.isLetter } }
            .filter { !$0.isEmpty }
        return tokens.joined(separator: " ")
    }
}
