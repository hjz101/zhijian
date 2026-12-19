import Foundation
import KeyboardCore
import Testing

@Test func testFuzzyPinyinRulesPatchYAMLAndAlternativeInputs() {
    var config = FuzzyPinyinConfig()
    #expect(!config.hasAnyEnabled)
    #expect(config.rimeAlgebraRules().isEmpty)
    #expect(config.customPatchYAML().isEmpty)
    #expect(config.alternativePinyinInputs(for: "lihao").isEmpty)

    config.nL = true
    config.anAng = true
    #expect(config.hasAnyEnabled)
    let yaml = config.customPatchYAML()
    #expect(yaml.contains("speller/algebra/+:"))
    #expect(yaml.contains("derive/^n([a-z])/l$1/"))
    #expect(yaml.contains("derive/^l([a-z])/n$1/"))
    #expect(yaml.contains("derive/([a-z])an$/$1ang/"))

    let variants = config.alternativePinyinInputs(for: "lihao")
    #expect(variants.contains("nihao"))

    let finalVariants = config.alternativePinyinInputs(for: "fangan")
    #expect(finalVariants.contains("fangang"))
}

@Test func testAutoSpacingFormatterHandlesCJKASCIIAndExemptions() {
    // CJK -> ASCII and ASCII -> CJK
    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "使用",
        inserting: "FreeKey",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == " FreeKey")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "FreeKey",
        inserting: "输入法",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == " 输入法")

    // Digit <-> CJK
    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "第",
        inserting: "26",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == " 26")

    // Exemptions: disabled, isAsciiContext (URL/email/password), post-backspace suppression, punctuation, existing space
    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "使用",
        inserting: "FreeKey",
        enabled: false,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == "FreeKey")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "使用",
        inserting: "FreeKey",
        enabled: true,
        isAsciiContext: true,
        suppressedAfterBackspace: false
    ) == "FreeKey")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "使用",
        inserting: "FreeKey",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: true
    ) == "FreeKey")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "使用，",
        inserting: "FreeKey",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == "FreeKey")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "使用 ",
        inserting: "FreeKey",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == "FreeKey")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "使用",
        inserting: "。",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == "。")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "Hello",
        inserting: "World",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == "World")

    #expect(AutoSpacingFormatter.formatInsertion(
        beforeContext: "中文",
        inserting: "输入",
        enabled: true,
        isAsciiContext: false,
        suppressedAfterBackspace: false
    ) == "输入")
}

@Test func testFormatConverterRMBUppercaseLunarAndTemplates() {
    #expect(FormatConverter.rmbUppercase(from: "0") == "零元整")
    #expect(FormatConverter.rmbUppercase(from: "0.00") == "零元整")
    #expect(FormatConverter.rmbUppercase(from: "123.45") == "壹佰贰拾叁元肆角伍分")
    #expect(FormatConverter.rmbUppercase(from: "1234.56") == "壹仟贰佰叁拾肆元伍角陆分")
    #expect(FormatConverter.rmbUppercase(from: "10005.08") == "壹万零伍元零捌分")
    #expect(FormatConverter.rmbUppercase(from: "100000000") == "壹亿元整")
    #expect(FormatConverter.rmbUppercase(from: "999999999999.99") == "玖仟玖佰玖拾玖亿玖仟玖佰玖拾玖万玖仟玖佰玖拾玖元玖角玖分")
    #expect(FormatConverter.rmbUppercase(from: "0.5") == "伍角")
    #expect(FormatConverter.rmbUppercase(from: "0.05") == "伍分")

    // Invalid / out-of-range inputs return nil safely
    #expect(FormatConverter.rmbUppercase(from: "") == nil)
    #expect(FormatConverter.rmbUppercase(from: "-12") == nil)
    #expect(FormatConverter.rmbUppercase(from: "12.345") == nil)
    #expect(FormatConverter.rmbUppercase(from: "1000000000000") == nil)
    #expect(FormatConverter.rmbUppercase(from: "abc") == nil)

    // Lunar date & timestamp via TemplateExpander
    let fixedDate = Date(timeIntervalSince1970: 1_797_648_000) // 2026-12-19 02:40:00 UTC
    let lunar = FormatConverter.lunarDateString(for: fixedDate, timeZone: TimeZone(secondsFromGMT: 8 * 3600)!)
    #expect(lunar.contains("年"))
    #expect(lunar.contains("月"))

    let expanded = TemplateExpander.expand(
        "农历:{{lunar}} TS:{{timestamp}}",
        now: fixedDate,
        timeZone: TimeZone(secondsFromGMT: 8 * 3600)!
    )
    #expect(expanded.text == "农历:\(lunar) TS:1797648000")
    #expect(!expanded.missingClipboard)
}

@Test func testChineseScriptConverterBidirectionalAndPhrases() {
    #expect(ChineseScriptConverter.toTraditional("中国") == "中國")
    #expect(ChineseScriptConverter.toTraditional("键盘输入法设置") == "鍵盤輸入法設置")
    #expect(ChineseScriptConverter.toTraditional("头发发现") == "頭髮發現")
    #expect(ChineseScriptConverter.toSimplified("中國") == "中国")
    #expect(ChineseScriptConverter.toSimplified("鍵盤輸入法設置") == "键盘输入法设置")
}

@Test func testUnicodeStyleTransformerAllStylesAndAsciiContextSafety() {
    #expect(UnicodeStyleTransformer.transform("FreeKey123", style: .normal, isAsciiContext: false) == "FreeKey123")
    #expect(UnicodeStyleTransformer.transform("FreeKey", style: .mathBold, isAsciiContext: false) == "𝐅𝐫𝐞𝐞𝐊𝐞𝐲")
    #expect(UnicodeStyleTransformer.transform("FreeKey", style: .doubleStruck, isAsciiContext: false) == "𝔽𝕣𝕖𝕖𝕂𝕖𝕪")
    #expect(UnicodeStyleTransformer.transform("FreeKey", style: .monospace, isAsciiContext: false) == "𝙵𝚛𝚎𝚎𝙺𝚎𝚢")
    #expect(UnicodeStyleTransformer.transform("FreeKey", style: .script, isAsciiContext: false) == "ℱ𝓇ℯℯ𝒦ℯ𝓎")
    #expect(UnicodeStyleTransformer.transform("FreeKey", style: .circled, isAsciiContext: false) == "ⒻⓡⓔⓔⓀⓔⓨ")

    // Must never transform inside ASCII-only contexts (passwords, URLs, emails).
    for style in UnicodeFontStyle.allCases {
        #expect(UnicodeStyleTransformer.transform("SecretPass123!", style: style, isAsciiContext: true) == "SecretPass123!")
    }
}

@Test func testV14CanvasConfigDecodesWithV15Defaults() throws {
    let legacyJSON = """
    {
      "portraitHeight": 228,
      "landscapeHeight": 168,
      "topBarHeight": 56,
      "snapGapRadius": 12,
      "toolbarItems": []
    }
    """
    let decoded = try JSONDecoder().decode(CanvasConfig.self, from: Data(legacyJSON.utf8))
    #expect(!decoded.fuzzyPinyin.hasAnyEnabled)
    #expect(decoded.autoSpaceBetweenCJKAndASCII == false)
    #expect(decoded.traditionalChineseEnabled == false)
    #expect(decoded.unicodeFontStyle == .normal)
}
