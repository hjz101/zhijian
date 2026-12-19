import Foundation
import KeyboardCore

/// Result produced by `InputCoordinator` for the host keyboard controller or preview field.
public struct CoordinatorOutput: Equatable, Sendable {
    public var textToInsert: String?
    public var deleteBackwardCount: Int
    public var cursorOffsetAfterInsert: Int
    public var missingClipboardForTemplate: Bool
    public var preedit: String
    public var candidates: [CandidateItem]
    public var hasMoreCandidates: Bool
    public var isChineseActive: Bool

    public init(
        textToInsert: String? = nil,
        deleteBackwardCount: Int = 0,
        cursorOffsetAfterInsert: Int = 0,
        missingClipboardForTemplate: Bool = false,
        preedit: String = "",
        candidates: [CandidateItem] = [],
        hasMoreCandidates: Bool = false,
        isChineseActive: Bool = true
    ) {
        self.textToInsert = textToInsert
        self.deleteBackwardCount = deleteBackwardCount
        self.cursorOffsetAfterInsert = cursorOffsetAfterInsert
        self.missingClipboardForTemplate = missingClipboardForTemplate
        self.preedit = preedit
        self.candidates = candidates
        self.hasMoreCandidates = hasMoreCandidates
        self.isChineseActive = isChineseActive
    }
}

/// Bridges `KeyAction` events to the active `InputMethodEngine`, handling Chinese/English
/// routing, custom phrase injection, inline calculator, punctuation auto-pairing,
/// Pinyin-to-Emoji suggestions, and committing top candidates before `.insertText`.
public final class InputCoordinator {
    private enum VirtualCandidate {
        case customPhrase(expandedText: String, missingClipboard: Bool)
        case calculator(text: String)
        case emoji(String)
    }

    public let engine: any InputMethodEngine
    public private(set) var isAsciiContext: Bool = false

    public var enableEmojiCandidates: Bool = true
    public var autoPairPunctuation: Bool = true
    public var clipboardTextProvider: (() -> String?)?

    public var customPhrases: [CustomPhrase] = [] {
        didSet { rebuildCustomPhraseIndex() }
    }

    private var customPhraseIndex: [String: [CustomPhrase]] = [:]
    private var currentPreedit: String = ""
    private var currentCandidates: [CandidateItem] = []
    private var rimeCandidates: [CandidateItem] = []
    private var virtualCandidates: [Int: VirtualCandidate] = [:]
    private var hasMoreCandidates: Bool = false
    private var currentPage: Int = 0
    private var rawInputBuffer: String = ""
    private var calculatorBuffer: String?

    public var hasActiveComposition: Bool {
        !currentPreedit.isEmpty || calculatorBuffer != nil
    }

    public var isChineseActive: Bool {
        get { engine.isChineseActive }
        set {
            engine.isChineseActive = newValue
            if !newValue && (!currentPreedit.isEmpty || calculatorBuffer != nil) {
                clearComposition()
            }
        }
    }

    public init(engine: any InputMethodEngine) {
        self.engine = engine
    }

    public func setAsciiContext(_ isAscii: Bool) {
        isAsciiContext = isAscii
        if isAscii && (!currentPreedit.isEmpty || calculatorBuffer != nil) {
            clearComposition()
        }
    }

    @discardableResult
    public func selectSchema(_ schemaId: String) -> Bool {
        clearComposition()
        return engine.selectSchema(schemaId)
    }

