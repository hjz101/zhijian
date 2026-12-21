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
/// routing, custom phrase injection, inline calculator, RMB/lunar format conversion,
/// simplified/traditional script conversion, fancy Unicode fonts, punctuation auto-pairing,
/// Pinyin-to-Emoji suggestions, and committing top candidates before `.insertText`.
public final class InputCoordinator {
    private enum VirtualCandidate {
        case customPhrase(expandedText: String, missingClipboard: Bool)
        case calculator(text: String)
        case formatConversion(text: String)
        case emoji(String)
    }

    public let engine: any InputMethodEngine
    public private(set) var isAsciiContext: Bool = false

    public var enableEmojiCandidates: Bool = true
    public var autoPairPunctuation: Bool = true
    public var geometricErrorCorrectionEnabled: Bool = false
    public var traditionalChineseEnabled: Bool = false {
        didSet {
            if traditionalChineseEnabled != oldValue, !currentPreedit.isEmpty {
                rebuildMergedCandidates()
            }
        }
    }
    public var unicodeFontStyle: UnicodeFontStyle = .normal
    public var fuzzyPinyin: FuzzyPinyinConfig = FuzzyPinyinConfig() {
        didSet {
            if fuzzyPinyin != oldValue {
                engine.applyFuzzyPinyin(fuzzyPinyin)
            }
        }
    }
    public var clipboardTextProvider: (() -> String?)?

    public var customPhrases: [CustomPhrase] = [] {
        didSet { rebuildCustomPhraseIndex() }
    }

    private var customPhraseIndex: [String: [CustomPhrase]] = [:]
    public private(set) var currentPreedit: String = ""
    private var currentCandidates: [CandidateItem] = []
    private var rimeCandidates: [CandidateItem] = []
    private var virtualCandidates: [Int: VirtualCandidate] = [:]
    private var hasMoreCandidates: Bool = false
    private var currentPage: Int = 0
    private var rawInputBuffer: String = ""
    private var calculatorBuffer: String?
    private var rmbBuffer: String?

    public var hasActiveComposition: Bool {
        !currentPreedit.isEmpty || calculatorBuffer != nil || rmbBuffer != nil
    }

    public var isChineseActive: Bool {
        get { engine.isChineseActive }
        set {
            engine.isChineseActive = newValue
            if !newValue && (!currentPreedit.isEmpty || calculatorBuffer != nil || rmbBuffer != nil) {
                clearComposition()
            }
        }
    }

    public init(engine: any InputMethodEngine) {
        self.engine = engine
    }

    public func setAsciiContext(_ isAscii: Bool) {
        isAsciiContext = isAscii
        if isAscii && (!currentPreedit.isEmpty || calculatorBuffer != nil || rmbBuffer != nil) {
            clearComposition()
        }
    }

    @discardableResult
    public func selectSchema(_ schemaId: String) -> Bool {
        clearComposition()
        let ok = engine.selectSchema(schemaId)
        if ok {
            engine.applyFuzzyPinyin(fuzzyPinyin)
        }
        return ok
    }

