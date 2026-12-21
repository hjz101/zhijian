import Foundation
import InputEngine
import KeyboardCore
import Testing

private final class GeometricCorrectionMockEngine: InputMethodEngine {
    let modeId: String = "zh_pinyin_26"
    var isChineseActive: Bool = true
    var activeSchemaId: String = BuiltinRimeSchema.pinyin.rawValue
    private var buffer: String = ""

    private let dictionary: [String: [String]] = [
        "n": ["你", "年"],
        "ni": ["你", "拟"],
        "nih": ["你好"],
        "niha": ["你好"],
        "nihao": ["你好", "拟好"],
        "z": ["在", "中"],
        "zh": ["这", "中"],
    ]

    func prepareIfNeeded() async throws {}

    func processKey(_ key: EngineKeyInput) -> EngineOutput {
        switch key {
        case .ascii(let ch):
            buffer.append(ch.lowercased())
            return makeOutput()
        case .backspace:
            if !buffer.isEmpty { buffer.removeLast() }
            return makeOutput()
        case .space:
            let top = dictionary[buffer]?.first ?? buffer
            buffer = ""
            return EngineOutput(committedText: top)
        case .enter:
            let raw = buffer
            buffer = ""
            return EngineOutput(committedText: raw)
        case .escape:
            buffer = ""
            return EngineOutput()
        }
    }

    func selectCandidate(at index: Int) -> EngineOutput {
        let items = dictionary[buffer] ?? []
        let chosen = (index >= 0 && index < items.count) ? items[index] : buffer
        buffer = ""
        return EngineOutput(committedText: chosen)
    }

    func deleteCandidate(at index: Int) -> EngineOutput {
        makeOutput()
    }

    func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem] {
        guard page == 0 else { return [] }
        return Array(makeOutput().candidates.prefix(pageSize))
    }

    func fetchCandidatesPage(page: Int, pageSize: Int) -> (items: [CandidateItem], hasMore: Bool) {
        (fetchCandidates(page: page, pageSize: pageSize), false)
    }

    func clearComposition() {
        buffer = ""
    }

    func releaseTransientMemory() {}

    @discardableResult
    func selectSchema(_ schemaId: String) -> Bool {
        activeSchemaId = schemaId
        buffer = ""
        return true
    }

    func applyFuzzyPinyin(_ config: FuzzyPinyinConfig) {}

    private func makeOutput() -> EngineOutput {
        guard !buffer.isEmpty else { return EngineOutput() }
        let items = (dictionary[buffer] ?? []).enumerated().map { CandidateItem(index: $0.offset, text: $0.element) }
        return EngineOutput(preedit: buffer, candidates: items)
    }
}

@Test func geometricErrorCorrectionRecoversZeroCandidateMistapInFullPinyinOnly() {
    let engine = GeometricCorrectionMockEngine()
    let coordinator = InputCoordinator(engine: engine)
    coordinator.geometricErrorCorrectionEnabled = true

    _ = coordinator.handle(.character("n"))
    // User meant "i" ("ni"), accidentally tapped neighbor "u" ("nu" has 0 candidates in mock dict)
    // with directional neighbor alternative ["i", "j"].
    let corrected = coordinator.handle(.character("u"), alternativeCharacters: ["i", "j"])
    #expect(corrected.preedit == "ni")
    #expect(corrected.candidates.first?.text == "你")

    // Disabled for Shuangpin / non-full-pinyin schemas.
    coordinator.clearComposition()
    coordinator.selectSchema(BuiltinRimeSchema.xiaohe.rawValue)
    _ = coordinator.handle(.character("n"))
    let shuangpinOut = coordinator.handle(.character("u"), alternativeCharacters: ["i", "j"])
    #expect(shuangpinOut.preedit == "nu")
    #expect(shuangpinOut.candidates.filter { $0.index >= 0 }.isEmpty)

    // Restores original letter when no neighbor produces candidates either.
    coordinator.clearComposition()
    coordinator.selectSchema(BuiltinRimeSchema.pinyin.rawValue)
    _ = coordinator.handle(.character("n"))
    let unchanged = coordinator.handle(.character("x"), alternativeCharacters: ["q", "w"])
    #expect(unchanged.preedit == "nx")
}

@Test func geometricErrorCorrectionIsNoOpWhenToggleDisabled() {
    let engine = GeometricCorrectionMockEngine()
    let coordinator = InputCoordinator(engine: engine)
    coordinator.geometricErrorCorrectionEnabled = false

    _ = coordinator.handle(.character("n"))
    let out = coordinator.handle(.character("u"), alternativeCharacters: ["i"])
    #expect(out.preedit == "nu")
    #expect(out.candidates.filter { $0.index >= 0 }.isEmpty)
}
