import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif
#if canImport(Translation)
import Translation
#endif

/// Actionable errors emitted by F12 translation and F13 AI writing assistant.
public enum AIServiceError: Error, Equatable, Sendable {
    case emptyInput
    case fullAccessRequired
    case missingAPIKey
    case invalidEndpoint
    case onDeviceUnavailable(String)
    case networkTimeout
    case httpError(Int, String)
    case invalidResponse
    case cancelled

    public var userMessage: String {
        switch self {
        case .emptyInput:
            return "请先输入一些文字，再触发翻译或 AI 助手。"
        case .fullAccessRequired:
            return "联网 AI / 翻译需要在系统设置中开启 FreeKey「允许完全访问」。"
        case .missingAPIKey:
            return "尚未配置 API Key，请前往 FreeKey 主 App「AI 助手与边打边译」填写。"
        case .invalidEndpoint:
            return "自定义 API Endpoint 格式无效，请填写有效的 https:// 地址。"
        case let .onDeviceUnavailable(reason):
            return reason
        case .networkTimeout:
            return "请求超时（8 秒），请检查网络或重试。"
        case let .httpError(code, detail):
            return detail.isEmpty ? "接口返回错误（HTTP \(code)）。" : "接口返回错误（HTTP \(code)）：\(detail)"
        case .invalidResponse:
            return "未收到有效的模型返回内容，请检查模型名称与接口配置。"
        case .cancelled:
            return "已取消本次请求。"
        }
    }
}

/// Result returned by F12 translation or F13 AI writing assistant.
public struct AIServiceResult: Equatable, Sendable {
    public let outputText: String
    public let engineLabel: String

    public init(outputText: String, engineLabel: String) {
        self.outputText = outputText
        self.engineLabel = engineLabel
    }
}

/// On-device-first + BYOK translation (F12) and AI writing assistant (F13) engine.
/// Privacy & safety invariants:
/// - Never hardcodes any developer API key.
/// - Only called explicitly on user action, with context capped to `config.maxContextCharacters`.
/// - Uses ephemeral `URLSession` (zero cookies/cache) with strict 8-second timeout and Task cancellation.
public enum AIAssistService: Sendable {
    public static let requestTimeoutSeconds: TimeInterval = 8.0
    public static let defaultOpenAIEndpoint = "https://api.openai.com/v1/chat/completions"

