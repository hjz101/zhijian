import CryptoKit
import Foundation
import Security

/// Supported target languages for F12 live translation.
public enum TranslationLanguage: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case en
    case ja
    case ko
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case fr
    case de
    case es

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .en: return "英语"
        case .ja: return "日语"
        case .ko: return "韩语"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁体中文"
        case .fr: return "法语"
        case .de: return "德语"
        case .es: return "西班牙语"
        }
    }

    public var englishName: String {
        switch self {
        case .en: return "English"
        case .ja: return "Japanese"
        case .ko: return "Korean"
        case .zhHans: return "Simplified Chinese"
        case .zhHant: return "Traditional Chinese"
        case .fr: return "French"
        case .de: return "German"
        case .es: return "Spanish"
        }
    }
}

/// Inference backend choice for F12 translation and F13 AI writing assistant.
public enum AIProviderKind: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case onDeviceFirst
    case openAICompatible
    case gemini

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .onDeviceFirst: return "端侧优先（iOS 26 / 无可用时回退 BYOK）"
        case .openAICompatible: return "OpenAI 兼容接口（BYOK）"
        case .gemini: return "Google Gemini（BYOK）"
        }
    }
}

/// A quick prompt instruction shown inside `AIAssistOverlayView` (F13).
public struct AIPromptPreset: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var instruction: String

    public init(id: UUID = UUID(), title: String, instruction: String) {
        self.id = id
        self.title = title
        self.instruction = instruction
    }

    public static let defaultPresets: [AIPromptPreset] = [
        AIPromptPreset(
            id: UUID(uuidString: "A1000000-0000-0000-0000-000000000001")!,
            title: "更专业",
            instruction: "将以下文本改写得更专业、得体、简洁，保持原意，只输出改写后的正文："
        ),
        AIPromptPreset(
            id: UUID(uuidString: "A1000000-0000-0000-0000-000000000002")!,
            title: "更委婉",
            instruction: "将以下文本改写得更礼貌、委婉、友好，保持原意，只输出改写后的正文："
        ),
        AIPromptPreset(
            id: UUID(uuidString: "A1000000-0000-0000-0000-000000000003")!,
            title: "精简总结",
            instruction: "提炼并精简以下文本，保留关键信息，只输出精简后的正文："
        ),
        AIPromptPreset(
            id: UUID(uuidString: "A1000000-0000-0000-0000-000000000004")!,
            title: "英文润色",
            instruction: "将以下文本润色为自然地道的英文，只输出润色后的英文正文："
        ),
        AIPromptPreset(
            id: UUID(uuidString: "A1000000-0000-0000-0000-000000000005")!,
            title: "续写一句",
            instruction: "根据以下上下文自然续写下一句话，语气保持一致，只输出续写部分："
        ),
    ]
}

/// Non-secret AI & translation configuration persisted in App Group JSON (`ai_settings.json`).
/// Privacy invariant: NEVER stores API keys in JSON, `.kbpack`, or `.freekeybackup`.
public struct AISettingsConfig: Codable, Equatable, Sendable {
    public static let contextCharRange = 50...600
    public static let defaultMaxContextCharacters = 300
    public static let maxCustomPrompts = 12

    public var provider: AIProviderKind
    public var endpointURL: String
    public var modelName: String
    public var targetLanguage: TranslationLanguage
    public var customPrompts: [AIPromptPreset]
    public var maxContextCharacters: Int

    public init(
        provider: AIProviderKind = .onDeviceFirst,
        endpointURL: String = "",
        modelName: String = "gpt-4o-mini",
        targetLanguage: TranslationLanguage = .en,
        customPrompts: [AIPromptPreset] = AIPromptPreset.defaultPresets,
        maxContextCharacters: Int = AISettingsConfig.defaultMaxContextCharacters
    ) {
        self.provider = provider
        self.endpointURL = endpointURL
        self.modelName = modelName
        self.targetLanguage = targetLanguage
        self.customPrompts = customPrompts
        self.maxContextCharacters = maxContextCharacters
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = AISettingsConfig(
            provider: try c.decodeIfPresent(AIProviderKind.self, forKey: .provider) ?? .onDeviceFirst,
            endpointURL: try c.decodeIfPresent(String.self, forKey: .endpointURL) ?? "",
            modelName: try c.decodeIfPresent(String.self, forKey: .modelName) ?? "gpt-4o-mini",
            targetLanguage: try c.decodeIfPresent(TranslationLanguage.self, forKey: .targetLanguage) ?? .en,
            customPrompts: try c.decodeIfPresent([AIPromptPreset].self, forKey: .customPrompts) ?? AIPromptPreset.defaultPresets,
            maxContextCharacters: try c.decodeIfPresent(Int.self, forKey: .maxContextCharacters) ?? Self.defaultMaxContextCharacters
        )
        self = raw.sanitized()
    }

