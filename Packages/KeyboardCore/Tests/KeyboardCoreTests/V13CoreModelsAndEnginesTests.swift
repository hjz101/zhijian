import Foundation
import Testing
@testable import KeyboardCore

@Test func testLegacyV12JSONDecodesWithV13Defaults() throws {
    let preset = StarterTemplates.standard26Key()
    let data = try JSONEncoder().encode(preset)
    var root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])

    if var canvas = root["canvas"] as? [String: Any] {
        canvas.removeValue(forKey: "touchHeatmapEnabled")
        root["canvas"] = canvas
    }
    if var skin = root["skin"] as? [String: Any] {
        for paletteKey in ["light", "dark"] {
            if var palette = skin[paletteKey] as? [String: Any] {
                for field in [
                    "keySurfaceMaterial", "backdropGlassEnabled", "fontFamily",
                    "pressAnimation", "englishAccentColor", "layerAccentColors"
                ] {
                    palette.removeValue(forKey: field)
                }
                for styleKey in ["keyStyle", "specialKeyStyle"] {
                    if var style = palette[styleKey] as? [String: Any] {
                        style.removeValue(forKey: "keyShape")
                        style.removeValue(forKey: "textureAssetName")
                        palette[styleKey] = style
                    }
                }
                skin[paletteKey] = palette
            }
        }
        root["skin"] = skin
    }

    let legacyData = try JSONSerialization.data(withJSONObject: root)
    let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: legacyData)

    #expect(decoded.schemaVersion == 1)
    #expect(decoded.canvas.touchHeatmapEnabled == false)
    #expect(decoded.skin.light.keySurfaceMaterial == .solid)
    #expect(decoded.skin.light.backdropGlassEnabled == false)
    #expect(decoded.skin.light.fontFamily == .system)
    #expect(decoded.skin.light.pressAnimation == .none)
    #expect(decoded.skin.light.keyStyle.keyShape == .roundedRect)
    #expect(decoded.skin.light.keyStyle.textureAssetName == nil)
    #expect(decoded.skin.light.englishAccentColor == nil)
    #expect(decoded.skin.light.layerAccentColors == nil)
    let firstKey = try #require(decoded.layers[.main]?.keys.first)
    #expect(firstKey.swipeLeftAction == nil)
    #expect(firstKey.swipeRightAction == nil)
    #expect(firstKey.longPressCandidates == nil)
    #expect(firstKey.symbolName == nil)
}

@Test func testSanitizeStripsUnsafeTexturePathAndClampsCandidates() {
    let rawOverride = KeyStyleOverride(
        keyShape: .circle,
        textureAssetName: "../secret.png"
    )
    #expect(rawOverride.sanitized().textureAssetName == nil)
    #expect(rawOverride.sanitized().keyShape == .circle)

    let safeOverride = KeyStyleOverride(textureAssetName: "keycap_wood.png")
    #expect(safeOverride.sanitized().textureAssetName == "keycap_wood.png")

    let candidates = (1...15).map { "  c\($0)  " } + ["   ", ""]
    let longSymbol = String(repeating: "a", count: 90)
    let key = CanvasKeySpec(
        frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.1, height: 0.2),
        label: "A",
        swipeLeftLabel: "!",
        swipeRightLabel: "?",
        primaryAction: .character("a"),
        swipeLeftAction: .insertText("!"),
        swipeRightAction: .insertText("?"),
        longPressCandidates: candidates,
        symbolName: "  \(longSymbol)  ",
        styleOverride: rawOverride
    )
    let clean = key.sanitized()
    #expect(clean.longPressCandidates?.count == 10)
    #expect(clean.longPressCandidates?.first == "c1")
    #expect(clean.symbolName?.count == 64)
    #expect(clean.styleOverride?.textureAssetName == nil)

    let emptyCandKey = CanvasKeySpec(
        frame: NormalizedRect(x: 0.1, y: 0.1, width: 0.1, height: 0.2),
        label: "B",
        primaryAction: .character("b"),
        longPressCandidates: ["   ", ""],
        symbolName: "   "
    ).sanitized()
    #expect(emptyCandKey.longPressCandidates == nil)
    #expect(emptyCandKey.symbolName == nil)
}

