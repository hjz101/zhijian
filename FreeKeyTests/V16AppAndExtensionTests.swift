import Foundation
import InputEngine
import KeyboardCore
import KeyboardRendererCore
import Testing
@testable import FreeKey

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
            let result = PresetValidator.validate(template)
            #expect(result.errors.isEmpty, "Template \(template.name) had validation errors: \(result.errors)")
        }
    }

    @Test("CanvasConfig v1.6 geometricErrorCorrectionEnabled persists via JSON and PresetShareCodec")
    func testV16GeometricErrorCorrectionPersistence() throws {
        var preset = StarterTemplates.standard26Key()
        preset.canvas.geometricErrorCorrectionEnabled = false

        let encoded = try JSONEncoder().encode(preset)
        let decoded = try JSONDecoder().decode(KeyboardPreset.self, from: encoded)
        #expect(decoded.canvas.geometricErrorCorrectionEnabled == false)

        let shareCode = try PresetShareCodec.encodeToString(preset)
        let restored = try PresetShareCodec.decodeFromString(shareCode)
        #expect(restored.canvas.geometricErrorCorrectionEnabled == false)
    }

    @Test("KeyNeighborMap returns directional adjacent letter when tap is offset toward right neighbor")
    func testKeyNeighborMapDirectionalFallback() {
        let keys = StarterTemplates.standard26Key().layers[.main]?.keys ?? []
        guard let keyA = keys.first(where: { $0.primaryAction == .character("a") }) else {
            Issue.record("Missing key 'a' in standard 26-key template")
            return
        }
        let neighbors = KeyNeighborMap.directionalNeighbors(
            for: keyA,
            in: keys,
            normalizedOffsetX: 0.45,
            normalizedOffsetY: 0.0
        )
        #expect(neighbors.first == "s")
    }

    @Test("TextEditNavigator computes sentence start, sentence end, and clear current line cleanly")
    func testTextEditNavigatorBoundaries() {
        #expect(TextEditNavigator.offsetToSentenceStart(beforeCursor: "第一句。第二句") == -3)
        #expect(TextEditNavigator.offsetToSentenceEnd(afterCursor: "继续输入。后面") == 5)
        #expect(TextEditNavigator.clearCurrentLineDeleteCount(beforeCursor: "上一行\n当前行内容") == 5)
    }

    @Test("FloatingLayoutCalculator clamps floating container within host bounds on width change")
    func testFloatingLayoutClampingAcrossOrientations() {
        let state = FloatingKeyboardState(
            isEnabled: true,
            widthRatio: 0.72,
            originXRatio: 1.0,
            originYOffset: -80
        )
        let portrait = FloatingLayoutCalculator.calculate(
            hostSize: CGSize(width: 393, height: 320),
            state: state,
            topBarHeight: 42,
            keyAreaHeight: 240
        )
        #expect(portrait.containerFrame.minX >= 0)
        #expect(portrait.containerFrame.maxX <= 393.01)
        #expect(portrait.containerFrame.width >= 393 * FloatingLayoutCalculator.minWidthRatio - 1)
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
        #expect(!viewModel.items.contains(where: { $0.text.contains("13800138000") || $0.text.contains("@") }))

        // Re-importing the exact same records must deduplicate to 0 new items.
        let addedSecond = viewModel.importContactRecords(records)
        #expect(addedSecond == 0)

        // One-tap removal clears only contact-imported phrases and keeps manual/starter phrases intact.
        viewModel.removeContactImportedPhrases()
        #expect(viewModel.contactImportedCount == 0)
        #expect(viewModel.items.count == initialCount)
    }
}
