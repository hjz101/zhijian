import Foundation
import KeyboardCore

/// Keyboard input event understood by an `InputMethodEngine`.
public enum EngineKeyInput: Equatable, Sendable {
    case ascii(Character)
    case backspace
    case space
    case enter
    case escape
}

/// A single candidate returned by an input engine.
public struct CandidateItem: Equatable, Hashable, Sendable {
    public var index: Int
    public var text: String
    public var comment: String?

    public init(index: Int, text: String, comment: String? = nil) {
        self.index = index
        self.text = text
        self.comment = comment
    }
}

/// Snapshot of committed output and active composition state after an engine operation.
public struct EngineOutput: Equatable, Sendable {
    public var committedText: String?
    public var preedit: String
    public var candidates: [CandidateItem]
    public var hasMoreCandidates: Bool

    public init(
        committedText: String? = nil,
        preedit: String = "",
        candidates: [CandidateItem] = [],
        hasMoreCandidates: Bool = false
    ) {
        self.committedText = committedText
        self.preedit = preedit
        self.candidates = candidates
        self.hasMoreCandidates = hasMoreCandidates
    }
}

/// Pluggable input method engine interface (Pinyin v1; T9/Shuangpin/Wubi future).
public protocol InputMethodEngine: AnyObject {
    var modeId: String { get }
    var activeSchemaId: String { get }
    var isChineseActive: Bool { get set }
    func prepareIfNeeded() async throws
    func processKey(_ key: EngineKeyInput) -> EngineOutput
    func selectCandidate(at index: Int) -> EngineOutput
    func deleteCandidate(at index: Int) -> EngineOutput
    func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem]
    func fetchCandidatesPage(page: Int, pageSize: Int) -> (items: [CandidateItem], hasMore: Bool)
    func clearComposition()
    func releaseTransientMemory()
    func selectSchema(_ schemaId: String) -> Bool
    func applyFuzzyPinyin(_ config: FuzzyPinyinConfig)
    func lookupCandidates(forInput rawInput: String, limit: Int) -> [CandidateItem]
}

public extension InputMethodEngine {
    var activeSchemaId: String { "freekey_pinyin" }

    func selectSchema(_ schemaId: String) -> Bool {
        false
    }

    func deleteCandidate(at index: Int) -> EngineOutput {
        EngineOutput()
    }

    func applyFuzzyPinyin(_ config: FuzzyPinyinConfig) {}

    func lookupCandidates(forInput rawInput: String, limit: Int) -> [CandidateItem] {
        []
    }

    func fetchCandidatesPage(page: Int, pageSize: Int) -> (items: [CandidateItem], hasMore: Bool) {
        let items = fetchCandidates(page: page, pageSize: pageSize)
        guard page >= 0, pageSize > 0, items.count == pageSize else {
            return (items, false)
        }
        let (nextStart, overflow) = (page + 1).multipliedReportingOverflow(by: pageSize)
        guard !overflow else { return (items, false) }
        return (items, !fetchCandidates(page: nextStart, pageSize: 1).isEmpty)
    }
}
