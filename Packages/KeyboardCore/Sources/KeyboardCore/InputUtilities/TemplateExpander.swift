import Foundation

/// Expands dynamic placeholder tokens (`{{date}}`, `{{time}}`, `{{datetime}}`, `{{weekday}}`, `{{clipboard}}`)
/// inside snippets and personal custom phrases.
public enum TemplateExpander {
    public struct Result: Equatable, Sendable {
        public var text: String
        public var missingClipboard: Bool

        public init(text: String, missingClipboard: Bool) {
            self.text = text
            self.missingClipboard = missingClipboard
        }
    }

    private static let chineseWeekdays = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]

    public static func expand(
        _ template: String,
        now: Date = Date(),
        timeZone: TimeZone = .current,
        clipboardText: String? = nil
    ) -> Result {
        guard template.contains("{{") else {
            return Result(text: template, missingClipboard: false)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: now)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let weekdayIdx = max(0, min((comps.weekday ?? 1) - 1, chineseWeekdays.count - 1))

        let dateStr = String(format: "%04d-%02d-%02d", year, month, day)
        let timeStr = String(format: "%02d:%02d", hour, minute)
        let dateTimeStr = "\(dateStr) \(timeStr)"
        let weekdayStr = chineseWeekdays[weekdayIdx]

        var output = template
        output = output.replacingOccurrences(of: "{{date}}", with: dateStr)
        output = output.replacingOccurrences(of: "{{time}}", with: timeStr)
        output = output.replacingOccurrences(of: "{{datetime}}", with: dateTimeStr)
        output = output.replacingOccurrences(of: "{{weekday}}", with: weekdayStr)
        if output.contains("{{lunar}}") {
            output = output.replacingOccurrences(
                of: "{{lunar}}",
                with: FormatConverter.lunarDateString(for: now, timeZone: timeZone)
            )
        }
        if output.contains("{{timestamp}}") {
            output = output.replacingOccurrences(
                of: "{{timestamp}}",
                with: FormatConverter.unixTimestampString(for: now)
            )
        }

        var missingClipboard = false
        if output.contains("{{clipboard}}") {
            if let clip = clipboardText, !clip.isEmpty {
                output = output.replacingOccurrences(of: "{{clipboard}}", with: clip)
            } else {
                missingClipboard = true
                output = output.replacingOccurrences(of: "{{clipboard}}", with: "")
            }
        }
        return Result(text: output, missingClipboard: missingClipboard)
    }
}
