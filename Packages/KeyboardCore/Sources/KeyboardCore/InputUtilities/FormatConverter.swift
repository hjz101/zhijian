import Foundation

/// Pure-local format converters for Chinese financial RMB uppercase amounts,
/// traditional Chinese lunar dates (Foundation `Calendar(identifier: .chinese)`), and Unix timestamps.
public enum FormatConverter {
    private static let digits = ["零", "壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖"]
    private static let smallUnits = ["", "拾", "佰", "仟"]
    private static let bigUnits = ["", "万", "亿"]

    private static let heavenlyStems = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
    private static let earthlyBranches = ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
    private static let lunarMonths = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
    private static let lunarDays = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十",
    ]

    /// Converts a non-negative decimal string (0 ..< 1_000_000_000_000, up to 2 decimal places)
    /// into Chinese financial RMB uppercase text. Returns `nil` for invalid or out-of-range inputs.
    public static func rmbUppercase(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }

        let rawIntPart = String(parts[0])
        let rawFracPart = parts.count == 2 ? String(parts[1]) : ""

        guard !rawIntPart.isEmpty,
              rawIntPart.allSatisfy({ $0.isASCII && $0.isNumber }),
              rawFracPart.allSatisfy({ $0.isASCII && $0.isNumber }),
              rawFracPart.count <= 2 else {
            return nil
        }

        // Strip leading zeros from integer part.
        let intDigitsStr = String(rawIntPart.drop(while: { $0 == "0" }))
        guard intDigitsStr.count <= 12 else { return nil } // Up to 999,999,999,999.99

        let jiao: Int = rawFracPart.count >= 1 ? (Int(String(rawFracPart.first!)) ?? 0) : 0
        let fen: Int = rawFracPart.count >= 2 ? (Int(String(rawFracPart.last!)) ?? 0) : 0

        if intDigitsStr.isEmpty && jiao == 0 && fen == 0 {
            return "零元整"
        }

        var result = ""
        if !intDigitsStr.isEmpty {
            let intStr = formatIntegerPart(intDigitsStr)
            result += intStr + "元"
        }

        if jiao == 0 && fen == 0 {
            result += "整"
        } else if jiao == 0 && fen > 0 {
            if !intDigitsStr.isEmpty {
                result += "零"
            }
            result += digits[fen] + "分"
        } else if jiao > 0 && fen == 0 {
            result += digits[jiao] + "角"
        } else {
            result += digits[jiao] + "角" + digits[fen] + "分"
        }

        return result
    }

    /// Formats a `Date` as a Chinese lunar calendar date string (e.g. `丙午年冬月初十`).
    public static func lunarDateString(for date: Date = Date(), timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .chinese)
        calendar.timeZone = timeZone
        let comps = calendar.dateComponents([.year, .month, .day, .isLeapMonth], from: date)

        // Sexagenary year index in Chinese calendar is 1...60 (1 = 甲子).
        let cycleYear = max(1, comps.year ?? 1) - 1
        let stem = heavenlyStems[cycleYear % 10]
        let branch = earthlyBranches[cycleYear % 12]

        let monthIndex = max(0, min((comps.month ?? 1) - 1, lunarMonths.count - 1))
        let dayIndex = max(0, min((comps.day ?? 1) - 1, lunarDays.count - 1))
        let leapPrefix = (comps.isLeapMonth == true) ? "闰" : ""

        return "\(stem)\(branch)年\(leapPrefix)\(lunarMonths[monthIndex])\(lunarDays[dayIndex])"
    }

    /// Returns the integer Unix epoch timestamp in seconds.
    public static func unixTimestampString(for date: Date = Date()) -> String {
        String(Int64(date.timeIntervalSince1970))
    }

    // MARK: - Private

    private static func formatIntegerPart(_ intDigitsStr: String) -> String {
        let chars = Array(intDigitsStr)
        let totalLen = chars.count
        let groupCount = (totalLen + 3) / 4
        var output = ""
        var needZeroBetweenGroups = false

        for g in 0..<groupCount {
            let groupIndexFromRight = groupCount - 1 - g
            let end = totalLen - groupIndexFromRight * 4
            let start = max(0, end - 4)
            let groupSlice = Array(chars[start..<end])
            let groupValue = Int(String(groupSlice)) ?? 0

            if groupValue == 0 {
                if !output.isEmpty {
                    needZeroBetweenGroups = true
                }
                continue
            }

            if !output.isEmpty && (needZeroBetweenGroups || groupValue < 1000) {
                output += "零"
            }
            needZeroBetweenGroups = false
            output += formatFourDigitGroup(groupSlice)
            output += bigUnits[groupIndexFromRight]
        }

        return output
    }

    private static func formatFourDigitGroup(_ chars: [Character]) -> String {
        var groupOut = ""
        var pendingZero = false
        let count = chars.count

        for i in 0..<count {
            let digit = Int(String(chars[i])) ?? 0
            let unitIndex = count - 1 - i
            if digit == 0 {
                if !groupOut.isEmpty {
                    pendingZero = true
                }
            } else {
                if pendingZero {
                    groupOut += "零"
                    pendingZero = false
                }
                groupOut += digits[digit] + smallUnits[unitIndex]
            }
        }
        return groupOut
    }
}