    public func handle(_ action: KeyAction, alternativeCharacters: [String] = []) -> CoordinatorOutput {
        // Handle active inline calculator session first.
        if calculatorBuffer != nil {
            return handleInCalculatorMode(action)
        }
        // Handle active RMB uppercase conversion session (`rmb` + digits/dot).
        if rmbBuffer != nil {
            return handleInRMBMode(action)
        }

        switch action {
        case .character(let value):
            if value == "=" && currentPreedit.isEmpty && !isAsciiContext {
                return enterCalculatorMode()
            }
            // Transition into RMB mode when user already typed "rmb" and now taps a digit.
            if !isAsciiContext && engine.isChineseActive
                && rawInputBuffer == "rmb"
                && value.count == 1, let ch = value.first, ch.isASCII, ch.isNumber {
                engine.clearComposition()
                return updateRMBBuffer("rmb" + value)
            }
            if isAsciiContext || !engine.isChineseActive {
                let styled = UnicodeStyleTransformer.transform(
                    value,
                    style: unicodeFontStyle,
                    isAsciiContext: isAsciiContext
                )
                return maybeAutoPairOutput(for: styled)
            }
            if value.count == 1, let ch = value.first, ch.isASCII {
                let wasEmpty = currentPreedit.isEmpty
                if ch.isLetter || ch.isNumber {
                    rawInputBuffer.append(ch.lowercased())
                }
                var engineOutput = engine.processKey(.ascii(ch))
                if geometricErrorCorrectionEnabled,
                   ch.isLetter,
                   !alternativeCharacters.isEmpty,
                   engine.activeSchemaId == BuiltinRimeSchema.pinyin.rawValue,
                   engineOutput.candidates.isEmpty,
                   !engineOutput.preedit.isEmpty,
                   engineOutput.committedText == nil {
                    var corrected = false
                    for alt in alternativeCharacters.prefix(3) {
                        guard alt.count == 1, let altChar = alt.first, altChar.isASCII, altChar.isLetter else {
                            continue
                        }
                        _ = engine.processKey(.backspace)
                        let altOut = engine.processKey(.ascii(altChar))
                        if !altOut.candidates.isEmpty {
                            if !rawInputBuffer.isEmpty {
                                rawInputBuffer.removeLast()
                            }
                            rawInputBuffer.append(altChar.lowercased())
                            engineOutput = altOut
                            corrected = true
                            break
                        }
                    }
                    if !corrected {
                        _ = engine.processKey(.backspace)
                        engineOutput = engine.processKey(.ascii(ch))
                    }
                }
                let output = apply(engineOutput)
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
            if !isAsciiContext && engine.isChineseActive
                && rawInputBuffer == "rmb"
                && literal.count == 1, let ch = literal.first, ch.isASCII, ch.isNumber {
                engine.clearComposition()
                return updateRMBBuffer("rmb" + literal)
            }
            let transformed = isAsciiContext
                ? literal
                : UnicodeStyleTransformer.transform(literal, style: unicodeFontStyle, isAsciiContext: false)
            if currentPreedit.isEmpty {
                return maybeAutoPairOutput(for: transformed)
            }
            return commitTopCandidatesAndAppend(transformed)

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

        case .toggleTraditionalChinese:
            traditionalChineseEnabled.toggle()
            return stateOutput()

        case .cycleUnicodeFontStyle:
            unicodeFontStyle = unicodeFontStyle.nextCycled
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
             .toggleTrackpad,
             .openTextEditPanel,
             .toggleFloatingMode,
             .openTranslationPanel,
             .openAIAssistPanel:
            return stateOutput()
        }
    }

    public func selectCandidate(at index: Int) -> CoordinatorOutput {
        if index < 0, let virtual = virtualCandidates[index] {
            switch virtual {
            case let .customPhrase(expandedText, missingClipboard):
                clearComposition()
                return stateOutput(
                    textToInsert: convertScriptIfNeeded(expandedText),
                    missingClipboardForTemplate: missingClipboard
                )
            case let .calculator(text):
                clearCalculatorState()
                return stateOutput(textToInsert: text)
            case let .formatConversion(text):
                clearComposition()
                return stateOutput(textToInsert: convertScriptIfNeeded(text))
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

    /// Commits only the first or last character of the candidate at `index` ("以词定字") and clears composition.
    public func selectCandidateCharacter(at index: Int, pickFirst: Bool) -> CoordinatorOutput {
        guard let candidate = currentCandidates.first(where: { $0.index == index }),
              !candidate.text.isEmpty else {
            return stateOutput()
        }
        let chosen: Character? = pickFirst ? candidate.text.first : candidate.text.last
        guard let chosen else { return stateOutput() }
        clearComposition()
        return stateOutput(textToInsert: String(chosen))
    }

    /// Deletes a user-dictionary candidate from the underlying engine (`index >= 0`) and refreshes candidates.
    public func deleteCandidate(at index: Int) -> CoordinatorOutput {
        guard index >= 0, calculatorBuffer == nil, rmbBuffer == nil else {
            return stateOutput()
        }
        let out = apply(engine.deleteCandidate(at: index))
        if !out.preedit.isEmpty {
            syncRawInputBufferFromPreedit(out.preedit)
        }
        return out
    }

    public func fetchCandidates(page: Int, pageSize: Int) -> [CandidateItem] {
        engine.fetchCandidates(page: page, pageSize: pageSize).map(displayCandidate)
    }

    public func loadMoreCandidates(pageSize: Int = 9) -> CoordinatorOutput {
        guard calculatorBuffer == nil,
              rmbBuffer == nil,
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
        currentCandidates.append(contentsOf: newItems.map(displayCandidate))
        hasMoreCandidates = pageResult.hasMore
        return stateOutput()
    }

    public func clearComposition() {
        engine.clearComposition()
        clearCalculatorState()
        rmbBuffer = nil
        currentPreedit = ""
        currentCandidates = []
        rimeCandidates = []
        virtualCandidates.removeAll(keepingCapacity: false)
        hasMoreCandidates = false
        currentPage = 0
        rawInputBuffer = ""
    }

    // MARK: - Inline RMB Uppercase Mode (`rmb123.45`)

    private func handleInRMBMode(_ action: KeyAction) -> CoordinatorOutput {
        guard var buffer = rmbBuffer else { return stateOutput() }

        switch action {
        case .character(let value), .insertText(let value):
            if value.count == 1, let ch = value.first,
               (ch.isASCII && (ch.isNumber || ch == ".")),
               buffer.count < 20 {
                buffer.append(ch)
                return updateRMBBuffer(buffer)
            }
            rmbBuffer = nil
            clearComposition()
            return stateOutput(textToInsert: buffer + value)

        case .backspace:
            buffer.removeLast()
            if buffer.count <= 3 {
                // Dropped back to "rmb" or shorter; exit RMB mode cleanly.
                clearComposition()
                return stateOutput()
            }
            return updateRMBBuffer(buffer)

        case .space:
            if let top = currentCandidates.first, top.index < 0 {
                return selectCandidate(at: top.index)
            }
            clearComposition()
            return stateOutput(textToInsert: buffer + " ")

        case .enter:
            if let top = currentCandidates.first, top.index < 0 {
                return selectCandidate(at: top.index)
            }
            clearComposition()
            return stateOutput(textToInsert: buffer + "\n")

        case .switchLayer:
            return stateOutput()

        default:
            clearComposition()
            return handle(action)
        }
    }

    private func updateRMBBuffer(_ buffer: String) -> CoordinatorOutput {
        rmbBuffer = buffer
        currentPreedit = buffer
        virtualCandidates.removeAll(keepingCapacity: false)

        let numberPart = String(buffer.dropFirst(3))
        if let converted = FormatConverter.rmbUppercase(from: numberPart) {
            let displayed = convertScriptIfNeeded(converted)
            virtualCandidates[-1] = .formatConversion(text: converted)
            currentCandidates = [
                CandidateItem(index: -1, text: displayed, comment: "大写金额"),
            ]
        } else {
            currentCandidates = []
        }
        hasMoreCandidates = false
        return stateOutput()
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

    // MARK: - Script Conversion, Auto-Pair & Candidate Merging

    private func convertScriptIfNeeded(_ text: String) -> String {
        traditionalChineseEnabled ? ChineseScriptConverter.toTraditional(text) : text
    }

    private func displayCandidate(_ candidate: CandidateItem) -> CandidateItem {
        guard traditionalChineseEnabled else { return candidate }
        return CandidateItem(
            index: candidate.index,
            text: ChineseScriptConverter.toTraditional(candidate.text),
            comment: candidate.comment
        )
    }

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
                combined = convertScriptIfNeeded(expanded)
                missingClipboard = missing
                clearComposition()
            } else {
                for _ in 0..<16 {
                    let step = engine.selectCandidate(at: 0)
                    if let piece = step.committedText, !piece.isEmpty {
                        combined += convertScriptIfNeeded(piece)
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

        let committed = output.committedText.map(convertScriptIfNeeded)

        if output.preedit.isEmpty {
            rawInputBuffer = ""
            currentCandidates = []
            virtualCandidates.removeAll(keepingCapacity: false)
            return stateOutput(textToInsert: committed)
        }

        rebuildMergedCandidates()
        return stateOutput(textToInsert: committed)
    }

    private func rebuildMergedCandidates() {
        virtualCandidates.removeAll(keepingCapacity: false)
        var nextVirtualIndex = -1
        var merged: [CandidateItem] = []

        let lookupKey = rawInputBuffer.isEmpty
            ? currentPreedit.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
            : rawInputBuffer

        // 1. Prepend matching personal custom phrases at index 0.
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
                merged.append(CandidateItem(index: idx, text: convertScriptIfNeeded(expanded.text), comment: "快捷词"))
            }
        }

        // 1b. Inject lunar date candidate when user types "nl" in Chinese mode.
        if lookupKey == "nl", !isAsciiContext, engine.isChineseActive {
            let lunar = FormatConverter.lunarDateString()
            let idx = nextVirtualIndex
            nextVirtualIndex -= 1
            virtualCandidates[idx] = .formatConversion(text: lunar)
            merged.append(CandidateItem(index: idx, text: convertScriptIfNeeded(lunar), comment: "农历"))
        }

        // 2. Append Rime candidates (converted to Traditional if enabled).
        let customCount = merged.count
        merged.append(contentsOf: rimeCandidates.map(displayCandidate))

        // 2b. Runtime Fuzzy Pinyin lookup merge (F01, full pinyin schema only).
        if fuzzyPinyin.hasAnyEnabled,
           !isAsciiContext,
           engine.isChineseActive,
           engine.activeSchemaId == BuiltinRimeSchema.pinyin.rawValue,
           !lookupKey.isEmpty {
            let fuzzyInputs = fuzzyPinyin.alternativePinyinInputs(for: lookupKey, limit: 3)
            if !fuzzyInputs.isEmpty {
                var seenTexts = Set(merged.map(\.text))
                var fuzzyItems: [CandidateItem] = []
                for alt in fuzzyInputs {
                    for cand in engine.lookupCandidates(forInput: alt, limit: 3) {
                        let displayed = convertScriptIfNeeded(cand.text)
                        guard seenTexts.insert(displayed).inserted else { continue }
                        let idx = nextVirtualIndex
                        nextVirtualIndex -= 1
                        virtualCandidates[idx] = .formatConversion(text: cand.text)
                        fuzzyItems.append(CandidateItem(index: idx, text: displayed))
                        if fuzzyItems.count >= 4 { break }
                    }
                    if fuzzyItems.count >= 4 { break }
                }
                if !fuzzyItems.isEmpty {
                    let insertPos = min(customCount + (rimeCandidates.isEmpty ? 0 : 1), merged.count)
                    merged.insert(contentsOf: fuzzyItems, at: insertPos)
                }
            }
        }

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