    public func handle(_ action: KeyAction) -> CoordinatorOutput {
        // Handle active inline calculator session first.
        if calculatorBuffer != nil {
            return handleInCalculatorMode(action)
        }

        switch action {
        case .character(let value):
            if value == "=" && currentPreedit.isEmpty && !isAsciiContext {
                return enterCalculatorMode()
            }
            if isAsciiContext || !engine.isChineseActive {
                return maybeAutoPairOutput(for: value)
            }
            if value.count == 1, let ch = value.first, ch.isASCII {
                let wasEmpty = currentPreedit.isEmpty
                if ch.isLetter || ch.isNumber {
                    rawInputBuffer.append(ch.lowercased())
                }
                let output = apply(engine.processKey(.ascii(ch)))
                if wasEmpty && output.preedit.isEmpty, let committed = output.textToInsert {
                    return maybeAutoPairOutput(for: committed)
                }
                return output
            }
            return commitTopCandidatesAndAppend(value)

        case .insertText(let literal):
            if literal == "=" && currentPreedit.isEmpty && !isAsciiContext {
                return enterCalculatorMode()
            }
            if currentPreedit.isEmpty {
                return maybeAutoPairOutput(for: literal)
            }
            return commitTopCandidatesAndAppend(literal)

        case .backspace:
            if isAsciiContext || !engine.isChineseActive || currentPreedit.isEmpty {
                return stateOutput(deleteBackwardCount: 1)
            }
            let out = apply(engine.processKey(.backspace))
            syncRawInputBufferFromPreedit(out.preedit)
            return out

        case .space:
            if isAsciiContext || !engine.isChineseActive || currentPreedit.isEmpty {
                return stateOutput(textToInsert: " ")
            }
            if let top = currentCandidates.first, top.index < 0 {
                return selectCandidate(at: top.index)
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

        case .macro:
            if !currentPreedit.isEmpty {
                return commitTopCandidatesAndAppend("")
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
             .openClipboardHistory,
             .openEmojiPanel,
             .cycleInputSchema,
             .toggleTrackpad:
            return stateOutput()
        }
    }

    public func selectCandidate(at index: Int) -> CoordinatorOutput {
        if index < 0, let virtual = virtualCandidates[index] {
            switch virtual {
            case let .customPhrase(expandedText, missingClipboard):
                clearComposition()
                return stateOutput(
                    textToInsert: expandedText,
                    missingClipboardForTemplate: missingClipboard
                )
            case let .calculator(text):
                clearCalculatorState()
                return stateOutput(textToInsert: text)
            case let .emoji(emoji):
                clearComposition()
                return stateOutput(textToInsert: emoji)
            }
        }
        let out = apply(engine.selectCandidate(at: index))
        if !out.preedit.isEmpty {
            syncRawInputBufferFromPreedit(out.preedit)
        }
        return out
    }

    public func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem] {
        engine.fetchCandidates(page: page, pageSize: pageSize)
    }

    public func loadMoreCandidates(pageSize: Int = 9) -> CoordinatorOutput {
        guard calculatorBuffer == nil,
              !isAsciiContext,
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
        let existingIndices = Set(rimeCandidates.map(\.index))
        let newItems = pageResult.items.filter { !existingIndices.contains($0.index) }
        guard !newItems.isEmpty else {
            hasMoreCandidates = false
            return stateOutput()
        }
        currentPage = nextPage
        rimeCandidates.append(contentsOf: newItems)
        currentCandidates.append(contentsOf: newItems)
        hasMoreCandidates = pageResult.hasMore
        return stateOutput()
    }

    public func clearComposition() {
        engine.clearComposition()
        clearCalculatorState()
        currentPreedit = ""
        currentCandidates = []
        rimeCandidates = []
        virtualCandidates.removeAll(keepingCapacity: false)
        hasMoreCandidates = false
        currentPage = 0
        rawInputBuffer = ""
    }

    // MARK: - Inline Calculator Mode

    private func enterCalculatorMode() -> CoordinatorOutput {
        calculatorBuffer = "="
        currentPreedit = "="
        currentCandidates = []
        virtualCandidates.removeAll(keepingCapacity: false)
        hasMoreCandidates = false
        return stateOutput()
    }

    private func clearCalculatorState() {
        calculatorBuffer = nil
        currentPreedit = ""
        currentCandidates = []
        virtualCandidates.removeAll(keepingCapacity: false)
        hasMoreCandidates = false
    }

    private func handleInCalculatorMode(_ action: KeyAction) -> CoordinatorOutput {
        guard var buffer = calculatorBuffer else { return stateOutput() }

        switch action {
        case .character(let value), .insertText(let value):
            if value.count == 1, let ch = value.first,
               InlineCalculator.isAllowedExpressionCharacter(ch),
               buffer.count <= InlineCalculator.maxLength {
                // Only stay in calculator mode if the first char after '=' starts a numeric expression.
                if buffer == "=", !(ch.isNumber || ch == "(" || ch == "-") {
                    clearCalculatorState()
                    return stateOutput(textToInsert: "=" + value)
                }
                buffer.append(ch)
                return updateCalculatorBuffer(buffer)
            }
            clearCalculatorState()
            return stateOutput(textToInsert: buffer + value)

        case .backspace:
            buffer.removeLast()
            if buffer.isEmpty {
                clearCalculatorState()
                return stateOutput()
            }
            return updateCalculatorBuffer(buffer)

        case .space:
            if let top = currentCandidates.first, top.index < 0 {
                return selectCandidate(at: top.index)
            }
            clearCalculatorState()
            return stateOutput(textToInsert: buffer + " ")

        case .enter:
            if let top = currentCandidates.first, top.index < 0 {
                return selectCandidate(at: top.index)
            }
            clearCalculatorState()
            return stateOutput(textToInsert: buffer + "\n")

        case .switchLayer:
            // Preserve active calculator buffer when user switches to symbols/numbers layer to tap operators.
            return stateOutput()

        default:
            clearCalculatorState()
            return handle(action)
        }
    }

    private func updateCalculatorBuffer(_ buffer: String) -> CoordinatorOutput {
        calculatorBuffer = buffer
        currentPreedit = buffer
        virtualCandidates.removeAll(keepingCapacity: false)

        let expr = String(buffer.dropFirst())
        if Self.containsBinaryOperator(expr), let result = InlineCalculator.evaluate(expr) {
            let fullEq = "\(expr)=\(result)"
            virtualCandidates[-1] = .calculator(text: result)
            virtualCandidates[-2] = .calculator(text: fullEq)
            currentCandidates = [
                CandidateItem(index: -1, text: result, comment: "计算"),
                CandidateItem(index: -2, text: fullEq, comment: "等式"),
            ]
        } else {
            currentCandidates = []
        }
        hasMoreCandidates = false
        return stateOutput()
    }

    private static func containsBinaryOperator(_ expr: String) -> Bool {
        let trimmed = expr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return false }
        let afterLeadingSign = trimmed.dropFirst()
        return afterLeadingSign.contains { "+-*/×÷".contains($0) }
    }

