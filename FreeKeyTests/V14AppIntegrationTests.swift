import Foundation
import KeyboardCore
import Testing
import UIKit
@testable import FreeKeyApp

@MainActor
struct V14AppIntegrationTests {
    @Test func testQRCodeGenerateAndDecodeRoundTripForStandardPreset() throws {
        let original = StarterTemplates.standard26Key()
        let code = try PresetShareCodec.encode(original)
        #expect(code.hasPrefix(PresetShareCodec.prefix))
        #expect(code.utf8.count <= PresetShareCodec.maxRecommendedQRBytes)

        let qrImage = try #require(QRCodeUtility.generateQRImage(from: code, scale: 6.0))
        let pngData = try #require(qrImage.pngData())
        let decodedString = try #require(QRCodeUtility.decodeQRCode(from: pngData))
        #expect(decodedString == code)

        let decodedPreset = try PresetShareCodec.decode(decodedString)
        #expect(decodedPreset.id != original.id)
        #expect(decodedPreset.name == original.name)
        #expect(decodedPreset.layers[.main]?.keys.count == original.layers[.main]?.keys.count)
    }

    @Test func testGalleryStoreShareCodeImportAndFullBackupMergeReplace() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v14-integration-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = PresetGalleryStore(libraryStore: PresetLibraryStore(rootDirectory: tempRoot))
        let initialCount = store.presets.count
        let firstPreset = try #require(store.presets.first)

        // Share code export + import assigns a fresh UUID and appends without overwriting.
        let shareCode = try store.exportShareCode(id: firstPreset.id)
        let imported = try store.importShareCode(shareCode)
        #expect(imported.id != firstPreset.id)
        #expect(store.presets.count == initialCount + 1)

        // Full backup export + manifest inspection.
        let exportResult = try store.exportFullBackup(includeRimePacks: false)
        defer { try? FileManager.default.removeItem(at: exportResult.url) }
        let manifest = try store.inspectFullBackup(at: exportResult.url)
        #expect(manifest.presetCount == initialCount + 1)
        #expect(manifest.includesRimePacks == false)

        // Delete one preset locally, then test Merge restore brings it back.
        store.delete(id: imported.id)
        #expect(store.presets.count == initialCount)

        let mergeSummary = try store.restoreFullBackup(from: exportResult.url, mode: .merge)
        #expect(mergeSummary.importedPresets == 1)
        #expect(store.presets.count == initialCount + 1)

        // Create an extra local preset, then test Replace All restores exact backup count.
        _ = store.createFromTemplate(StarterTemplates.standard26Key())
        #expect(store.presets.count == initialCount + 2)

        let replaceSummary = try store.restoreFullBackup(from: exportResult.url, mode: .replaceAll)
        #expect(replaceSummary.importedPresets == initialCount + 1)
        #expect(store.presets.count == initialCount + 1)
    }

    @Test func testMacroExecutionSequenceAndZeroClipboardReadsWhenUnused() {
        var clipboardReads = 0
        let codeBlockPlan = MacroExecutor.buildPlan(
            steps: [.insertText("```\n\n```"), .moveCursor(-4)],
            clipboardTextProvider: {
                clipboardReads += 1
                return "SHOULD_NOT_READ"
            }
        )
        #expect(clipboardReads == 0)
        #expect(codeBlockPlan.missingClipboardForTemplate == false)
        #expect(codeBlockPlan.operations == [.insertText("```\n\n```"), .moveCursor(-4)])

        // When {{clipboard}} appears twice, provider must still be read at most once.
        var lazyReads = 0
        let linkPlan = MacroExecutor.buildPlan(
            steps: [
                .insertText("A={{clipboard}}"),
                .enter,
                .insertText("B={{clipboard}}"),
            ],
            clipboardTextProvider: {
                lazyReads += 1
                return "https://freekey.local"
            }
        )
        #expect(lazyReads == 1)
        #expect(linkPlan.operations == [
            .insertText("A=https://freekey.local"),
            .insertText("\n"),
            .insertText("B=https://freekey.local"),
        ])

        // Verify LiveTestSession executes bracket-centering macro cleanly.
        let session = LiveTestSession()
        session.handleKeyAction(
            .macro([.insertText("（）"), .moveCursor(-1)]),
            onSwitchLayer: { _ in },
            onDismiss: {}
        )
        #expect(session.text == "（）")
        #expect(session.cursorOffset == 1)
    }
}