@Test func testBatchAlignmentAllSixModesAndDistribution() {
    let k1 = CanvasKeySpec(frame: NormalizedRect(x: 0.05, y: 0.10, width: 0.10, height: 0.15), label: "1", primaryAction: .character("1"))
    let k2 = CanvasKeySpec(frame: NormalizedRect(x: 0.30, y: 0.40, width: 0.20, height: 0.25), label: "2", primaryAction: .character("2"))
    let k3 = CanvasKeySpec(frame: NormalizedRect(x: 0.70, y: 0.65, width: 0.15, height: 0.20), label: "3", primaryAction: .character("3"))
    let keys = [k1, k2, k3]
    let ids: Set<UUID> = [k1.id, k2.id, k3.id]

    let leftAligned = CanvasBatchLayoutEngine.align(keys, selectedIDs: ids, alignment: .left)
    #expect(leftAligned.allSatisfy { abs($0.frame.x - 0.05) < 1e-9 })

    let rightAligned = CanvasBatchLayoutEngine.align(keys, selectedIDs: ids, alignment: .right)
    #expect(rightAligned.allSatisfy { abs(($0.frame.x + $0.frame.width) - 0.85) < 1e-9 })

    let centerXAligned = CanvasBatchLayoutEngine.align(keys, selectedIDs: ids, alignment: .centerX)
    #expect(centerXAligned.allSatisfy { abs(($0.frame.x + $0.frame.width * 0.5) - 0.45) < 1e-9 })

    let topAligned = CanvasBatchLayoutEngine.align(keys, selectedIDs: ids, alignment: .top)
    #expect(topAligned.allSatisfy { abs($0.frame.y - 0.10) < 1e-9 })

    let bottomAligned = CanvasBatchLayoutEngine.align(keys, selectedIDs: ids, alignment: .bottom)
    #expect(bottomAligned.allSatisfy { abs(($0.frame.y + $0.frame.height) - 0.85) < 1e-9 })

    let centerYAligned = CanvasBatchLayoutEngine.align(keys, selectedIDs: ids, alignment: .centerY)
    #expect(centerYAligned.allSatisfy { abs(($0.frame.y + $0.frame.height * 0.5) - 0.475) < 1e-9 })

    let hDist = CanvasBatchLayoutEngine.distribute(keys, selectedIDs: ids, mode: .horizontal)
    #expect(abs(hDist[0].frame.x - 0.05) < 1e-9)
    #expect(abs(hDist[2].frame.x - 0.70) < 1e-9)
    let gap1 = hDist[1].frame.x - (hDist[0].frame.x + hDist[0].frame.width)
    let gap2 = hDist[2].frame.x - (hDist[1].frame.x + hDist[1].frame.width)
    #expect(abs(gap1 - gap2) < 1e-9)

    let vDist = CanvasBatchLayoutEngine.distribute(keys, selectedIDs: ids, mode: .vertical)
    let vGap1 = vDist[1].frame.y - (vDist[0].frame.y + vDist[0].frame.height)
    let vGap2 = vDist[2].frame.y - (vDist[1].frame.y + vDist[1].frame.height)
    #expect(abs(vGap1 - vGap2) < 1e-9)

    let eqW = CanvasBatchLayoutEngine.distribute(keys, selectedIDs: ids, mode: .equalWidth)
    #expect(eqW.allSatisfy { abs($0.frame.width - 0.15) < 1e-9 })

    let eqH = CanvasBatchLayoutEngine.distribute(keys, selectedIDs: ids, mode: .equalHeight)
    #expect(eqH.allSatisfy { abs($0.frame.height - 0.20) < 1e-9 })
}