    public func sanitized() -> AISettingsConfig {
        let cleanEndpoint = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPrompts = customPrompts
            .map {
                AIPromptPreset(
                    id: $0.id,
                    title: String($0.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20)),
                    instruction: String($0.instruction.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
                )
            }
            .filter { !$0.title.isEmpty && !$0.instruction.isEmpty }
        let boundedPrompts = cleanPrompts.isEmpty
            ? AIPromptPreset.defaultPresets
            : Array(cleanPrompts.prefix(Self.maxCustomPrompts))
        let clampedContext = min(max(maxContextCharacters, Self.contextCharRange.lowerBound), Self.contextCharRange.upperBound)
        return AISettingsConfig(
            provider: provider,
            endpointURL: cleanEndpoint,
            modelName: cleanModel.isEmpty ? "gpt-4o-mini" : cleanModel,
            targetLanguage: targetLanguage,
            customPrompts: boundedPrompts,
            maxContextCharacters: clampedContext
        )
    }

    /// Validates and returns the user-configured BYOK endpoint URL (`https://`, or `http://` strictly for local/loopback hosts).
    public func resolvedBYOKEndpointURL() -> URL? {
        let trimmed = endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        if scheme == "https" {
            return components.url
        }
        if scheme == "http" {
            let isLocalHost = (host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local"))
            return isLocalHost ? components.url : nil
        }
        return nil
    }
}

/// App Group JSON store for non-secret `AISettingsConfig` (`ai_settings.json`).
public final class AISettingsStore: Sendable {
    public let fileURL: URL

    public init(rootDirectory: URL) {
        self.fileURL = rootDirectory.appendingPathComponent("ai_settings.json", isDirectory: false)
    }

    public func load() -> AISettingsConfig {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(AISettingsConfig.self, from: data) else {
            return AISettingsConfig()
        }
        return decoded.sanitized()
    }

    public func save(_ config: AISettingsConfig) throws {
        let clean = config.sanitized()
        let dir = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(clean)
        try data.write(to: fileURL, options: .atomic)
    }
}

/// Minimal Security.framework Keychain wrapper for sensitive secrets (BYOK AI API Key, WebDAV password).
/// Secrets stored here are NEVER serialized into `preset.json`, `.kbpack`, or `.freekeybackup`.
public enum KeychainSecretStore: Sendable {
    public static let defaultService = "com.freekey.app.secrets"
    public static let aiAPIKeyAccount = "byok_ai_api_key"
    public static let webDAVPasswordAccount = "webdav_sync_password"

    @discardableResult
    public static func save(
        secret: String,
        account: String,
        service: String = defaultService,
        accessGroup: String? = nil
    ) -> Bool {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return delete(account: account, service: service, accessGroup: accessGroup)
        }
        guard let data = trimmed.data(using: .utf8) else { return false }
        var query = baseQuery(account: account, service: service, accessGroup: accessGroup)
        SecItemDelete(query as CFDictionary)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        return status == errSecSuccess
    }

    public static func load(
        account: String,
        service: String = defaultService,
        accessGroup: String? = nil
    ) -> String? {
        var query = baseQuery(account: account, service: service, accessGroup: accessGroup)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    public static func delete(
        account: String,
        service: String = defaultService,
        accessGroup: String? = nil
    ) -> Bool {
        let query = baseQuery(account: account, service: service, accessGroup: accessGroup)
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }

    private static func baseQuery(account: String, service: String, accessGroup: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup, !accessGroup.isEmpty {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }
}

/// Shared BYOK secret storage bridging `FreeKeyApp` and `FreeKeyExtension`.
/// Stores secrets in Keychain and, when an App Group `rootDirectory` is supplied, also seals them with
/// a per-install random 256-bit AES-GCM key inside the protected App Group container (`.freekey_secrets.sealed`
/// + `.freekey_vault.key`, both `completeFileProtectionUntilFirstUserAuthentication` and excluded from backups)
/// so unsigned sideloaded builds without shared `keychain-access-groups` still work cross-process without plaintext.
/// Privacy invariant: these files are NEVER read by `FullBackupCodec`, `PresetPackageCodec`, or `PresetShareCodec`.
public enum AISecretVault: Sendable {
    private static let sealedFileName = ".freekey_secrets.sealed"
    private static let keyFileName = ".freekey_vault.key"

    @discardableResult
    public static func saveAIKey(_ key: String, rootDirectory: URL?) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return deleteAIKey(rootDirectory: rootDirectory)
        }
        let kcOK = KeychainSecretStore.save(secret: trimmed, account: KeychainSecretStore.aiAPIKeyAccount)
        if let rootDirectory {
            let vaultOK = saveSealed(secret: trimmed, account: KeychainSecretStore.aiAPIKeyAccount, rootDirectory: rootDirectory)
            return vaultOK
        }
        return kcOK
    }

