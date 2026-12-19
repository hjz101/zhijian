import Foundation
import Testing
@testable import KeyboardCore

@Test func presetRoundTripPreservesFields() throws {
    let preset = StarterTemplates.standard26Key()
    let data = try JSONEncoder().encode(preset)
    let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: data)
    #expect(decoded == preset)
    #expect(decoded.schemaVersion == 1)
    #expect(decoded.inputModeId == "zh_pinyin_26")
    #expect(decoded.canvas.topBarHeight == 56)
}

@Test func sanitizedClampsOutOfRangeGeometryAndDimensions() {
    var preset = StarterTemplates.standard26Key()
    preset.canvas.portraitHeight = 999
    preset.canvas.landscapeHeight = 50
    preset.canvas.topBarHeight = 12
    preset.canvas.snapGapRadius = -5
    preset.layers[.main]?.keys[0].frame = NormalizedRect(x: 1.5, y: -0.2, width: 0.001, height: 0.01)

    let clean = preset.sanitized()
    #expect(clean.canvas.portraitHeight == 340)
    #expect(clean.canvas.landscapeHeight == 140)
    #expect(clean.canvas.topBarHeight == 48)
    #expect(clean.canvas.snapGapRadius == 0)
    let keyFrame = clean.layers[.main]!.keys[0].frame
    #expect(keyFrame.width >= 0.04)
    #expect(keyFrame.height >= 0.08)
    #expect(keyFrame.x >= 0 && keyFrame.x + keyFrame.width <= 1.0001)
    #expect(keyFrame.y >= 0 && keyFrame.y + keyFrame.height <= 1.0001)
}

@Test func starterTemplatesContainMainSymbolsNumbersLayersAndRequiredKeys() {
    #expect(StarterTemplates.all.count == 9)
    for template in StarterTemplates.all {
        #expect(template.layers[.main] != nil)
        #expect(template.layers[.symbols] != nil)
        #expect(template.layers[.numbers] != nil)
        let actions = template.layers[.main]!.keys.map(\.primaryAction)
        #expect(actions.contains(.backspace))
        #expect(actions.contains(.space))
        #expect(actions.contains(.enter))
        #expect(actions.contains(.nextKeyboard))
        #expect(actions.contains(.toggleLanguage))
        if template.inputModeId != "zh_pinyin_9" && template.inputModeId != "zh_stroke_5" {
            #expect(actions.contains(.shift))
        }
    }
}

@Test func jsonDecodingAutomaticallySanitizesOutOfBoundsPreset() throws {
    var raw = StarterTemplates.standard26Key()
    raw.canvas.portraitHeight = 100
    raw.canvas.landscapeHeight = 500
    raw.canvas.topBarHeight = 100
    raw.canvas.snapGapRadius = 99
    raw.layers[.main]?.keys[0].frame = NormalizedRect(x: -0.5, y: 2.0, width: 2.0, height: 0.02)

    let data = try JSONEncoder().encode(raw)
    let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: data)
    #expect(decoded.canvas.portraitHeight == 180)
    #expect(decoded.canvas.landscapeHeight == 220)
    #expect(decoded.canvas.topBarHeight == 72)
    #expect(decoded.canvas.snapGapRadius == 24)
    let frame = decoded.layers[.main]!.keys[0].frame
    #expect(frame.x >= 0 && frame.x + frame.width <= 1.0001)
    #expect(frame.y >= 0 && frame.y + frame.height <= 1.0001)
    #expect(frame.width >= 0.04 && frame.width <= 1.0)
    #expect(frame.height >= 0.08 && frame.height <= 1.0)
}

@Test func starterTemplatesHaveSanitizedGeometryAndTopRowNumberSwipes() {
    let ids = Set(StarterTemplates.all.map(\.id))
    #expect(ids.count == 9)

    for template in StarterTemplates.all {
        #expect(template.sanitized() == template)
        for (_, layer) in template.layers {
            let keyIDs = Set(layer.keys.map(\.id))
            #expect(keyIDs.count == layer.keys.count)
            for key in layer.keys {
                #expect(key.frame.width >= 0.04)
                #expect(key.frame.height >= 0.08)
                #expect(key.frame.x >= 0 && key.frame.x + key.frame.width <= 1.0001)
                #expect(key.frame.y >= 0 && key.frame.y + key.frame.height <= 1.0001)
            }
        }
        let mainKeys = template.layers[.main]!.keys
        switch template.inputModeId {
        case "zh_pinyin_9":
            let key2 = mainKeys.first { $0.primaryAction == .character("2") }
            #expect(key2?.swipeUpAction == .insertText("2"))
        case "zh_pinyin_14", "zh_pinyin_18":
            let qKey = mainKeys.first { $0.primaryAction == .character("q") }
            #expect(qKey?.swipeUpAction == .character("w"))
        case "zh_stroke_5":
            let hKey = mainKeys.first { $0.primaryAction == .character("h") }
            #expect(hKey?.label == "一")
        default:
            let qKey = mainKeys.first { $0.primaryAction == .character("q") }
            let pKey = mainKeys.first { $0.primaryAction == .character("p") }
            #expect(qKey?.swipeUpAction == .insertText("1"))
            #expect(pKey?.swipeUpAction == .insertText("0"))
        }
    }
}
