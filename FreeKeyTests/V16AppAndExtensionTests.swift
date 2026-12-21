import CoreGraphics
import Foundation
import InputEngine
import KeyboardCore
import KeyboardRendererCore
import Testing
@testable import FreeKeyApp

@Suite("FreeKey v1.6 App, Templates, Floating & Contacts Tests")
@MainActor
struct V16AppAndExtensionTests {
    @Test("StarterTemplates includes 9 templates including 14-key, 18-key, Wubi 86 reference, and 5-stroke")
    func testV16StarterTemplatesCatalogAndValidation() {
        let templates = StarterTemplates.all
        #expect(templates.count == 9)

        let ids = Set(templates.map(\.id))
        #expect(ids.contains(StarterTemplates.compact14Key().id))
        #expect(ids.contains(StarterTemplates.compact18Key().id))
        #expect(ids.contains(StarterTemplates.wubi86Reference().id))
        #expect(ids.contains(StarterTemplates.stroke5Key().id))

        for template in templates {
            #expect(template.sanitized() == template, "Template \(template.name) must already be sanitized")
            #expect((template.layers[.main]?.keys.isEmpty == false), "Template \(template.name) missing main layer")
            #expect((template.layers[.symbols]?.keys.isEmpty == false), "Template \(template.name) missing symbols layer")
            #expect((template.layers[.numbers]?.keys.isEmpty == false), "Template \(template.name) missing numbers layer")
        }
    }

    @Test("CanvasConfig v1.6 geometricErrorCorrectionEnabled persists via JSON and PresetShareCodec")
    func testV16GeometricErrorCorrectionPersistence() throws {
        var preset = StarterTemplates.standard26Key()
        preset.canvas.geometricErrorCorrectionEnabled = false

        let encoded = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: encoded)
        #expect(decoded.canvas.geometricErrorCorrectionEnabled == false)

        let shareCode = try PresetShareCodec.encode(preset)
        let restored = try PresetShareCodec.decode(shareCode)
        #expect(restored.canvas.geometricErrorCorrectionEnabled == false)
    }

    @Test("KeyNeighborMap returns directional adjacent letter when tap is offset toward right neighbor")
    func testKeyNeighborMapDirectionalFallback() {
        let keys = StarterTemplates.standard26Key().layers[.main]?.keys ?? []
        let map = KeyNeighborMap(keys: keys)
        let neighbors = map.directionalNeighbors(
            for: "a",
            offsetRatioX: 0.45,
            offsetRatioY: 0.0
        )
        #expect(neighbors.first == "s")
    }

    @Test("TextEditNavigator computes sentence start, sentence end, and clear current line cleanly")
    func testTextEditNavigatorBoundaries() {
        #expect(TextEditNavigator.offsetToLineOrSentenceStart(before: "第一句。第二句") == -3)
        #expect(TextEditNavigator.offsetToLineOrSentenceEnd(after: "继续输入。后面") == 5)
        #expect(TextEditNavigator.deleteCurrentLineCount(before: "上一行\n当前行内容") == 5)
    }

    @Test("FloatingLayoutCalculator clamps floating container within host bounds on width change")
    func testFloatingLayoutClampingAcrossOrientations() {
        let state = FloatingKeyboardState(
            isEnabled: true,
            widthFraction: 0.72,
            normalizedOriginX: 1.0
        )
        let portrait = FloatingLayoutCalculator.layout(
            bounds: CGRect(x: 0, y: 0, width: 393, height: 320),
            topBarHeight: 42,
            state: state
        )
        #expect(portrait.isFloatingActive == true)
        #expect(portrait.containerFrame.minX >= FloatingLayoutCalculator.edgePaddingPt - 0.1)
        #expect(portrait.containerFrame.maxX <= 393.0 - FloatingLayoutCalculator.edgePaddingPt + 0.1)
        #expect(portrait.containerFrame.width >= 393 * FloatingKeyboardState.minWidthFraction - 1)
    }

    @Test("CustomPhrasesViewModel imports Chinese contact names, skips phone/email, deduplicates, and clears cleanly")
    func testContactsImportAndOneTapRemoval() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v16-contacts-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = CustomPhraseStore(rootDirectory: tempDir)
        let viewModel = CustomPhrasesViewModel(store: store)
        let initialCount = viewModel.items.count

        let records = [
            ContactNameRecord(familyName: "张", givenName: "三", nickname: "阿三"),
            ContactNameRecord(familyName: "", givenName: "13800138000", nickname: "test@example.com"),
        ]
        let addedFirst = viewModel.importContactRecords(records)
        #expect(addedFirst >= 2)
        #expect(viewModel.contactImportedCount == addedFirst)
        #expect(viewModel.items.contains(where: { $0.text == "张三" && $0.code == "zhangsan" && $0.isContactImported }))
        #expect(viewModel.items.contains(where: { $0.text == "张三" && $0.code == "zs" && $0.isContactImported }))
        #expect(!viewModel.items.contains(where: { $0.isContactImported && ($0.text.contains("13800138000") || $0.text.contains("@")) }))

        // Re-importing the exact same records must deduplicate to 0 new items.
        let addedSecond = viewModel.importContactRecords(records)
        #expect(addedSecond == 0)

        // One-tap removal clears only contact-imported phrases and keeps manual/starter phrases intact.
        viewModel.removeContactImportedPhrases()
        #expect(viewModel.contactImportedCount == 0)
        #expect(viewModel.items.count == initialCount)
    }
}
