import Foundation
import KeyboardCore
import Testing

private final class MockAIURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("v1.7 AISecretVault & AIAssistService", .serialized)
struct V17AIAssistServiceTests {
    private func makeMockSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [MockAIURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    @Test("AISecretVault seals API key on disk without plaintext and supports delete")
    func secretVaultSealsAndDeletesCleanly() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v17-vault-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let secret = "sk-freekey-unit-test-secret-9988"
        #expect(AISecretVault.saveAIKey(secret, rootDirectory: dir))
        #expect(AISecretVault.loadAIKey(rootDirectory: dir) == secret)

        let sealedURL = dir.appendingPathComponent(".freekey_secrets.sealed")
        let rawBytes = try Data(contentsOf: sealedURL)
        #expect(String(data: rawBytes, encoding: .utf8)?.contains(secret) != true)
        #expect(rawBytes.range(of: Data(secret.utf8)) == nil)

        #expect(AISecretVault.deleteAIKey(rootDirectory: dir))
        #expect(AISecretVault.loadAIKey(rootDirectory: dir) == nil)
    }

    @Test("AIAssistService enforces empty input, full access, missing key, and endpoint validation")
    func serviceGuardrails() async {
        let cfg = AISettingsConfig(provider: .openAICompatible, endpointURL: "https://api.example.com/v1")

        await #expect(throws: AIServiceError.emptyInput) {
            _ = try await AIAssistService.translate(
                text: "   ",
                targetLanguage: .en,
                config: cfg,
                apiKey: "sk-test",
                hasFullAccess: true,
                session: makeMockSession()
            )
        }

        await #expect(throws: AIServiceError.fullAccessRequired) {
            _ = try await AIAssistService.translate(
                text: "你好",
                targetLanguage: .en,
                config: cfg,
                apiKey: "sk-test",
                hasFullAccess: false,
                session: makeMockSession()
            )
        }

        await #expect(throws: AIServiceError.missingAPIKey) {
            _ = try await AIAssistService.assist(
                text: "帮我润色这句话",
                preset: AIPromptPreset.defaultPresets[0],
                config: cfg,
                apiKey: "   ",
                hasFullAccess: true,
                session: makeMockSession()
            )
        }

        let badCfg = AISettingsConfig(provider: .openAICompatible, endpointURL: "ftp://bad.example.com")
        await #expect(throws: AIServiceError.invalidEndpoint) {
            _ = try await AIAssistService.translate(
                text: "你好",
                targetLanguage: .en,
                config: badCfg,
                apiKey: "sk-test",
                hasFullAccess: true,
                session: makeMockSession()
            )
        }
    }

    @Test("AIAssistService calls OpenAI-compatible endpoint with Bearer header and parses translation")
    func openAICompatibleTranslationRoundTrip() async throws {
        var capturedURL: String?
        var capturedAuth: String?
        MockAIURLProtocol.handler = { req in
            capturedURL = req.url?.absoluteString
            capturedAuth = req.value(forHTTPHeaderField: "Authorization")
            let response = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let payload = """
            {"choices":[{"message":{"content":"Hello FreeKey"}}]}
            """
            return (response, Data(payload.utf8))
        }
        defer { MockAIURLProtocol.handler = nil }

        let cfg = AISettingsConfig(
            provider: .openAICompatible,
            endpointURL: "https://api.example.com/v1",
            modelName: "gpt-4o-mini"
        )
        let result = try await AIAssistService.translate(
            text: "你好 FreeKey",
            targetLanguage: .en,
            config: cfg,
            apiKey: "sk-live-123",
            hasFullAccess: true,
            session: makeMockSession()
        )
        #expect(result.outputText == "Hello FreeKey")
        #expect(capturedURL == "https://api.example.com/v1/chat/completions")
        #expect(capturedAuth == "Bearer sk-live-123")
    }

    @Test("AIAssistService calls Gemini endpoint with x-goog-api-key header (never query string) and parses assist")
    func geminiAssistRoundTrip() async throws {
        var capturedURL: String?
        var capturedHeaderKey: String?
        MockAIURLProtocol.handler = { req in
            capturedURL = req.url?.absoluteString
            capturedHeaderKey = req.value(forHTTPHeaderField: "x-goog-api-key")
            let response = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            let payload = """
            {"candidates":[{"content":{"parts":[{"text":"您好，请问今天方便沟通一下项目进度吗？"}]}}]}
            """
            return (response, Data(payload.utf8))
        }
        defer { MockAIURLProtocol.handler = nil }

        let cfg = AISettingsConfig(
            provider: .gemini,
            endpointURL: "",
            modelName: "gemini-2.5-flash"
        )
        let result = try await AIAssistService.assist(
            text: "今天能聊聊进度吗",
            preset: AIPromptPreset.defaultPresets[1],
            config: cfg,
            apiKey: "AIza-test-key",
            hasFullAccess: true,
            session: makeMockSession()
        )
        #expect(result.outputText == "您好，请问今天方便沟通一下项目进度吗？")
        #expect(capturedURL?.contains("AIza-test-key") == false)
        #expect(capturedHeaderKey == "AIza-test-key")
    }

    @Test("clippedContext preserves trailing characters within configured limit")
    func contextClippingTakesTrailingSuffix() {
        let longText = String(repeating: "测", count: 400) + "结尾"
        let clipped = AIAssistService.clippedContext(longText, maxCharacters: 100)
        #expect(clipped.count == 100)
        #expect(clipped.hasSuffix("结尾"))
    }

    @Test("resolvedBYOKEndpointURL blocks remote plaintext http while allowing https and localhost http")
    func endpointHTTPSAndLoopbackEnforcement() {
        #expect(AISettingsConfig(endpointURL: "http://api.example.com/v1").resolvedBYOKEndpointURL() == nil)
        #expect(AISettingsConfig(endpointURL: "http://127.0.0.1:11434/v1").resolvedBYOKEndpointURL() != nil)
        #expect(AISettingsConfig(endpointURL: "http://localhost:8000/v1").resolvedBYOKEndpointURL() != nil)
        #expect(AISettingsConfig(endpointURL: "https://api.example.com/v1").resolvedBYOKEndpointURL() != nil)
    }

    @Test("ChineseScriptConverter protects disambiguated identity phrases from ICU overwrite")
    func scriptConverterProtectsIdentityPhrases() {
        let converted = ChineseScriptConverter.toTraditional("皇后走了三公里去头发护理")
        #expect(converted.contains("皇后"))
        #expect(converted.contains("公里"))
        #expect(converted.contains("頭髮"))
    }

    @Test("CellDictParser preserves ü as v and strips tone diacritics")
    func cellDictNormalizesUmlautAndDiacritics() {
        let entries = CellDictParser.parse("律师\tlǜ shī\t500\n旅游\tlü you\t400\n")
        #expect(entries.count == 2)
        #expect(entries[0].code == "lv shi")
        #expect(entries[1].code == "lv you")
    }
}
