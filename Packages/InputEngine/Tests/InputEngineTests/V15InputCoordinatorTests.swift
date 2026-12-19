import Foundation
import InputEngine
import KeyboardCore
import Testing

private final class V15MockEngine: InputMethodEngine {
    let modeId: String = "mock"
    var activeSchemaId: String = "freekey_pinyin"
    var isChineseActive: Bool = true
    var preedit: String = ""
    var candidates: [CandidateItem] = []
    var deletedIndices: [Int] = []
    var appliedFuzzyConfigs: [FuzzyPinyinConfig] = []

    func prepareIfNeeded() async throws {}

    func processKey(_ key: EngineKeyInput) -> EngineOutput {
        switch key {
        case .ascii(let ch):
            preedit.append(ch)
            if preedit == "zhongguo" {
                candidates = [CandidateItem(index: 0, text: "中国"), CandidateItem(index: 1, text: "重国")]
            } else if preedit == "nihao" {
                candidates = [CandidateItem(index: 0, text: "你好"), CandidateItem(index: 1, text: "拟好")]
            } else if preedit == "rmb" {
                candidates = [CandidateItem(index: 0, text: "人民币")]
            } else if preedit == "nl" {
                candidates = [CandidateItem(index: 0, text: "能力")]
            } else {
                candidates = [CandidateItem(index: 0, text: preedit)]
            }
            return EngineOutput(preedit: preedit, candidates: candidates)
        case .backspace:
            if !preedit.isEmpty { preedit.removeLast() }
            if preedit.isEmpty { candidates = [] }
            return EngineOutput(preedit: preedit, candidates: candidates)
        case .space:
            let committed = candidates.first?.text ?? preedit
            clearComposition()
            return EngineOutput(committedText: committed)
        case .enter:
            let committed = preedit
            clearComposition()
            return EngineOutput(committedText: committed)
        case .escape:
            clearComposition()
            return EngineOutput()
        }
    }

    func selectCandidate(at index: Int) -> EngineOutput {
        let text = candidates.first(where: { $0.index == index })?.text
        clearComposition()
        return EngineOutput(committedText: text)
    }

    func deleteCandidate(at index: Int) -> EngineOutput {
        deletedIndices.append(index)
        candidates.removeAll { $0.index == index }
        return EngineOutput(preedit: preedit, candidates: candidates)
    }

    func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem] {
        candidates
    }

    func clearComposition() {
        preedit = ""
        candidates = []
    }

    func releaseTransientMemory() {}

    func applyFuzzyPinyin(_ config: FuzzyPinyinConfig) {
        appliedFuzzyConfigs.append(config)
    }
}

@Test func testV15TraditionalChineseToggleConvertsCandidatesAndCommits() {
    let engine = V15MockEngine()
    let coordinator = InputCoordinator(engine: engine)
    coordinator.enableEmojiCandidates = false

    for ch in "zhongguo" {
        _ = coordinator.handle(.character(String(ch)))
    }
    let simpOut = coordinator.handle(.toggleTraditionalChinese)
    #expect(coordinator.traditionalChineseEnabled == true)
    #expect(simpOut.candidates.first?.text == "中國")

    let committed = coordinator.selectCandidate(at: 0)
    #expect(committed.textToInsert == "中國")

    // Toggle back to Simplified
    _ = coordinator.handle(.toggleTraditionalChinese)
    #expect(coordinator.traditionalChineseEnabled == false)
    for ch in "zhongguo" {
        _ = coordinator.handle(.character(String(ch)))
    }
    let backToSimp = coordinator.selectCandidate(at: 0)
    #expect(backToSimp.textToInsert == "中国")
}

@Test func testV15RMBAndLunarVirtualCandidates() {
    let engine = V15MockEngine()
    let coordinator = InputCoordinator(engine: engine)
    coordinator.enableEmojiCandidates = false

    // Type rmb123.45
    for ch in "rmb123.45" {
        _ = coordinator.handle(.character(String(ch)))
    }
    let rmbCommit = coordinator.handle(.space)
    #expect(rmbCommit.textToInsert == "壹佰贰拾叁元肆角伍分")

    // Type nl -> lunar virtual candidate injected
    _ = coordinator.handle(.character("n"))
    let nlOut = coordinator.handle(.character("l"))
    let lunarCandidate = nlOut.candidates.first { $0.comment == "农历" }
    #expect(lunarCandidate != nil)
    #expect(lunarCandidate?.text.contains("年") == true)
}

@Test func testV15PickFirstLastCharacterAndDeleteCandidate() {
    let engine = V15MockEngine()
    let coordinator = InputCoordinator(engine: engine)
    coordinator.enableEmojiCandidates = false

    for ch in "nihao" {
        _ = coordinator.handle(.character(String(ch)))
    }
    let firstChar = coordinator.selectCandidateCharacter(at: 0, pickFirst: true)
    #expect(firstChar.textToInsert == "你")
    #expect(!coordinator.hasActiveComposition)

    for ch in "nihao" {
        _ = coordinator.handle(.character(String(ch)))
    }
    let lastChar = coordinator.selectCandidateCharacter(at: 0, pickFirst: false)
    #expect(lastChar.textToInsert == "好")

    for ch in "nihao" {
        _ = coordinator.handle(.character(String(ch)))
    }
    let afterDelete = coordinator.deleteCandidate(at: 0)
    #expect(engine.deletedIndices == [0])
    #expect(afterDelete.candidates.first?.text == "拟好")
}

@Test func testV15UnicodeFontStyleAndAsciiContextBypass() {
    let engine = V15MockEngine()
    let coordinator = InputCoordinator(engine: engine)
    coordinator.isChineseActive = false
    coordinator.unicodeFontStyle = .mathBold

    let boldA = coordinator.handle(.character("A"))
    #expect(boldA.textToInsert == "𝐀")

    // ASCII-only context (password/URL) must bypass fancy Unicode
    coordinator.setAsciiContext(true)
    let plainA = coordinator.handle(.character("A"))
    #expect(plainA.textToInsert == "A")

    // Cycle Unicode font style
    coordinator.setAsciiContext(false)
    _ = coordinator.handle(.cycleUnicodeFontStyle)
    #expect(coordinator.unicodeFontStyle == .doubleStruck)
}

@Test func testV15FuzzyPinyinForwardsToEngine() {
    let engine = V15MockEngine()
    let coordinator = InputCoordinator(engine: engine)
    var cfg = FuzzyPinyinConfig()
    cfg.nL = true
    coordinator.fuzzyPinyin = cfg
    #expect(engine.appliedFuzzyConfigs.last == cfg)
}