@Test func testTrackpadLineNavigatorNewlineColumnAndWrappedFallback() {
    #expect(TrackpadLineNavigator.characterOffset(direction: .up, beforeCursor: "hello\nwor", afterCursor: "ld\n12345") == -6)
    #expect(TrackpadLineNavigator.characterOffset(direction: .down, beforeCursor: "hello\nwor", afterCursor: "ld\n12345") == 6)

    // Short target line clamps to end of target line.
    #expect(TrackpadLineNavigator.characterOffset(direction: .up, beforeCursor: "ab\n12345", afterCursor: "") == -6)

    // Wrapped single-line fallback for CJK (~24 chars) vs ASCII (48 chars).
    let cjk60 = String(repeating: "中", count: 60)
    #expect(TrackpadLineNavigator.characterOffset(direction: .up, beforeCursor: cjk60, afterCursor: "") == -24)
    let ascii60 = String(repeating: "a", count: 60)
    #expect(TrackpadLineNavigator.characterOffset(direction: .up, beforeCursor: ascii60, afterCursor: "") == -48)

    // Document boundaries return 0.
    #expect(TrackpadLineNavigator.characterOffset(direction: .up, beforeCursor: "", afterCursor: "abc") == 0)
    #expect(TrackpadLineNavigator.characterOffset(direction: .down, beforeCursor: "abc", afterCursor: "") == 0)

    // Multi-scalar emoji grapheme safety.
    let emojiLine = "👨‍👩‍👧‍👦a\n👨‍👩‍👧‍👦b"
    let delta = TrackpadLineNavigator.characterOffset(direction: .up, beforeCursor: emojiLine, afterCursor: "")
    #expect(delta == -3)
}

@Test func testTouchHeatmapStoreAtomicMergeClampingAndReset() throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("freekey-heatmap-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = TouchHeatmapStore(rootDirectory: dir)
    let presetId = UUID()
    let keyId = UUID()

    let afterFirst = try store.recordBatch(presetId: presetId, samples: [
        (keyId: keyId, layerId: .main, dx: Double.nan, dy: 0.1),
        (keyId: keyId, layerId: .main, dx: Double.infinity, dy: 0.1),
        (keyId: keyId, layerId: .main, dx: 2.0, dy: -2.0), // clamped to (0.75, -0.75)
        (keyId: keyId, layerId: .main, dx: 0.25, dy: 0.25),
    ])
    #expect(afterFirst.stats.count == 1)
    #expect(afterFirst.stats[0].sampleCount == 2)
    #expect(abs(afterFirst.stats[0].meanDxNormalized - 0.5) < 1e-9)
    #expect(abs(afterFirst.stats[0].meanDyNormalized - (-0.25)) < 1e-9)

    let afterSecond = try store.recordBatch(presetId: presetId, samples: [
        (keyId: keyId, layerId: .main, dx: 0.5, dy: 0.5),
    ])
    #expect(afterSecond.stats[0].sampleCount == 3)
    #expect(abs(afterSecond.stats[0].meanDxNormalized - 0.5) < 1e-9)
    #expect(abs(afterSecond.stats[0].meanDyNormalized - 0.0) < 1e-9)

    try store.reset(presetId: presetId)
    #expect(store.load(presetId: presetId).stats.isEmpty)
}

