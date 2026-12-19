import Foundation
import InputEngine
import KeyboardCore
import Testing
@testable import FreeKey

@Suite("FreeKey v1.5 App & LiveTestSession Integration Tests")
@MainActor
struct V15AppAndExtensionTests {
    @Test("LiveTestSession auto-spacing inserts space between CJK and ASCII and respects backspace suppression")
    func testLiveTestSessionAutoSpacingAndBackspaceSuppression() {
        let session = LiveTestSession()
        session.isChineseActive = false
        session.autoSpaceBetweenCJKAndASCII = true

        session.handleKeyAction(.insertText("你好"), onSwitchLayer: { _ in }, onDismiss: {})
        session.handleKeyAction(.insertText("Swift"), onSwitchLayer: { _ in }, onDismiss: {})
        #expect(session.text == "你好 Swift")

        // Delete the inserted space manually -> next insertion must not re-insert space.
        session.moveCursor(delta: -5) // right after "你好 "
        session.handleKeyAction(.backspace, onSwitchLayer: { _ in }, onDismiss: {})
        #expect(session.text == "你好Swift")

        // Also verify direct backspace-then-type at end of buffer suppresses auto-space.
        session.clearText()
        session.handleKeyAction(.insertText("测试 "), onSwitchLayer: { _ in }, onDismiss: {})
        session.handleKeyAction(.backspace, onSwitchLayer: { _ in }, onDismiss: {})
        session.handleKeyAction(.insertText("iOS"), onSwitchLayer: { _ in }, onDismiss: {})
        #expect(session.text == "测试iOS")
    }

    @Test("LiveTestSession toggles traditional Chinese and cycles Unicode font styles")
    func testLiveTestSessionTogglesScriptAndUnicodeStyle() {
        let session = LiveTestSession()
        session.isChineseActive = false
        #expect(session.isTraditionalChinese == false)
        #expect(session.unicodeFontStyle == .normal)

        session.handleKeyAction(.toggleTraditionalChinese, onSwitchLayer: { _ in }, onDismiss: {})
        #expect(session.isTraditionalChinese == true)

        session.handleKeyAction(.cycleUnicodeFontStyle, onSwitchLayer: { _ in }, onDismiss: {})
        #expect(session.unicodeFontStyle == .mathBold)

        session.handleKeyAction(.insertText("Hi"), onSwitchLayer: { _ in }, onDismiss: {})
        #expect(session.text == UnicodeStyleTransformer.transform("Hi", style: .mathBold, isAsciiContext: false))
    }

    @Test("CanvasConfig v1.5 fields preserve backward compatibility and persist through PresetShareCodec")
    func testCanvasConfigV15Persistence() throws {
        var preset = StarterTemplates.standard26Key()
        preset.canvas.autoSpaceBetweenCJKAndASCII = true
        preset.canvas.traditionalChineseEnabled = true
        preset.canvas.unicodeFontStyle = .monospace
        preset.canvas.fuzzyPinyin = FuzzyPinyinConfig(zZh: true, nL: true, anAng: true)

        let data = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: data)
        #expect(decoded.canvas.autoSpaceBetweenCJKAndASCII == true)
        #expect(decoded.canvas.traditionalChineseEnabled == true)
        #expect(decoded.canvas.unicodeFontStyle == .monospace)
        #expect(decoded.canvas.fuzzyPinyin == FuzzyPinyinConfig(zZh: true, nL: true, anAng: true))

        let share = try PresetShareCodec.encodeToString(preset)
        let restored = try PresetShareCodec.decodeFromString(share)
        #expect(restored.canvas.autoSpaceBetweenCJKAndASCII == true)
        #expect(restored.canvas.traditionalChineseEnabled == true)
        #expect(restored.canvas.unicodeFontStyle == .monospace)
        #expect(restored.canvas.fuzzyPinyin == FuzzyPinyinConfig(zZh: true, nL: true, anAng: true))
    }
}