    // MARK: - Auto-Pair Punctuation & Candidate Merging

    private func maybeAutoPairOutput(for text: String) -> CoordinatorOutput {
        if autoPairPunctuation, let closing = PunctuationPairer.closingPair(for: text) {
            return stateOutput(
                textToInsert: text + closing,
                cursorOffsetAfterInsert: -1
            )
        }
        return stateOutput(textToInsert: text)
    }

    private func rebuildCustomPhraseIndex() {
        var map: [String: [CustomPhrase]] = [:]
        for phrase in customPhrases {
            let clean = phrase.sanitized()
            guard !clean.code.isEmpty, !clean.text.isEmpty else { continue }
            map[clean.code, default: []].append(clean)
        }
        for (code, list) in map {
            map[code] = list.sorted { $0.priority > $1.priority }
        }
        customPhraseIndex = map
    }

    private func commitTopCandidatesAndAppend(_ literal: String) -> CoordinatorOutput {
        var combined = ""
        var missingClipboard = false
        if !currentPreedit.isEmpty {
            if let top = currentCandidates.first, top.index < 0,
               case let .customPhrase(expanded, missing) = virtualCandidates[top.index] {
                combined = expanded
                missingClipboard = missing
                clearComposition()
            } else {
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
                rimeCandidates = []
                virtualCandidates.removeAll(keepingCapacity: false)
                hasMoreCandidates = false
                currentPage = 0
                rawInputBuffer = ""
            }
        }
        combined += literal
        return stateOutput(
            textToInsert: combined.isEmpty ? nil : combined,
            missingClipboardForTemplate: missingClipboard
        )
    }

