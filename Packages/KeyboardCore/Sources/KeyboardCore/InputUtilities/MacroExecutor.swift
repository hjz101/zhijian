import Foundation

/// A single concrete operation produced by `MacroExecutor` for execution on a text proxy or test buffer.
public enum MacroOperation: Equatable, Sendable {
    case insertText(String)
    case deleteBackward(Int)
    case moveCursor(Int)
}

/// Ordered plan produced from a `[MacroStep]` sequence, including whether a `{{clipboard}}` template lacked access.
public struct MacroExecutionPlan: Equatable, Sendable {
    public var operations: [MacroOperation]
    public var missingClipboardForTemplate: Bool

    public init(operations: [MacroOperation] = [], missingClipboardForTemplate: Bool = false) {
        self.operations = operations
        self.missingClipboardForTemplate = missingClipboardForTemplate
    }
}

/// Pure-Swift planner for multi-step macro keys.
/// Evaluates `clipboardTextProvider` lazily at most once per macro execution, and ONLY when `{{clipboard}}` is present.
public enum MacroExecutor: Sendable {
    public static func buildPlan(
        steps: [MacroStep],
        now: Date = Date(),
        clipboardTextProvider: (() -> String?)? = nil
    ) -> MacroExecutionPlan {
        let cleanSteps = MacroStep.sanitizedSteps(steps)
        guard !cleanSteps.isEmpty else {
            return MacroExecutionPlan()
        }

        let needsClipboard = cleanSteps.contains { step in
            if case let .insertText(text) = step {
                return text.contains("{{clipboard}}")
            }
            return false
        }

        let cachedClipboard: String? = needsClipboard ? clipboardTextProvider?() : nil

        var operations: [MacroOperation] = []
        operations.reserveCapacity(cleanSteps.count)
        var missingClipboard = false

        for step in cleanSteps {
            switch step {
            case .insertText(let raw):
                if raw.contains("{{") {
                    let expanded = TemplateExpander.expand(raw, now: now, clipboardText: cachedClipboard)
                    if expanded.missingClipboard {
                        missingClipboard = true
                    }
                    if !expanded.text.isEmpty {
                        operations.append(.insertText(expanded.text))
                    }
                } else if !raw.isEmpty {
                    operations.append(.insertText(raw))
                }
            case .deleteBackward(let count):
                if count > 0 {
                    operations.append(.deleteBackward(count))
                }
            case .moveCursor(let offset):
                if offset != 0 {
                    operations.append(.moveCursor(offset))
                }
            case .enter:
                operations.append(.insertText("\n"))
            }
        }

        return MacroExecutionPlan(
            operations: operations,
            missingClipboardForTemplate: missingClipboard
        )
    }
}
