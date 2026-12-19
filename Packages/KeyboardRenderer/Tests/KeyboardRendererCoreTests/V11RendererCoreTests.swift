import CoreGraphics
import Foundation
import Testing
import KeyboardCore
@testable import KeyboardRendererCore

@Test func effectiveKeyMapperReplacesGlobeAcrossMainSymbolsNumbersWhenRedundant() {
    let globeID = UUID()
    let otherID = UUID()
    let globeFrame = NormalizedRect(x: 0.14, y: 0.76, width: 0.12, height: 0.22)
    let globeKey = CanvasKeySpec(
        id: globeID,
        frame: globeFrame,
        label: "🌐",
        primaryAction: .nextKeyboard
    )
    let letterKey = CanvasKeySpec(
        id: otherID,
        frame: NormalizedRect(x: 0.01, y: 0.01, width: 0.09, height: 0.22),
        label: "a",
        primaryAction: .character("a")
    )
    let keys = [letterKey, globeKey]

    // 1. Main layer (Chinese active): globe -> Chinese comma "，" + swipe-up "。"
    let mainZh = EffectiveKeyMapper.effectiveKeys(
        for: keys,
        layer: .main,
        needsInputModeSwitchKey: false,
        autoHideRedundantGlobe: true,
        isChineseActive: true
    )
    #expect(mainZh.count == 2)
    #expect(mainZh[0] == letterKey)
    #expect(mainZh[1].id == globeID)
    #expect(mainZh[1].frame == globeFrame)
    #expect(mainZh[1].label == "，")
    #expect(mainZh[1].primaryAction == .character(","))
    #expect(mainZh[1].swipeUpLabel == "。")
    #expect(mainZh[1].swipeUpAction == .character("."))

    // 2. Main layer (English active): globe -> English comma "," + swipe-up "."
    let mainEn = EffectiveKeyMapper.effectiveKeys(
        for: keys,
        layer: .main,
        needsInputModeSwitchKey: false,
        autoHideRedundantGlobe: true,
        isChineseActive: false
    )
    #expect(mainEn[1].id == globeID)
    #expect(mainEn[1].label == ",")
    #expect(mainEn[1].primaryAction == .character(","))
    #expect(mainEn[1].swipeUpLabel == ".")
    #expect(mainEn[1].swipeUpAction == .character("."))

    // 3. Symbols layer: Chinese -> "、", English -> "/"
    let symZh = EffectiveKeyMapper.effectiveKeys(
        for: keys,
        layer: .symbols,
        needsInputModeSwitchKey: false,
        autoHideRedundantGlobe: true,
        isChineseActive: true
    )
    #expect(symZh[1].id == globeID)
    #expect(symZh[1].label == "、")
    #expect(symZh[1].primaryAction == .insertText("、"))

    let symEn = EffectiveKeyMapper.effectiveKeys(
        for: keys,
        layer: .symbols,
        needsInputModeSwitchKey: false,
        autoHideRedundantGlobe: true,
        isChineseActive: false
    )
    #expect(symEn[1].label == "/")
    #expect(symEn[1].primaryAction == .insertText("/"))

    // 4. Numbers layer: globe -> "00"
    let num = EffectiveKeyMapper.effectiveKeys(
        for: keys,
        layer: .numbers,
        needsInputModeSwitchKey: false,
        autoHideRedundantGlobe: true,
        isChineseActive: true
    )
    #expect(num[1].id == globeID)
    #expect(num[1].frame == globeFrame)
    #expect(num[1].label == "00")
    #expect(num[1].primaryAction == .insertText("00"))

    // 5. When needsInputModeSwitchKey == true or autoHideRedundantGlobe == false: preserve globe unchanged.
    let needGlobe = EffectiveKeyMapper.effectiveKeys(
        for: keys,
        layer: .main,
        needsInputModeSwitchKey: true,
        autoHideRedundantGlobe: true,
        isChineseActive: true
    )
    #expect(needGlobe[1] == globeKey)

    let optOut = EffectiveKeyMapper.effectiveKeys(
        for: keys,
        layer: .main,
        needsInputModeSwitchKey: false,
        autoHideRedundantGlobe: false,
        isChineseActive: true
    )
    #expect(optOut[1] == globeKey)
}

@Test func oneHandedCalculatorShrinksTo82PercentInPortraitAndRestoresFullWidthInLandscape() {
    let portraitBounds = CGRect(x: 0, y: 0, width: 393, height: 284)
    let topBarHeight: CGFloat = 56
    let expectedKeyWidth = floor(393.0 * 0.82)
    let expectedRailWidth = 393.0 - expectedKeyWidth

    // Right-handed portrait: key area hugs right, side rail on left.
    let rightLayout = OneHandedLayoutCalculator.layout(
        bounds: portraitBounds,
        topBarHeight: topBarHeight,
        requestedMode: .right
    )
    #expect(rightLayout.effectiveMode == .right)
    #expect(rightLayout.keyAreaFrame == CGRect(x: expectedRailWidth, y: topBarHeight, width: expectedKeyWidth, height: 228))
    #expect(rightLayout.sideRailFrame == CGRect(x: 0, y: topBarHeight, width: expectedRailWidth, height: 228))

    // Left-handed portrait: key area hugs left, side rail on right.
    let leftLayout = OneHandedLayoutCalculator.layout(
        bounds: portraitBounds,
        topBarHeight: topBarHeight,
        requestedMode: .left
    )
    #expect(leftLayout.effectiveMode == .left)
    #expect(leftLayout.keyAreaFrame == CGRect(x: 0, y: topBarHeight, width: expectedKeyWidth, height: 228))
    #expect(leftLayout.sideRailFrame == CGRect(x: expectedKeyWidth, y: topBarHeight, width: expectedRailWidth, height: 228))

    // Off mode: full width, no side rail.
    let offLayout = OneHandedLayoutCalculator.layout(
        bounds: portraitBounds,
        topBarHeight: topBarHeight,
        requestedMode: .off
    )
    #expect(offLayout.effectiveMode == .off)
    #expect(offLayout.keyAreaFrame == CGRect(x: 0, y: topBarHeight, width: 393, height: 228))
    #expect(offLayout.sideRailFrame == nil)

    // Landscape (width > 500): auto-off and full width even when .right requested.
    let landscapeBounds = CGRect(x: 0, y: 0, width: 852, height: 224)
    let landscapeLayout = OneHandedLayoutCalculator.layout(
        bounds: landscapeBounds,
        topBarHeight: topBarHeight,
        requestedMode: .right
    )
    #expect(landscapeLayout.effectiveMode == .off)
    #expect(landscapeLayout.sideRailFrame == nil)
    #expect(landscapeLayout.keyAreaFrame == CGRect(x: 0, y: topBarHeight, width: 852, height: 168))
}