    private func syncRawInputBufferFromPreedit(_ preedit: String) {
        let stripped = preedit.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        rawInputBuffer = stripped
        if !preedit.isEmpty {
            rebuildMergedCandidates()
        }
    }

    private func apply(_ output: EngineOutput) -> CoordinatorOutput {
        currentPreedit = output.preedit
        rimeCandidates = output.candidates
        hasMoreCandidates = output.hasMoreCandidates
        currentPage = 0

        if output.preedit.isEmpty {
            rawInputBuffer = ""
            currentCandidates = []
            virtualCandidates.removeAll(keepingCapacity: false)
            return stateOutput(textToInsert: output.committedText)
        }

        rebuildMergedCandidates()
        return stateOutput(textToInsert: output.committedText)
    }

    private func rebuildMergedCandidates() {
        virtualCandidates.removeAll(keepingCapacity: false)
        var nextVirtualIndex = -1
        var merged: [CandidateItem] = []

        // 1. Prepend matching personal custom phrases at index 0.
        let lookupKey = rawInputBuffer.isEmpty
            ? currentPreedit.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
            : rawInputBuffer
        if !lookupKey.isEmpty, let matches = customPhraseIndex[lookupKey] {
            let topMatches = Array(matches.prefix(3))
            // Avoid reading UIPasteboard unless a matching phrase actually references {{clipboard}}.
            let needsClipboard = topMatches.contains { $0.text.contains("{{clipboard}}") }
            let clipText = needsClipboard ? clipboardTextProvider?() : nil
            for phrase in topMatches {
                let expanded = TemplateExpander.expand(phrase.text, clipboardText: clipText)
                let idx = nextVirtualIndex
                nextVirtualIndex -= 1
                virtualCandidates[idx] = .customPhrase(
                    expandedText: expanded.text,
                    missingClipboard: expanded.missingClipboard
                )
                merged.append(CandidateItem(index: idx, text: expanded.text, comment: "快捷词"))
            }
        }

        // 2. Append Rime candidates.
        let customCount = merged.count
        merged.append(contentsOf: rimeCandidates)

        // 3. Inject up to 2 matching Emojis at slots 2-3 (never displacing index 0 Chinese text).
        if enableEmojiCandidates, !isAsciiContext, engine.isChineseActive {
            let emojis = EmojiCatalog.matchingEmojis(forPinyin: lookupKey, limit: 2)
            if !emojis.isEmpty {
                var insertPos = min(customCount + 2, merged.count)
                for emoji in emojis {
                    let idx = nextVirtualIndex
                    nextVirtualIndex -= 1
                    virtualCandidates[idx] = .emoji(emoji)
                    merged.insert(CandidateItem(index: idx, text: emoji), at: insertPos)
                    insertPos += 1
                }
            }
        }

        currentCandidates = merged
    }

    private func stateOutput(
        textToInsert: String? = nil,
        deleteBackwardCount: Int = 0,
        cursorOffsetAfterInsert: Int = 0,
        missingClipboardForTemplate: Bool = false
    ) -> CoordinatorOutput {
        CoordinatorOutput(
            textToInsert: textToInsert,
            deleteBackwardCount: deleteBackwardCount,
            cursorOffsetAfterInsert: cursorOffsetAfterInsert,
            missingClipboardForTemplate: missingClipboardForTemplate,
            preedit: currentPreedit,
            candidates: currentCandidates,
            hasMoreCandidates: hasMoreCandidates,
            isChineseActive: engine.isChineseActive
        )
    }
}