    public static func loadAIKey(rootDirectory: URL?) -> String? {
        if let sealed = loadSealed(account: KeychainSecretStore.aiAPIKeyAccount, rootDirectory: rootDirectory),
           !sealed.isEmpty {
            return sealed
        }
        if let kc = KeychainSecretStore.load(account: KeychainSecretStore.aiAPIKeyAccount),
           !kc.isEmpty {
            return kc
        }
        return nil
    }

    public static func hasAIKey(rootDirectory: URL?) -> Bool {
        loadAIKey(rootDirectory: rootDirectory) != nil
    }

    @discardableResult
    public static func deleteAIKey(rootDirectory: URL?) -> Bool {
        let kcOK = KeychainSecretStore.delete(account: KeychainSecretStore.aiAPIKeyAccount)
        let vaultOK = deleteSealed(account: KeychainSecretStore.aiAPIKeyAccount, rootDirectory: rootDirectory)
        return kcOK || vaultOK
    }

    private static func loadOrCreateSymmetricKey(for rootDirectory: URL) throws -> SymmetricKey {
        let fm = FileManager.default
        try fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        var keyURL = rootDirectory.appendingPathComponent(keyFileName, isDirectory: false)
        if let existing = try? Data(contentsOf: keyURL), existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        let fresh = SymmetricKey(size: .bits256)
        let raw = fresh.withUnsafeBytes { Data($0) }
        try raw.write(to: keyURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? keyURL.setResourceValues(values)
        return fresh
    }

    private static func loadExistingSymmetricKey(for rootDirectory: URL) -> SymmetricKey? {
        let keyURL = rootDirectory.appendingPathComponent(keyFileName, isDirectory: false)
        guard let existing = try? Data(contentsOf: keyURL), existing.count == 32 else {
            return nil
        }
        return SymmetricKey(data: existing)
    }

    private static func saveSealed(secret: String, account: String, rootDirectory: URL?) -> Bool {
        guard let rootDirectory else { return false }
        var map = loadAllSealed(rootDirectory: rootDirectory)
        map[account] = secret
        return writeAllSealed(map, rootDirectory: rootDirectory)
    }

    private static func loadSealed(account: String, rootDirectory: URL?) -> String? {
        guard let rootDirectory else { return nil }
        return loadAllSealed(rootDirectory: rootDirectory)[account]
    }

    private static func deleteSealed(account: String, rootDirectory: URL?) -> Bool {
        guard let rootDirectory else { return true }
        var map = loadAllSealed(rootDirectory: rootDirectory)
        map.removeValue(forKey: account)
        let url = rootDirectory.appendingPathComponent(sealedFileName, isDirectory: false)
        if map.isEmpty {
            try? FileManager.default.removeItem(at: url)
            return true
        }
        return writeAllSealed(map, rootDirectory: rootDirectory)
    }

    private static func loadAllSealed(rootDirectory: URL) -> [String: String] {
        let url = rootDirectory.appendingPathComponent(sealedFileName, isDirectory: false)
        guard let key = loadExistingSymmetricKey(for: rootDirectory),
              let combined = try? Data(contentsOf: url),
              let box = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(box, using: key),
              let decoded = try? JSONDecoder().decode([String: String].self, from: plain) else {
            return [:]
        }
        return decoded
    }

    private static func writeAllSealed(_ map: [String: String], rootDirectory: URL) -> Bool {
        do {
            let key = try loadOrCreateSymmetricKey(for: rootDirectory)
            let plain = try JSONEncoder().encode(map)
            let sealed = try AES.GCM.seal(plain, using: key)
            guard let combined = sealed.combined else { return false }
            var url = rootDirectory.appendingPathComponent(sealedFileName, isDirectory: false)
            try combined.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }
}
