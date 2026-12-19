import Foundation
import KeyboardCore

/// Result produced by `InputCoordinator` for the host keyboard controller or preview field.
public struct CoordinatorOutput: Equatable, Sendable {
    public var textToInsert: String?
    public var deleteBackwardCount: Int
    public var preedit: String
    public var candidates: [CandidateItem]
    public var hasMoreCandidates: Bool
    public var isChineseActive: Bool

    public init(
        textToInsert: String? = nil,
        deleteBackwardCount: Int = 0,
        preedit: String = "",
        candidates: [CandidateItem] = [],
        hasMoreCandidates: Bool = false,
        isChineseActive: Bool = true
    ) {
        self.textToInsert = textToInsert
        self.deleteBackwardCount = deleteBackwardCount
        self.preedit = preedit
        self.candidates = candidates
        self.hasMoreCandidates = hasMoreCandidates
        self.isChineseActive = isChineseActive
    }
}

/// Bridges `KeyAction` events to the active `InputMethodEngine`, handling Chinese/English
/// routing, ASCII keyboard contexts, and committing top candidates before `.insertText`.
public final class InputCoordinator {
    public let engine: any InputMethodEngine
    public private(set) var isAsciiContext: Bool = false

    private var currentPreedit: String = ""
    private var currentCandidates: [CandidateItem] = []
    private var hasMoreCandidates: Bool = false
    private var currentPage: Int = 0

    public var isChineseActive: Bool {
        get { engine.isChineseActive }
        set {
            engine.isChineseActive = newValue
            if !newValue && !currentPreedit.isEmpty {
                clearComposition()
            }
        }
    }

    public init(engine: any InputMethodEngine) {
        self.engine = engine
    }

    public func setAsciiContext(_ isAscii: Bool) {
        isAsciiContext = isAscii
        if isAscii && !currentPreedit.isEmpty {
            clearComposition()
        }
    }

    public func handle(_ action: KeyAction) -> CoordinatorOutput {
        switch action {
        case .character(let value):
            if isAsciiContext || !engine.isChineseActive {
                return stateOutput(textToInsert: value)
            }
            if value.count == 1, let ch = value.first, ch.isASCII {
                return apply(engine.processKey(.ascii(ch)))
            }
            return commitTopCandidatesAndAppend(value)

        case .insertText(let literal):
            return commitTopCandidatesAndAppend(literal)

        case .backspace:
            if isAsciiContext || !engine.isChineseActive || currentPreedit.isEmpty {
                return stateOutput(deleteBackwardCount: 1)
            }
            return apply(engine.processKey(.backspace))

        case .space:
            if isAsciiContext || !engine.isChineseActive || currentPreedit.isEmpty {
                return stateOutput(textToInsert: " ")
            }
            return apply(engine.processKey(.space))

        case .enter:
            if isAsciiContext || !engine.isChineseActive || currentPreedit.isEmpty {
                return stateOutput(textToInsert: "\n")
            }
            return apply(engine.processKey(.enter))

        case .toggleLanguage:
            engine.isChineseActive.toggle()
            if !currentPreedit.isEmpty {
                clearComposition()
            }
            return stateOutput()

        case .shift,
             .switchLayer,
             .switchPreset,
             .nextKeyboard,
             .dismissKeyboard,
             .moveCursor,
             .pasteClipboard,
             .toggleOneHanded,
             .openSnippets,
             .openClipboardHistory:
            return stateOutput()
        }
    }

    public func selectCandidate(at index: Int) -> CoordinatorOutput {
        apply(engine.selectCandidate(at: index))
    }

    public func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem] {
        engine.fetchCandidates(page: page, pageSize: pageSize)
    }

    public func loadMoreCandidates(pageSize: Int = 9) -> CoordinatorOutput {
        guard !isAsciiContext,
              engine.isChineseActive,
              !currentPreedit.isEmpty,
              hasMoreCandidates,
              pageSize > 0 else {
            return stateOutput()
        }
        let nextPage = currentPage + 1
        let pageResult = engine.fetchCandidatesPage(page: nextPage, pageSize: pageSize)
        guard !pageResult.items.isEmpty else {
            hasMoreCandidates = false
            return stateOutput()
        }
        let existingIndices = Set(currentCandidates.map(\.index))
        let newItems = pageResult.items.filter { !existingIndices.contains($0.index) }
        guard !newItems.isEmpty else {
            hasMoreCandidates = false
            return stateOutput()
        }
        currentPage = nextPage
        currentCandidates.append(contentsOf: newItems)
        hasMoreCandidates = pageResult.hasMore
        return stateOutput()
    }

    public func clearComposition() {
        engine.clearComposition()
        currentPreedit = ""
        currentCandidates = []
        hasMoreCandidates = false
        currentPage = 0
    }

    // MARK: - Private helpers

    private func commitTopCandidatesAndAppend(_ literal: String) -> CoordinatorOutput {
        var combined = ""
        if !currentPreedit.isEmpty {
            // Loop handles multi-segment compositions where candidate 0 consumes only a prefix.
            for _ in 0..<16 {
                let step = engine.selectCandidate(at: 0)
                if let piece = step.committedText, !piece.isEmpty {
                    combined += piece
                } else {
                    break
                }
                currentPreedit = step.preedit
                if step.preedit.isEmpty {
                    break
                }
            }
            if !currentPreedit.isEmpty {
                engine.clearComposition()
            }
            currentPreedit = ""
            currentCandidates = []
            hasMoreCandidates = false
            currentPage = 0
        }
        combined += literal
        return stateOutput(textToInsert: combined.isEmpty ? nil : combined)
    }

    private func apply(_ output: EngineOutput) -> CoordinatorOutput {
        currentPreedit = output.preedit
        currentCandidates = output.candidates
        hasMoreCandidates = output.hasMoreCandidates
        currentPage = 0
        return stateOutput(textToInsert: output.committedText)
    }

    private func stateOutput(
        textToInsert: String? = nil,
        deleteBackwardCount: Int = 0
    ) -> CoordinatorOutput {
        CoordinatorOutput(
            textToInsert: textToInsert,
            deleteBackwardCount: deleteBackwardCount,
            preedit: currentPreedit,
            candidates: currentCandidates,
            hasMoreCandidates: hasMoreCandidates,
            isChineseActive: engine.isChineseActive
        )
    }
}
