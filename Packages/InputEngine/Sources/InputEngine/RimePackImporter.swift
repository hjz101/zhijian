import Foundation
import KeyboardCore
import ZIPFoundation

public enum RimePackImportError: Error, Equatable, Sendable {
    case archiveTooLarge
    case pathTraversalDetected
    case missingSchemaOrDict
    case compileFailed(String)
    case compiledPackTooLarge
    case probeProducedNoCandidates
    case corruptArchive
}

/// Imports external `.zip` Rime schemas or single `.dict.yaml` dictionaries,
/// sanitizes archive paths and mobile key bindings, compiles via `librime`,
/// probes candidate emission, and registers the pack atomically in `RimePackStore`.
public enum RimePackImporter {
    public static let maxUnzippedBytes: Int64 = 30 * 1024 * 1024
    public static let maxCompiledBytes: Int64 = RimePackStore.maxCompiledPackBytes

    @discardableResult
    public static func importPack(
        from sourceURL: URL,
        displayName: String?,
        baseDictURL: URL? = nil,
        into store: RimePackStore
    ) throws -> RimePackSummary {
        let fm = FileManager.default
        let workspace = fm.temporaryDirectory
            .appendingPathComponent("freekey-rime-import-\(UUID().uuidString)", isDirectory: true)
        let extractedDir = workspace.appendingPathComponent("extracted", isDirectory: true)
        let compiledDir = workspace.appendingPathComponent("compiled", isDirectory: true)
        defer { try? fm.removeItem(at: workspace) }

        try fm.createDirectory(at: extractedDir, withIntermediateDirectories: true)

        let lowerName = sourceURL.lastPathComponent.lowercased()
        let sourceRoot: URL
        let schemaId: String
        let fallbackName: String

        if lowerName.hasSuffix(".dict.yaml") {
            let attrs = try fm.attributesOfItem(atPath: sourceURL.path)
            let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            guard fileSize <= maxUnzippedBytes else {
                throw RimePackImportError.archiveTooLarge
            }
            let rawStem = String(sourceURL.lastPathComponent.dropLast(".dict.yaml".count))
            let rawDictText = (try? String(contentsOf: sourceURL, encoding: .utf8)) ?? ""
            let dictName = sanitizeIdentifier(extractYamlField("name", from: rawDictText) ?? rawStem)
            let destDict = extractedDir.appendingPathComponent("\(dictName).dict.yaml")
            try fm.copyItem(at: sourceURL, to: destDict)
            try writeWrapperSchema(dictName: dictName, into: extractedDir)
            sourceRoot = extractedDir
            schemaId = dictName
            fallbackName = rawStem.isEmpty ? dictName : rawStem
        } else if lowerName.hasSuffix(".txt") {
            return try importCellDict(
                from: sourceURL,
                displayName: displayName,
                baseDictURL: baseDictURL,
                into: store
            )
        } else if lowerName.hasSuffix(".zip") {
            try extractZipSafely(from: sourceURL, to: extractedDir)
            sourceRoot = unwrapSingleRootDirectory(in: extractedDir, fileManager: fm)
            schemaId = try resolveOrWrapSchema(in: sourceRoot, fileManager: fm)
            try injectMobileSafeDefaultPatch(in: sourceRoot, schemaId: schemaId, fileManager: fm)
            let stem = sourceURL.deletingPathExtension().lastPathComponent
            fallbackName = stem.isEmpty ? schemaId : stem
        } else {
            throw RimePackImportError.corruptArchive
        }

        try RimeInputEngine.compileExternalPack(
            sourceDir: sourceRoot,
            schemaId: schemaId,
            outputDir: compiledDir
        )

        let compiledSize = directorySizeBytes(at: compiledDir, fileManager: fm)
        guard compiledSize <= maxCompiledBytes else {
            throw RimePackImportError.compiledPackTooLarge
        }

        let cleanDisplay = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (cleanDisplay?.isEmpty == false) ? cleanDisplay! : fallbackName
        let summary = RimePackSummary(
            id: UUID(),
            name: finalName,
            schemaId: schemaId,
            compiledSizeBytes: compiledSize
        )
        try store.registerCompiledPack(summary, stagingDirectory: compiledDir)
        return summary
    }

