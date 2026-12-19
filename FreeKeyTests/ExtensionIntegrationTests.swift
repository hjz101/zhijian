import Foundation
import InputEngine
import KeyboardCore
import KeyboardRenderer
import UIKit
import XCTest

final class ExtensionIntegrationTests: XCTestCase {
    @MainActor
    func testStandard26KeyFirstFrameLayoutUnder100ms() {
        let preset = StarterTemplates.standard26Key()
        let start = CFAbsoluteTimeGetCurrent()

        let keyboardView = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: .main,
            isDarkAppearance: false,
            needsInputModeSwitchKey: true,
            renderMode: .interactive
        )
        let totalHeight = CGFloat(preset.canvas.topBarHeight + preset.canvas.portraitHeight)
        keyboardView.frame = CGRect(x: 0, y: 0, width: 393, height: totalHeight)
        keyboardView.layoutIfNeeded()

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        print("FreeCanvasKeyboardView first-frame instantiate+layout: \(String(format: "%.2f", elapsedMs)) ms")
        XCTAssertLessThan(
            elapsedMs,
            100.0,
            "Expected first-frame instantiate+layout < 100 ms, took \(elapsedMs) ms"
        )
        XCTAssertGreaterThan(keyboardView.keyAreaFrame.height, 0)
        XCTAssertEqual(keyboardView.topBarView.frame.height, CGFloat(preset.canvas.topBarHeight), accuracy: 0.5)
    }

    @MainActor
    func testFallbackGlobeAppearsOnlyWhenMainLayerLacksNextKeyboardKey() throws {
        var preset = StarterTemplates.standard26Key()
        let withGlobeView = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: .main,
            needsInputModeSwitchKey: true,
            renderMode: .interactive
        )
        withGlobeView.frame = CGRect(x: 0, y: 0, width: 393, height: 284)
        withGlobeView.layoutIfNeeded()

        let hiddenGlobe = try XCTUnwrap(
            withGlobeView.topBarView.subviews.first { $0.accessibilityLabel == "切换输入法" }
        )
        XCTAssertTrue(hiddenGlobe.isHidden, "Fallback globe must stay hidden when layer already has .nextKeyboard")

        preset.layers[.main]?.keys.removeAll { $0.primaryAction == .nextKeyboard }
        let withoutGlobeView = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: .main,
            needsInputModeSwitchKey: true,
            renderMode: .interactive
        )
        withoutGlobeView.frame = CGRect(x: 0, y: 0, width: 393, height: 284)
        withoutGlobeView.layoutIfNeeded()

        let visibleGlobe = try XCTUnwrap(
            withoutGlobeView.topBarView.subviews.first { $0.accessibilityLabel == "切换输入法" }
        )
        XCTAssertFalse(
            visibleGlobe.isHidden,
            "Fallback globe must appear when needsInputModeSwitchKey == true and layer lacks .nextKeyboard"
        )
    }

    func testBundledExtensionRimeDataLoadsAndTypesNihao() async throws {
        let plugInsURL = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let appexURL = plugInsURL.appendingPathComponent("FreeKeyExtension.appex", isDirectory: true)
        let rimeDataURL = appexURL.appendingPathComponent("RimeData", isDirectory: true)
        let fm = FileManager.default

        XCTAssertTrue(
            fm.fileExists(atPath: rimeDataURL.appendingPathComponent("default.yaml").path),
            "Missing default.yaml in \(rimeDataURL.path)"
        )
        XCTAssertTrue(
            fm.fileExists(atPath: rimeDataURL.appendingPathComponent("freekey_pinyin.schema.yaml").path),
            "Missing freekey_pinyin.schema.yaml in \(rimeDataURL.path)"
        )
        XCTAssertTrue(
            fm.fileExists(atPath: rimeDataURL.appendingPathComponent("freekey_pinyin.table.bin").path),
            "Missing freekey_pinyin.table.bin in \(rimeDataURL.path)"
        )
        XCTAssertTrue(
            fm.fileExists(atPath: rimeDataURL.appendingPathComponent("freekey_pinyin.prism.bin").path),
            "Missing freekey_pinyin.prism.bin in \(rimeDataURL.path)"
        )

        // Confirm single embedded RimeDynamic.framework in host app (not duplicated in appex).
        let hostFrameworkURL = Bundle.main.bundleURL.appendingPathComponent("Frameworks/RimeDynamic.framework")
        let extensionFrameworkURL = appexURL.appendingPathComponent("Frameworks/RimeDynamic.framework")
        XCTAssertTrue(fm.fileExists(atPath: hostFrameworkURL.path), "Expected host app to embed RimeDynamic.framework")
        XCTAssertFalse(
            fm.fileExists(atPath: extensionFrameworkURL.path),
            "Extension must reuse host RimeDynamic.framework via rpath instead of embedding a second copy"
        )

        let config = RimeEngineConfiguration(
            sharedDataDir: rimeDataURL,
            userDataDir: fm.temporaryDirectory.appendingPathComponent("freekey-sim-unused-\(UUID().uuidString)"),
            schemaId: "freekey_pinyin",
            isEphemeral: true
        )
        let engine = RimeInputEngine(configuration: config)
        try await engine.prepareIfNeeded()

        var output = EngineOutput()
        for ch in "nihao" {
            output = engine.processKey(.ascii(ch))
        }
        XCTAssertFalse(output.preedit.isEmpty)
        XCTAssertEqual(
            output.candidates.first?.text,
            "你好",
            "Expected '你好' as top candidate for 'nihao', got: \(output.candidates.map(\.text))"
        )
        let committed = engine.selectCandidate(at: 0)
        XCTAssertEqual(committed.committedText, "你好")
        XCTAssertEqual(committed.preedit, "")
    }

    @MainActor
    func testCandidatePaginationButtonAndScrollResetBehavior() throws {
        let preset = StarterTemplates.standard26Key()
        let keyboardView = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: .main,
            renderMode: .interactive
        )
        keyboardView.frame = CGRect(x: 0, y: 0, width: 320, height: 284)
        keyboardView.layoutIfNeeded()

        var moreRequested = 0
        keyboardView.onRequestMoreCandidates = { moreRequested += 1 }

        let page0 = (0..<9).map { CandidateItem(index: $0, text: "候选\($0)") }
        keyboardView.updateComposition(preedit: "shi", candidates: page0, isChineseActive: true, hasMoreCandidates: true)
        keyboardView.layoutIfNeeded()

        let moreButton = try XCTUnwrap(
            keyboardView.topBarView.subviews.compactMap { $0 as? UIButton }.first { $0.accessibilityLabel == "更多候选词" }
        )
        XCTAssertFalse(moreButton.isHidden)
        moreButton.sendActions(for: .touchUpInside)
        XCTAssertEqual(moreRequested, 1)

        let scrollView = try XCTUnwrap(
            keyboardView.topBarView.subviews.compactMap { $0 as? UIScrollView }.first
        )
        XCTAssertTrue(scrollView.topEdgeEffect.isHidden)
        XCTAssertTrue(scrollView.bottomEdgeEffect.isHidden)
        XCTAssertTrue(scrollView.leftEdgeEffect.isHidden)
        XCTAssertTrue(scrollView.rightEdgeEffect.isHidden)
        scrollView.setContentOffset(CGPoint(x: 120, y: 0), animated: false)
        XCTAssertGreaterThan(scrollView.contentOffset.x, 0)

        // Appending page 1+ for the same preedit must preserve scroll offset.
        let page0And1 = page0 + (9..<18).map { CandidateItem(index: $0, text: "候选\($0)") }
        keyboardView.updateComposition(preedit: "shi", candidates: page0And1, isChineseActive: true, hasMoreCandidates: false)
        keyboardView.layoutIfNeeded()
        XCTAssertTrue(moreButton.isHidden)
        XCTAssertGreaterThan(scrollView.contentOffset.x, 0)

        // Changing preedit must reset scroll offset back to 0.
        keyboardView.updateComposition(preedit: "ni", candidates: [CandidateItem(index: 0, text: "你")], isChineseActive: true, hasMoreCandidates: false)
        keyboardView.layoutIfNeeded()
        XCTAssertEqual(scrollView.contentOffset.x, 0, accuracy: 0.5)
    }

    func testBundledMITDictRanksDianhuaForDH() async throws {
        let plugInsURL = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let rimeDataURL = plugInsURL
            .appendingPathComponent("FreeKeyExtension.appex", isDirectory: true)
            .appendingPathComponent("RimeData", isDirectory: true)
        let fm = FileManager.default
        let config = RimeEngineConfiguration(
            sharedDataDir: rimeDataURL,
            userDataDir: fm.temporaryDirectory.appendingPathComponent("freekey-sim-dh-\(UUID().uuidString)"),
            schemaId: "freekey_pinyin",
            isEphemeral: true
        )
        let engine = RimeInputEngine(configuration: config)
        try await engine.prepareIfNeeded()

        for ch in "dh" {
            _ = engine.processKey(.ascii(ch))
        }
        let page0 = engine.fetchCandidates(page: 0, pageSize: 9).map(\.text)
        XCTAssertTrue(
            page0.contains("电话") || page0.contains("对话"),
            "Expected '电话' or '对话' on page 0 for 'dh', got: \(page0)"
        )
        engine.clearComposition()
    }

    @MainActor
    func testInteractiveRedundantGlobeSubstitutionAndOneHandedLayout() {
        let preset = StarterTemplates.standard26Key()
        let keyboardView = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: .main,
            needsInputModeSwitchKey: false,
            renderMode: .interactive
        )
        keyboardView.frame = CGRect(x: 0, y: 0, width: 393, height: 284)
        keyboardView.layoutIfNeeded()

        // Verify redundant globe was replaced on main layer (no visible 🌐 text layer in interactive mode).
        func collectVisibleTextLayerStrings(in layer: CALayer) -> [String] {
            guard !layer.isHidden else { return [] }
            var texts: [String] = []
            if let textLayer = layer as? CATextLayer, let str = textLayer.string as? String {
                texts.append(str)
            }
            for sub in layer.sublayers ?? [] {
                texts.append(contentsOf: collectVisibleTextLayerStrings(in: sub))
            }
            return texts
        }
        let canvasSublayers = keyboardView.subviews.flatMap { collectVisibleTextLayerStrings(in: $0.layer) }
        XCTAssertFalse(canvasSublayers.contains("🌐"), "Expected redundant 🌐 to be substituted when needsInputModeSwitchKey == false")
        XCTAssertTrue(canvasSublayers.contains("，"), "Expected Chinese comma replacement for redundant 🌐 on main layer")

        // Verify portrait one-handed .right shrinks key area to floor(393 * 0.82) hugging right edge.
        keyboardView.oneHandedMode = .right
        keyboardView.layoutIfNeeded()
        let expectedWidth = floor(393.0 * 0.82)
        XCTAssertEqual(keyboardView.effectiveOneHandedMode, .right)
        XCTAssertEqual(keyboardView.keyAreaFrame.width, expectedWidth, accuracy: 0.5)
        XCTAssertEqual(keyboardView.keyAreaFrame.minX, 393.0 - expectedWidth, accuracy: 0.5)
        XCTAssertFalse(keyboardView.oneHandedSideRail.isHidden)
    }

    @MainActor
    func testSnippetAndClipboardOverlaysDisableScrollEdgeEffects() {
        let preset = StarterTemplates.standard26Key()
        let keyboardView = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: .main,
            renderMode: .interactive
        )
        keyboardView.snippets = SnippetStore.starterItems
        keyboardView.clipboardEntries = [ClipboardEntry(text: "测试剪贴板内容")]
        keyboardView.frame = CGRect(x: 0, y: 0, width: 393, height: 284)
        keyboardView.layoutIfNeeded()

        keyboardView.presentSnippetOverlay()
        keyboardView.layoutIfNeeded()
        XCTAssertFalse(keyboardView.snippetOverlay.isHidden)
        XCTAssertTrue(keyboardView.clipboardOverlay.isHidden)
        XCTAssertTrue(keyboardView.presetSwitcherOverlay.isHidden)
        XCTAssertTrue(keyboardView.snippetOverlay.scrollView.topEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.snippetOverlay.scrollView.bottomEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.snippetOverlay.scrollView.leftEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.snippetOverlay.scrollView.rightEdgeEffect.isHidden)

        keyboardView.presentClipboardOverlay()
        keyboardView.layoutIfNeeded()
        XCTAssertFalse(keyboardView.clipboardOverlay.isHidden)
        XCTAssertTrue(keyboardView.snippetOverlay.isHidden)
        XCTAssertTrue(keyboardView.presetSwitcherOverlay.isHidden)
        XCTAssertEqual(
            keyboardView.clipboardOverlay.frame.minY,
            keyboardView.topBarView.frame.maxY,
            accuracy: 0.5,
            "Overlays must sit below topBarView so transient banners remain visible"
        )
        XCTAssertTrue(keyboardView.clipboardOverlay.scrollView.topEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.clipboardOverlay.scrollView.bottomEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.clipboardOverlay.scrollView.leftEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.clipboardOverlay.scrollView.rightEdgeEffect.isHidden)

        // All UIScrollViews inside topBarView (both candidate strip and scrollable toolbar) must hide scroll edge effects.
        var presetWithManyTools = StarterTemplates.standard26Key()
        presetWithManyTools.canvas.toolbarItems = ToolbarItemSpec.defaultItems.map { item in
            var copy = item
            copy.isEnabled = true
            return copy
        }
        keyboardView.preset = presetWithManyTools
        keyboardView.layoutIfNeeded()
        let topBarScrollViews = keyboardView.topBarView.subviews.compactMap { $0 as? UIScrollView }
        XCTAssertGreaterThanOrEqual(topBarScrollViews.count, 2, "Expected both toolbarScrollView and candidateScrollView")
        for sv in topBarScrollViews {
            XCTAssertTrue(sv.topEdgeEffect.isHidden)
            XCTAssertTrue(sv.bottomEdgeEffect.isHidden)
            XCTAssertTrue(sv.leftEdgeEffect.isHidden)
            XCTAssertTrue(sv.rightEdgeEffect.isHidden)
        }
    }

    func testPrivacyManifestsDeclareSystemBootTimeReason35F9() throws {
        let appManifestURL = Bundle.main.bundleURL.appendingPathComponent("PrivacyInfo.xcprivacy")
        let plugInsURL = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let extManifestURL = plugInsURL
            .appendingPathComponent("FreeKeyExtension.appex", isDirectory: true)
            .appendingPathComponent("PrivacyInfo.xcprivacy")

        for (label, url) in [("FreeKeyApp", appManifestURL), ("FreeKeyExtension", extManifestURL)] {
            let data = try Data(contentsOf: url)
            let plist = try XCTUnwrap(
                PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                "Invalid plist at \(url.path)"
            )
            let apiTypes = try XCTUnwrap(plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
            let bootEntry = apiTypes.first {
                ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategorySystemBootTime"
            }
            let reasons = bootEntry?["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []
            XCTAssertTrue(
                reasons.contains("35F9.1"),
                "Expected \(label) PrivacyInfo.xcprivacy to declare NSPrivacyAccessedAPICategorySystemBootTime reason 35F9.1"
            )
        }
    }

    func testBundledExtensionIncludesFourSharedTableSchemasAndTypesNihao() async throws {
        let plugInsURL = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let rimeDataURL = plugInsURL
            .appendingPathComponent("FreeKeyExtension.appex", isDirectory: true)
            .appendingPathComponent("RimeData", isDirectory: true)
        let fm = FileManager.default

        for file in [
            "freekey_pinyin.prism.bin",
            "freekey_xiaohe.prism.bin",
            "freekey_ziranma.prism.bin",
            "freekey_t9.prism.bin",
        ] {
            XCTAssertTrue(
                fm.fileExists(atPath: rimeDataURL.appendingPathComponent(file).path),
                "Missing compiled schema artifact: \(file)"
            )
        }

        let engine = RimeInputEngine(
            configuration: RimeEngineConfiguration(
                sharedDataDir: rimeDataURL,
                userDataDir: fm.temporaryDirectory.appendingPathComponent("freekey-sim-v12-\(UUID().uuidString)"),
                schemaId: BuiltinRimeSchema.pinyin.rawValue,
                isEphemeral: true
            )
        )
        try await engine.prepareIfNeeded()

        XCTAssertTrue(engine.selectSchema(BuiltinRimeSchema.xiaohe.rawValue))
        for ch in "nihc" { _ = engine.processKey(.ascii(ch)) }
        XCTAssertEqual(engine.fetchCandidates(page: 0, pageSize: 5).first?.text, "你好")

        XCTAssertTrue(engine.selectSchema(BuiltinRimeSchema.t9.rawValue))
        for ch in "64426" { _ = engine.processKey(.ascii(ch)) }
        XCTAssertTrue(engine.fetchCandidates(page: 0, pageSize: 9).map(\.text).contains("你好"))
        engine.clearComposition()
    }

    @MainActor
    func testEmojiOverlayDisablesScrollEdgeEffectsSitsBelowTopBarAndT9LaysOut() {
        let t9Preset = StarterTemplates.t9NineKey()
        let keyboardView = FreeCanvasKeyboardView(
            preset: t9Preset,
            activeLayer: .main,
            renderMode: .interactive
        )
        keyboardView.frame = CGRect(x: 0, y: 0, width: 393, height: CGFloat(t9Preset.canvas.topBarHeight + t9Preset.canvas.portraitHeight))
        keyboardView.layoutIfNeeded()
        XCTAssertGreaterThan(keyboardView.keyAreaFrame.height, 0)

        keyboardView.presentSnippetOverlay()
        XCTAssertFalse(keyboardView.snippetOverlay.isHidden)

        keyboardView.presentEmojiOverlay()
        keyboardView.layoutIfNeeded()
        XCTAssertFalse(keyboardView.emojiOverlay.isHidden)
        XCTAssertTrue(keyboardView.snippetOverlay.isHidden)
        XCTAssertTrue(keyboardView.clipboardOverlay.isHidden)
        XCTAssertTrue(keyboardView.presetSwitcherOverlay.isHidden)
        XCTAssertEqual(
            keyboardView.emojiOverlay.frame.minY,
            keyboardView.topBarView.frame.maxY,
            accuracy: 0.5
        )
        XCTAssertTrue(keyboardView.emojiOverlay.scrollView.topEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.emojiOverlay.scrollView.bottomEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.emojiOverlay.scrollView.leftEdgeEffect.isHidden)
        XCTAssertTrue(keyboardView.emojiOverlay.scrollView.rightEdgeEffect.isHidden)
    }
}