@Test func testErgonomicOptimizerThresholdsCapAndOverlapGuard() {
    let lowSampleKey = CanvasKeySpec(frame: NormalizedRect(x: 0.05, y: 0.1, width: 0.10, height: 0.2), label: "L", primaryAction: .character("l"))
    let biasedKey = CanvasKeySpec(frame: NormalizedRect(x: 0.25, y: 0.1, width: 0.10, height: 0.2), label: "B", primaryAction: .character("b"))
    let crowdedKey = CanvasKeySpec(frame: NormalizedRect(x: 0.60, y: 0.1, width: 0.10, height: 0.2), label: "C", primaryAction: .character("c"))
    let neighborKey = CanvasKeySpec(frame: NormalizedRect(x: 0.70, y: 0.1, width: 0.10, height: 0.2), label: "N", primaryAction: .character("n"))

    let heatmap = PresetTouchHeatmap(presetId: UUID(), stats: [
        KeyTouchOffsetStat(keyId: lowSampleKey.id, layerId: .main, sampleCount: 4, meanDxNormalized: 0.5, meanDyNormalized: 0),
        KeyTouchOffsetStat(keyId: biasedKey.id, layerId: .main, sampleCount: 12, meanDxNormalized: 0.5, meanDyNormalized: 0),
        KeyTouchOffsetStat(keyId: crowdedKey.id, layerId: .main, sampleCount: 12, meanDxNormalized: 0.5, meanDyNormalized: 0),
    ])

    let (optimized, adjustedCount) = ErgonomicLayoutOptimizer.optimize(
        keys: [lowSampleKey, biasedKey, crowdedKey, neighborKey],
        layerId: .main,
        heatmap: heatmap
    )

    // lowSampleKey (< 5 samples) unchanged
    #expect(abs(optimized[0].frame.x - lowSampleKey.frame.x) < 1e-9)
    // biasedKey shifted right, capped <= 0.025
    let shiftX = optimized[1].frame.x - biasedKey.frame.x
    #expect(shiftX > 0 && shiftX <= ErgonomicLayoutOptimizer.maxNormalizedShift + 1e-9)
    // crowdedKey touching neighborKey at 0.70 cannot shift right without overlapping, so must not overlap neighborKey
    #expect(optimized[2].frame.x + optimized[2].frame.width <= neighborKey.frame.x + 1e-9)
    #expect(adjustedCount == 1)
}

@Test func testErgonomicOptimizerRejectsSwapIntoNewOverlapAndSanitizesCorruptHeatmap() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("fk-hm-corrupt-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let keyA = CanvasKeySpec(frame: NormalizedRect(x: 0.10, y: 0.1, width: 0.10, height: 0.2), label: "A", primaryAction: .character("a"))
    let keyB = CanvasKeySpec(frame: NormalizedRect(x: 0.195, y: 0.1, width: 0.10, height: 0.2), label: "B", primaryAction: .character("b"))
    let keyC = CanvasKeySpec(frame: NormalizedRect(x: 0.295, y: 0.1, width: 0.10, height: 0.2), label: "C", primaryAction: .character("c"))

    // keyB overlaps keyA by 0.005 on the left, and touches keyC on the right; shifting right would clear keyA but overlap keyC.
    let duplicateStatsHeatmap = PresetTouchHeatmap(presetId: UUID(), stats: [
        KeyTouchOffsetStat(keyId: keyB.id, layerId: .main, sampleCount: 10, meanDxNormalized: 0.5, meanDyNormalized: 0),
        KeyTouchOffsetStat(keyId: keyB.id, layerId: .main, sampleCount: 10, meanDxNormalized: 0.5, meanDyNormalized: 0),
    ])
    let (optimized, adjusted) = ErgonomicLayoutOptimizer.optimize(
        keys: [keyA, keyB, keyC],
        layerId: .main,
        heatmap: duplicateStatsHeatmap
    )
    #expect(adjusted == 0)
    #expect(abs(optimized[1].frame.x - keyB.frame.x) < 1e-9)

    // Corrupt heatmap JSON with sampleCount == -1 and duplicate entries must sanitize without NaN or crash.
    let presetId = UUID()
    let store = TouchHeatmapStore(rootDirectory: tempDir)
    try FileManager.default.createDirectory(at: store.heatmapDirectory, withIntermediateDirectories: true)
    let corruptPayload = PresetTouchHeatmap(presetId: presetId, stats: [
        KeyTouchOffsetStat(keyId: keyA.id, layerId: .main, sampleCount: -1, meanDxNormalized: 0.2, meanDyNormalized: 0.2),
        KeyTouchOffsetStat(keyId: keyB.id, layerId: .main, sampleCount: 3, meanDxNormalized: 0.1, meanDyNormalized: 0.1),
        KeyTouchOffsetStat(keyId: keyB.id, layerId: .main, sampleCount: 9, meanDxNormalized: 0.2, meanDyNormalized: 0.2),
    ])
    try JSONEncoder().encode(corruptPayload).write(to: store.fileURL(for: presetId), options: .atomic)

    let loaded = store.load(presetId: presetId)
    #expect(loaded.stats.count == 1)
    #expect(loaded.stats[0].keyId == keyB.id)
    #expect(loaded.stats[0].sampleCount == 3)
}