    /// Parses a `.txt` or `.dict.yaml` cell dictionary, merges it with an optional bundled
    /// MIT base dictionary, compiles it via `librime`, and registers the pack atomically.
    @discardableResult
    public static func importCellDict(
        from sourceURL: URL,
        displayName: String?,
        baseDictURL: URL?,
        into store: RimePackStore
    ) throws -> RimePackSummary {
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: sourceURL.path)
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard fileSize <= maxUnzippedBytes else {
            throw RimePackImportError.archiveTooLarge
        }

        let lowerName = sourceURL.lastPathComponent.lowercased()
        guard lowerName.hasSuffix(".txt") || lowerName.hasSuffix(".dict.yaml") else {
            throw RimePackImportError.corruptArchive
        }

        let rawText = Self.decodeTextWithFallback(from: sourceURL)
        let entries = CellDictParser.parse(rawText)
        guard !entries.isEmpty else {
            throw RimePackImportError.missingSchemaOrDict
        }

        let baseDictYAML: String?
        var precompiledBaseDir: URL?
        var precompiledBaseName: String?
        if let baseDictURL, fm.fileExists(atPath: baseDictURL.path) {
            if baseDictURL.lastPathComponent.lowercased().hasSuffix(".table.bin") {
                let baseName = String(baseDictURL.lastPathComponent.dropLast(".table.bin".count))
                let dir = baseDictURL.deletingLastPathComponent()
                let prismURL = dir.appendingPathComponent("\(baseName).prism.bin")
                if !baseName.isEmpty && fm.fileExists(atPath: prismURL.path) {
                    precompiledBaseDir = dir
                    precompiledBaseName = baseName
                }
                baseDictYAML = nil
            } else {
                baseDictYAML = Self.decodeTextWithFallback(from: baseDictURL)
            }
        } else {
            baseDictYAML = nil
        }

        let rawStem: String
        if lowerName.hasSuffix(".dict.yaml") {
            rawStem = String(sourceURL.lastPathComponent.dropLast(".dict.yaml".count))
        } else {
            rawStem = sourceURL.deletingPathExtension().lastPathComponent
        }
        let dictName = sanitizeIdentifier("cell_\(rawStem)")
        let mergedYAML = CellDictParser.renderMergedRimeDictYAML(
            dictName: dictName,
            cellEntries: entries,
            baseDictYAML: baseDictYAML
        )

        let workspace = fm.temporaryDirectory
            .appendingPathComponent("freekey-cell-import-\(UUID().uuidString)", isDirectory: true)
        let sourceDir = workspace.appendingPathComponent("source", isDirectory: true)
        let compiledDir = workspace.appendingPathComponent("compiled", isDirectory: true)
        defer { try? fm.removeItem(at: workspace) }

        try fm.createDirectory(at: sourceDir, withIntermediateDirectories: true)
        let destDict = sourceDir.appendingPathComponent("\(dictName).dict.yaml")
        try Data(mergedYAML.utf8).write(to: destDict, options: .atomic)
        try writeWrapperSchema(dictName: dictName, into: sourceDir)

        let overlay: ((URL) throws -> Void)?
        if let baseDir = precompiledBaseDir, let baseName = precompiledBaseName {
            overlay = { outputDir in
                let tableDst = outputDir.appendingPathComponent("\(baseName).table.bin")
                let prismDst = outputDir.appendingPathComponent("\(baseName).prism.bin")
                if !fm.fileExists(atPath: tableDst.path) {
                    try fm.copyItem(at: baseDir.appendingPathComponent("\(baseName).table.bin"), to: tableDst)
                }
                if !fm.fileExists(atPath: prismDst.path) {
                    try fm.copyItem(at: baseDir.appendingPathComponent("\(baseName).prism.bin"), to: prismDst)
                }
                try writeCellMergedWrapperSchema(dictName: dictName, baseDictName: baseName, into: outputDir)
            }
        } else {
            overlay = nil
        }