    /// Reused ephemeral session to avoid leaking `URLSession` instances inside Keyboard Extension.
    private static let sharedEphemeralSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = requestTimeoutSeconds
        cfg.timeoutIntervalForResource = requestTimeoutSeconds
        cfg.httpShouldSetCookies = false
        cfg.httpCookieAcceptPolicy = .never
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        return URLSession(configuration: cfg)
    }()

    // MARK: - Public Entry Points

    /// Translates `text` into `targetLanguage` (F12).
    public static func translate(
        text: String,
        targetLanguage: TranslationLanguage,
        config: AISettingsConfig,
        apiKey: String?,
        hasFullAccess: Bool,
        session: URLSession? = nil
    ) async throws -> AIServiceResult {
        let cleanConfig = config.sanitized()
        let clipped = clippedContext(text, maxCharacters: cleanConfig.maxContextCharacters)
        guard !clipped.isEmpty else {
            throw AIServiceError.emptyInput
        }

        if cleanConfig.provider == .onDeviceFirst {
            if let nativeResult = await tryOnDeviceTranslation(text: clipped, target: targetLanguage) {
                return nativeResult
            }
            if let fmResult = await tryOnDeviceFoundationModel(
                instructions: "You are a concise translator. Translate the user text into \(targetLanguage.englishName) naturally. Output only the translated text.",
                prompt: clipped
            ) {
                return AIServiceResult(outputText: fmResult, engineLabel: "端侧 Apple 模型")
            }

            // Fallback to BYOK automatically if user configured a key and enabled Full Access.
            let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if hasFullAccess && !trimmedKey.isEmpty {
                return try await performBYOKTranslation(
                    text: clipped,
                    targetLanguage: targetLanguage,
                    config: cleanConfig,
                    apiKey: trimmedKey,
                    session: session
                )
            }
            if !hasFullAccess && !trimmedKey.isEmpty {
                throw AIServiceError.fullAccessRequired
            }
            throw AIServiceError.onDeviceUnavailable(
                "当前设备暂未就绪端侧离线翻译包或 Apple 智能模型，可在系统设置下载离线语言包，或在主 App 配置 BYOK 接口。"
            )
        }

        return try await performBYOKTranslation(
            text: clipped,
            targetLanguage: targetLanguage,
            config: cleanConfig,
            apiKey: apiKey ?? "",
            hasFullAccess: hasFullAccess,
            session: session
        )
    }

    /// Runs a quick writing prompt (polish / tone / summarize / continue) on `text` (F13).
    public static func assist(
        text: String,
        preset: AIPromptPreset,
        config: AISettingsConfig,
        apiKey: String?,
        hasFullAccess: Bool,
        session: URLSession? = nil
    ) async throws -> AIServiceResult {
        let cleanConfig = config.sanitized()
        let clipped = clippedContext(text, maxCharacters: cleanConfig.maxContextCharacters)
        guard !clipped.isEmpty else {
            throw AIServiceError.emptyInput
        }

        let systemInstruction = "你是输入法内嵌写作助手。严格遵循用户指令，只输出最终正文结果，不要附加寒暄、解释或多余引号。"
        let userPrompt = "\(preset.instruction)\n\n\(clipped)"

        if cleanConfig.provider == .onDeviceFirst {
            if let fmResult = await tryOnDeviceFoundationModel(
                instructions: systemInstruction,
                prompt: userPrompt
            ) {
                return AIServiceResult(outputText: fmResult, engineLabel: "端侧 Apple 模型")
            }

            let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if hasFullAccess && !trimmedKey.isEmpty {
                return try await performBYOKChat(
                    systemPrompt: systemInstruction,
                    userPrompt: userPrompt,
                    config: cleanConfig,
                    apiKey: trimmedKey,
                    session: session
                )
            }
            if !hasFullAccess && !trimmedKey.isEmpty {
                throw AIServiceError.fullAccessRequired
            }
            throw AIServiceError.onDeviceUnavailable(
                "当前设备不支持或未开启端侧 Apple 智能模型，请在主 App 配置 BYOK API Key 并开启「完全访问」。"
            )
        }

        return try await performBYOKChat(
            systemPrompt: systemInstruction,
            userPrompt: userPrompt,
            config: cleanConfig,
            apiKey: apiKey ?? "",
            hasFullAccess: hasFullAccess,
            session: session
        )
    }

    /// Caps captured cursor text to the trailing `maxCharacters` without splitting grapheme clusters.
    public static func clippedContext(_ text: String, maxCharacters: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let limit = max(AISettingsConfig.contextCharRange.lowerBound, min(maxCharacters, AISettingsConfig.contextCharRange.upperBound))
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.suffix(limit))
    }

    /// Resolves the concrete OpenAI-compatible chat completions URL.
    public static func resolveOpenAIEndpoint(from config: AISettingsConfig) throws -> URL {
        let raw = config.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            return URL(string: defaultOpenAIEndpoint)!
        }
        guard let base = config.resolvedBYOKEndpointURL() else {
            throw AIServiceError.invalidEndpoint
        }
        let lowerPath = base.path.lowercased()
        if lowerPath.hasSuffix("/chat/completions") {
            return base
        }
        if lowerPath.isEmpty || lowerPath == "/" {
            return base.appendingPathComponent("v1/chat/completions")
        }
        return base.appendingPathComponent("chat/completions")
    }

    /// Resolves the concrete Google Gemini `generateContent` URL (API key stays in `x-goog-api-key` header).
    public static func resolveGeminiEndpoint(from config: AISettingsConfig) throws -> URL {
        let rawModel = config.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = rawModel.isEmpty ? "gemini-2.5-flash" : rawModel
        let raw = config.endpointURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            let safeModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "gemini-2.5-flash"
            guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(safeModel):generateContent") else {
                throw AIServiceError.invalidEndpoint
            }
            return url
        }
        guard let base = config.resolvedBYOKEndpointURL() else {
            throw AIServiceError.invalidEndpoint
        }
        if base.absoluteString.contains(":generateContent") {
            return base
        }
        return base
            .appendingPathComponent("v1beta")
            .appendingPathComponent("models")
            .appendingPathComponent("\(model):generateContent")
    }

    // MARK: - On-Device iOS 26 Backends

    private static func tryOnDeviceTranslation(
        text: String,
        target: TranslationLanguage
    ) async -> AIServiceResult? {
        #if canImport(Translation) && os(iOS)
        let sourceLang = inferLikelySourceLanguage(for: text, target: target)
        let targetLocale = Locale.Language(identifier: target.rawValue)
        let sourceLocale = Locale.Language(identifier: sourceLang.rawValue)
        let availability = LanguageAvailability()
        let status = await availability.status(from: sourceLocale, to: targetLocale)
        guard status == .installed else {
            return nil
        }
        do {
            try Task.checkCancellation()
            let session = TranslationSession(installedSource: sourceLocale, target: targetLocale)
            let response = try await session.translate(text)
            let out = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !out.isEmpty else { return nil }
            return AIServiceResult(outputText: out, engineLabel: "iOS 端侧翻译")
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private static func tryOnDeviceFoundationModel(
        instructions: String,
        prompt: String
    ) async -> String? {
        #if canImport(FoundationModels) && os(iOS)
        let model = SystemLanguageModel.default
        guard model.availability == .available else {
            return nil
        }
        do {
            try Task.checkCancellation()
            let session = LanguageModelSession(model: model, instructions: instructions)
            let response = try await session.respond(to: prompt)
            let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private static func inferLikelySourceLanguage(
        for text: String,
        target: TranslationLanguage
    ) -> TranslationLanguage {
        let hasCJK = text.unicodeScalars.contains { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }
        if hasCJK {
            return target == .zhHans ? .zhHant : .zhHans
        }
        return target == .en ? .zhHans : .en
    }

    // MARK: - BYOK HTTP Backends

    private static func performBYOKTranslation(
        text: String,
        targetLanguage: TranslationLanguage,
        config: AISettingsConfig,
        apiKey: String,
        hasFullAccess: Bool = true,
        session: URLSession?
    ) async throws -> AIServiceResult {
        let systemPrompt = "你是精准翻译助手。将用户输入自然翻译为\(targetLanguage.displayName)（\(targetLanguage.englishName)），只输出译文正文，不要解释。"
        return try await performBYOKChat(
            systemPrompt: systemPrompt,
            userPrompt: text,
            config: config,
            apiKey: apiKey,
            hasFullAccess: hasFullAccess,
            session: session
        )
    }

    private static func performBYOKChat(
        systemPrompt: String,
        userPrompt: String,
        config: AISettingsConfig,
        apiKey: String,
        hasFullAccess: Bool = true,
        session: URLSession?
    ) async throws -> AIServiceResult {
        guard hasFullAccess else {
            throw AIServiceError.fullAccessRequired
        }
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanKey.isEmpty else {
            throw AIServiceError.missingAPIKey
        }

        let isGemini = (config.provider == .gemini)
            || (config.provider == .onDeviceFirst && config.endpointURL.lowercased().contains("generativelanguage.googleapis.com"))

        let request: URLRequest
        let label: String
        if isGemini {
            let url = try resolveGeminiEndpoint(from: config)
            request = try buildGeminiRequest(url: url, apiKey: cleanKey, systemPrompt: systemPrompt, userPrompt: userPrompt)
            label = "BYOK · Gemini"
        } else {
            let url = try resolveOpenAIEndpoint(from: config)
            request = try buildOpenAIRequest(url: url, apiKey: cleanKey, model: config.modelName, systemPrompt: systemPrompt, userPrompt: userPrompt)
            label = "BYOK · \(config.modelName)"
        }

        let activeSession = session ?? sharedEphemeralSession
        let (data, response): (Data, URLResponse)
        do {
            try Task.checkCancellation()
            (data, response) = try await activeSession.data(for: request)
        } catch is CancellationError {
            throw AIServiceError.cancelled
        } catch let urlError as URLError {
            if urlError.code == .cancelled {
                throw AIServiceError.cancelled
            }
            if urlError.code == .timedOut {
                throw AIServiceError.networkTimeout
            }
            throw AIServiceError.httpError(urlError.errorCode, urlError.localizedDescription)
        } catch {
            throw AIServiceError.httpError(-1, error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw AIServiceError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let errDetail = extractErrorMessage(from: data)
            throw AIServiceError.httpError(http.statusCode, errDetail)
        }

        let parsed = isGemini
            ? extractGeminiText(from: data)
            : extractOpenAIText(from: data)
        guard let output = parsed?.trimmingCharacters(in: .whitespacesAndNewlines), !output.isEmpty else {
            throw AIServiceError.invalidResponse
        }
        return AIServiceResult(outputText: output, engineLabel: label)
    }

    private static func buildOpenAIRequest(
        url: URL,
        apiKey: String,
        model: String,
        systemPrompt: String,
        userPrompt: String
    ) throws -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: requestTimeoutSeconds)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        let body: [String: Any] = [
            "model": model,
            "temperature": 0.3,
            "max_tokens": 512,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt],
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    private static func buildGeminiRequest(
        url: URL,
        apiKey: String,
        systemPrompt: String,
        userPrompt: String
    ) throws -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: requestTimeoutSeconds)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        let body: [String: Any] = [
            "systemInstruction": [
                "parts": [["text": systemPrompt]],
            ],
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": userPrompt]],
                ],
            ],
            "generationConfig": [
                "temperature": 0.3,
                "maxOutputTokens": 512,
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    private static func extractOpenAIText(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }
        return content
    }

    private static func extractGeminiText(from data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = root["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else {
            return nil
        }
        let texts = parts.compactMap { $0["text"] as? String }
        return texts.isEmpty ? nil : texts.joined()
    }

    private static func extractErrorMessage(from data: Data) -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ""
        }
        if let errObj = root["error"] as? [String: Any], let msg = errObj["message"] as? String {
            return String(msg.prefix(120))
        }
        if let msg = root["message"] as? String {
            return String(msg.prefix(120))
        }
        return ""
    }
}
