import Foundation

/// Privacy-minimal contact name record (names only; never phone numbers, emails, or addresses).
public struct ContactNameRecord: Hashable, Sendable {
    public let familyName: String
    public let givenName: String
    public let nickname: String

    public init(familyName: String = "", givenName: String = "", nickname: String = "") {
        self.familyName = familyName
        self.givenName = givenName
        self.nickname = nickname
    }
}

/// Converts user-authorized Contacts display names into deduplicated `CustomPhrase` entries
/// (full pinyin + initials) strictly inside the Main App.
public enum ContactNameImporter: Sendable {
    public static let contactPriority = 120
    public static let maxImportedPhrases = 1_500

    /// Converts a Chinese or mixed name string into lowercased ASCII pinyin syllables.
    /// Uses Foundation `String.applyingTransform(.toLatin)` + `.stripDiacritics` (zero third-party dependencies).
    public static func pinyinSyllables(for name: String) -> [String] {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard let latin = trimmed.applyingTransform(.toLatin, reverse: false),
              let stripped = latin.applyingTransform(.stripDiacritics, reverse: false) else {
            return []
        }

        let rawParts = stripped
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .map { $0.filter { $0.isASCII && $0.isLetter } }
            .filter { !$0.isEmpty }
        return rawParts
    }

    /// Extracts clean display names (strictly skipping phone/email/numeric strings) from a contact record.
    public static func extractDisplayNames(from record: ContactNameRecord) -> [String] {
        let family = record.familyName.trimmingCharacters(in: .whitespacesAndNewlines)
        let given = record.givenName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nick = record.nickname.trimmingCharacters(in: .whitespacesAndNewlines)

        var candidates: [String] = []
        let combined: String
        if containsCJK(family) || containsCJK(given) {
            combined = family + given
        } else {
            combined = [given, family].filter { !$0.isEmpty }.joined(separator: " ")
        }
        if isValidName(combined) {
            candidates.append(combined)
        }
        if isValidName(nick), !candidates.contains(nick) {
            candidates.append(nick)
        }
        return candidates
    }

    /// Builds deduplicated `CustomPhrase` entries (full pinyin + initials) ready to merge into `CustomPhraseStore`.
    public static func buildPhrases(
        from records: [ContactNameRecord],
        existing: [CustomPhrase],
        now: Date = Date()
    ) -> [CustomPhrase] {
        var existingPairs = Set(existing.map { "\($0.code.lowercased())|\($0.text)" })
        var generated: [CustomPhrase] = []

        for record in records {
            for name in extractDisplayNames(from: record) {
                let syllables = pinyinSyllables(for: name)
                guard !syllables.isEmpty else { continue }

                let fullPinyin = syllables.joined()
                let initials = syllables.compactMap(\.first).map(String.init).joined()

                var codes: [String] = []
                if fullPinyin.count >= 2 && fullPinyin.count <= 24 {
                    codes.append(fullPinyin)
                }
                if syllables.count >= 2, initials.count >= 2, initials != fullPinyin {
                    codes.append(initials)
                }

                for code in codes {
                    let key = "\(code)|\(name)"
                    guard existingPairs.insert(key).inserted else { continue }
                    generated.append(
                        CustomPhrase(
                            code: code,
                            text: name,
                            priority: contactPriority,
                            updatedAt: now,
                            isContactImported: true
                        ).sanitized()
                    )
                    if generated.count >= maxImportedPhrases {
                        return generated
                    }
                }
            }
        }

        return generated
    }

    private static func containsCJK(_ string: String) -> Bool {
        string.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
                || (0x3400...0x4DBF).contains(scalar.value)
        }
    }

    private static func isValidName(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2, trimmed.count <= 20 else { return false }
        // Never import strings that look like phone numbers, emails, or URLs.
        if trimmed.contains("@") || trimmed.contains("://") { return false }
        if trimmed.unicodeScalars.contains(where: { CharacterSet.decimalDigits.contains($0) }) {
            return false
        }
        // Require at least one CJK character so contacts import focuses on Chinese name recognition.
        return containsCJK(trimmed)
    }
}