        try RimeInputEngine.compileExternalPack(
            sourceDir: sourceDir,
            schemaId: dictName,
            outputDir: compiledDir,
            postCompileOverlay: overlay
        )

        let compiledSize = directorySizeBytes(at: compiledDir, fileManager: fm)
        guard compiledSize <= maxCompiledBytes else {
            throw RimePackImportError.compiledPackTooLarge
        }

        let cleanDisplay = displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = rawStem.isEmpty ? dictName : rawStem
        let finalName = (cleanDisplay?.isEmpty == false) ? cleanDisplay! : fallbackName
        let summary = RimePackSummary(
            id: UUID(),
            name: finalName,
            schemaId: dictName,
            compiledSizeBytes: compiledSize
        )
        try store.registerCompiledPack(summary, stagingDirectory: compiledDir)
        return summary
    }

    // MARK: - Safe Zip Extraction

    private static func extractZipSafely(from zipURL: URL, to destinationDir: URL) throws {
        let archive: Archive
        do {
            archive = try Archive(url: zipURL, accessMode: .read)
        } catch {
            throw RimePackImportError.corruptArchive
        }

        let fm = FileManager.default
        let canonicalRoot = destinationDir.standardizedFileURL.path
        let rootPrefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"

        var totalExtractedBytes: Int64 = 0

        for entry in archive {
            let rawPath = entry.path
            if entry.type == .symlink {
                throw RimePackImportError.pathTraversalDetected
            }
            if rawPath.hasPrefix("/") || rawPath.contains("\\") {
                throw RimePackImportError.pathTraversalDetected
            }
            let components = rawPath.split(separator: "/").map(String.init)
            if components.contains("..") || components.contains(".") {
                throw RimePackImportError.pathTraversalDetected
            }
            if components.isEmpty || components.first == "__MACOSX" || components.last == ".DS_Store" {
                continue
            }

            if entry.uncompressedSize > UInt64(maxUnzippedBytes) {
                throw RimePackImportError.archiveTooLarge
            }

            let targetURL = destinationDir.appendingPathComponent(rawPath, isDirectory: entry.type == .directory)
            let canonicalTarget = targetURL.standardizedFileURL.path
            guard canonicalTarget.hasPrefix(rootPrefix) else {
                throw RimePackImportError.pathTraversalDetected
            }

            if entry.type == .directory {
                try fm.createDirectory(at: targetURL, withIntermediateDirectories: true)
                continue
            }

            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            var fileData = Data()
            fileData.reserveCapacity(Int(min(entry.uncompressedSize, UInt64(1024 * 1024))))
            do {
                _ = try archive.extract(entry, skipCRC32: false) { chunk in
                    totalExtractedBytes += Int64(chunk.count)
                    if totalExtractedBytes > maxUnzippedBytes {
                        throw RimePackImportError.archiveTooLarge
                    }
                    fileData.append(chunk)
                }
            } catch let importErr as RimePackImportError {
                throw importErr
            } catch {
                throw RimePackImportError.corruptArchive
            }
            try fileData.write(to: targetURL, options: .atomic)
        }
    }

    private static func unwrapSingleRootDirectory(in extractedDir: URL, fileManager fm: FileManager) -> URL {
        var current = extractedDir
        for _ in 0..<4 {
            guard let children = try? fm.contentsOfDirectory(
                at: current,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                break
            }
            let meaningful = children.filter { $0.lastPathComponent != "__MACOSX" }
            if meaningful.count == 1,
               let only = meaningful.first,
               (try? only.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                current = only
            } else {
                break
            }
        }
        return current
    }

    // MARK: - Schema Discovery & Mobile Patching

    private static func resolveOrWrapSchema(in root: URL, fileManager fm: FileManager) throws -> String {
        let items = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        let schemaFiles = items
            .filter { $0.lastPathComponent.hasSuffix(".schema.yaml") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        if !schemaFiles.isEmpty {
            let availableIds: [String: URL] = Dictionary(
                schemaFiles.map { file in
                    let stem = String(file.lastPathComponent.dropLast(".schema.yaml".count))
                    let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
                    let parsedId = extractYamlField("schema_id", from: text) ?? stem
                    return (parsedId, file)
                },
                uniquingKeysWith: { first, _ in first }
            )

            // Prefer the first schema declared in default.yaml if present.
            let defaultYamlURL = root.appendingPathComponent("default.yaml")
            if let defaultText = try? String(contentsOf: defaultYamlURL, encoding: .utf8) {
                for line in defaultText.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("- schema:") {
                        let candidate = trimmed
                            .dropFirst("- schema:".count)
                            .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'")))
                        if availableIds[candidate] != nil {
                            return candidate
                        }
                    }
                }
            }

            let firstFile = schemaFiles[0]
            let stem = String(firstFile.lastPathComponent.dropLast(".schema.yaml".count))
            let text = (try? String(contentsOf: firstFile, encoding: .utf8)) ?? ""
            return extractYamlField("schema_id", from: text) ?? stem
        }

        let dictFiles = items
            .filter { $0.lastPathComponent.hasSuffix(".dict.yaml") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if let firstDict = dictFiles.first {
            let stem = String(firstDict.lastPathComponent.dropLast(".dict.yaml".count))
            let text = (try? String(contentsOf: firstDict, encoding: .utf8)) ?? ""
            let dictName = sanitizeIdentifier(extractYamlField("name", from: text) ?? stem)
            let expectedDictURL = root.appendingPathComponent("\(dictName).dict.yaml")
            if firstDict.standardizedFileURL != expectedDictURL.standardizedFileURL,
               !fm.fileExists(atPath: expectedDictURL.path) {
                try fm.copyItem(at: firstDict, to: expectedDictURL)
            }
            try writeWrapperSchema(dictName: dictName, into: root)
            return dictName
        }

        throw RimePackImportError.missingSchemaOrDict
    }

    private static func injectMobileSafeDefaultPatch(
        in root: URL,
        schemaId: String,
        fileManager fm: FileManager
    ) throws {
        let defaultYamlURL = root.appendingPathComponent("default.yaml")
        if !fm.fileExists(atPath: defaultYamlURL.path) {
            let minimalDefault = """
            config_version: "1.0"
            schema_list:
              - schema: \(schemaId)
            menu:
              page_size: 9
            key_binder:
              bindings:
                - { when: has_menu, accept: minus, send: Page_Up }
                - { when: has_menu, accept: equal, send: Page_Down }
            """
            try Data(minimalDefault.utf8).write(to: defaultYamlURL, options: .atomic)
        }

        // Neutralize desktop comma/period paging bindings so mobile punctuation keys commit cleanly.
        let customPatchURL = root.appendingPathComponent("default.custom.yaml")
        let mobileBindingsLines = [
            "  \"key_binder/bindings\":",
            "    - { when: has_menu, accept: minus, send: Page_Up }",
            "    - { when: has_menu, accept: equal, send: Page_Down }",
        ]
        if fm.fileExists(atPath: customPatchURL.path),
           let existing = try? String(contentsOf: customPatchURL, encoding: .utf8),
           let patched = patchExistingDefaultCustomYaml(existing, inserting: mobileBindingsLines) {
            try Data(patched.utf8).write(to: customPatchURL, options: .atomic)
        } else {
            let mobileBindingsPatch = """
            patch:
              "menu/page_size": 9
              "key_binder/bindings":
                - { when: has_menu, accept: minus, send: Page_Up }
                - { when: has_menu, accept: equal, send: Page_Down }
            """
            try Data(mobileBindingsPatch.utf8).write(to: customPatchURL, options: .atomic)
        }
    }

    /// Inserts mobile-safe `key_binder/bindings` directly under a top-level `patch:` block,
    /// stripping any prior `key_binder/bindings` override without disturbing trailing top-level sections (e.g. `customization:`).
    private static func patchExistingDefaultCustomYaml(_ existing: String, inserting bindingLines: [String]) -> String? {
        let rawLines = existing.components(separatedBy: .newlines)
        guard let patchIndex = rawLines.firstIndex(where: { line in
            !line.hasPrefix(" ") && !line.hasPrefix("\t")
                && line.trimmingCharacters(in: .whitespaces) == "patch:"
        }) else {
            return nil
        }

        // Find the exclusive end of the top-level `patch:` section.
        var patchEnd = rawLines.count
        for idx in (patchIndex + 1)..<rawLines.count {
            let line = rawLines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            if !line.hasPrefix(" ") && !line.hasPrefix("\t") {
                patchEnd = idx
                break
            }
        }

        var filteredPatchBody: [String] = []
        var skippingKeyIndent: Int?
        for idx in (patchIndex + 1)..<patchEnd {
            let line = rawLines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count

            if let skipIndent = skippingKeyIndent {
                if trimmed.isEmpty || trimmed.hasPrefix("#") || indent > skipIndent {
                    continue
                }
                skippingKeyIndent = nil
            }

            let unquotedPrefix = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if unquotedPrefix.hasPrefix("key_binder/bindings") {
                skippingKeyIndent = indent
                continue
            }
            filteredPatchBody.append(line)
        }

        var output: [String] = []
        output.append(contentsOf: rawLines[0...patchIndex])
        output.append(contentsOf: bindingLines)
        output.append(contentsOf: filteredPatchBody)
        if patchEnd < rawLines.count {
            output.append(contentsOf: rawLines[patchEnd..<rawLines.count])
        }
        return output.joined(separator: "\n") + "\n"
    }

    private static func writeWrapperSchema(dictName: String, into dir: URL) throws {
        let defaultYaml = """
        config_version: "1.0"
        schema_list:
          - schema: \(dictName)
        menu:
          page_size: 9
        key_binder:
          bindings:
            - { when: has_menu, accept: minus, send: Page_Up }
            - { when: has_menu, accept: equal, send: Page_Down }
        """
        let schemaYaml = """
        schema:
          schema_id: \(dictName)
          name: \(dictName)
          version: "1.0"
        switches:
          - name: ascii_mode
            reset: 0
            states: [中文, 英文]
          - name: ascii_punct
            reset: 0
            states: [，。, ",."]
        engine:
          processors:
            - ascii_composer
            - recognizer
            - key_binder
            - speller
            - punctuator
            - selector
            - navigator
            - express_editor
          segmentors:
            - ascii_segmentor
            - matcher
            - abc_segmentor
            - punct_segmentor
            - fallback_segmentor
          translators:
            - punct_translator
            - script_translator
        speller:
          alphabet: zyxwvutsrqponmlkjihgfedcba
          delimiter: " '"
          algebra:
            - abbrev/^([a-z]).+$/$1/
            - abbrev/^([zcs]h).+$/$1/
            - derive/^([nl])ve$/$1ue/
            - derive/^([jqxy])u/$1v/
        translator:
          dictionary: \(dictName)
          prism: \(dictName)
          enable_user_dict: true
          enable_sentence: true
          enable_encoder: false
          encode_commit_history: false
        punctuator:
          half_shape:
            ",": "，"
            ".": "。"
            "?": "？"
            "!": "！"
            ";": "；"
            ":": "："
            "/": "、"
        key_binder:
          import_preset: default
        """
        try Data(defaultYaml.utf8).write(to: dir.appendingPathComponent("default.yaml"), options: .atomic)
        try Data(schemaYaml.utf8).write(to: dir.appendingPathComponent("\(dictName).schema.yaml"), options: .atomic)
    }

    /// Dual-translator Rime schema pairing a newly compiled domain cell dictionary (`table_translator@cell_dict`)
    /// with the precompiled bundled MIT base pinyin dictionary (`script_translator` -> `baseDictName`),
    /// preserving all 65,000 everyday base words with zero extra app-bundle size.
    private static func writeCellMergedWrapperSchema(
        dictName: String,
        baseDictName: String,
        into dir: URL
    ) throws {
        let defaultYaml = """
        config_version: "1.0"
        schema_list:
          - schema: \(dictName)
        menu:
          page_size: 9
        key_binder:
          bindings:
            - { when: has_menu, accept: minus, send: Page_Up }
            - { when: has_menu, accept: equal, send: Page_Down }
        """
        let schemaYaml = """
        schema:
          schema_id: \(dictName)
          name: \(dictName)
          version: "1.0"
        switches:
          - name: ascii_mode
            reset: 0
            states: [中文, 英文]
          - name: ascii_punct
            reset: 0
            states: [，。, ",."]
        engine:
          processors:
            - ascii_composer
            - recognizer
            - key_binder
            - speller
            - punctuator
            - selector
            - navigator
            - express_editor
          segmentors:
            - ascii_segmentor
            - matcher
            - abc_segmentor
            - punct_segmentor
            - fallback_segmentor
          translators:
            - punct_translator
            - script_translator@cell_dict
            - script_translator
        speller:
          alphabet: zyxwvutsrqponmlkjihgfedcba
          delimiter: " '"
          algebra:
            - abbrev/^([a-z]).+$/$1/
            - abbrev/^([zcs]h).+$/$1/
            - derive/^([nl])ve$/$1ue/
            - derive/^([jqxy])u/$1v/
        cell_dict:
          dictionary: \(dictName)
          prism: \(dictName)
          enable_user_dict: false
          enable_sentence: false
          enable_encoder: false
          encode_commit_history: false
          initial_quality: 2.0
        translator:
          dictionary: \(baseDictName)
          prism: \(baseDictName)
          enable_user_dict: true
          enable_sentence: true
          enable_encoder: false
          encode_commit_history: false
          initial_quality: 1.0
        punctuator:
          half_shape:
            ",": "，"
            ".": "。"
            "?": "？"
            "!": "！"
            ";": "；"
            ":": "："
            "/": "、"
        key_binder:
          import_preset: default
        """
        try Data(defaultYaml.utf8).write(to: dir.appendingPathComponent("default.yaml"), options: .atomic)
        try Data(schemaYaml.utf8).write(to: dir.appendingPathComponent("\(dictName).schema.yaml"), options: .atomic)
    }

    private static func extractYamlField(_ key: String, from text: String) -> String? {
        let prefix = "\(key):"
        for rawLine in text.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") { continue }
            if trimmed.hasPrefix(prefix) {
                let rawValue = trimmed
                    .dropFirst(prefix.count)
                    .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
                    .first
                    .map(String.init) ?? ""
                let cleaned = rawValue
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"'")))
                if !cleaned.isEmpty {
                    return cleaned
                }
            }
        }
        return nil
    }

    private static func decodeTextWithFallback(from url: URL) -> String {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return "" }
        let decoded: String
        if let utf8 = String(data: data, encoding: .utf8) {
            decoded = utf8
        } else if let utf16 = String(data: data, encoding: .utf16) {
            decoded = utf16
        } else {
            let gb18030 = String.Encoding(
                rawValue: CFStringConvertEncodingToNSStringEncoding(
                    CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
                )
            )
            decoded = String(data: data, encoding: gb18030) ?? ""
        }
        return decoded.hasPrefix("\u{FEFF}") ? String(decoded.dropFirst()) : decoded
    }

    private static func sanitizeIdentifier(_ raw: String) -> String {
        let filtered = raw.lowercased().map { ch -> Character in
            (ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_" || ch == "-")) ? ch : "_"
        }
        let result = String(filtered).trimmingCharacters(in: CharacterSet(charactersIn: "_-"))
        return result.isEmpty ? "custom_dict" : result
    }

    private static func directorySizeBytes(at root: URL, fileManager fm: FileManager) -> Int64 {
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey]
        ) else {
            return 0
        }
        var total: Int64 = 0
        while let fileURL = enumerator.nextObject() as? URL {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true else {
                continue
            }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }
}
