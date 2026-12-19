import CoreGraphics
import Foundation
import ImageIO
import KeyboardCore
import KeyboardRenderer
import UIKit
import UniformTypeIdentifiers
import XCTest
@testable import FreeKeyApp

@MainActor
final class V13EditorAndExtensionTests: XCTestCase {
    func testMultiSelectAlignAndDistributeAreSingleStepUndoable() throws {
        var preset = StarterTemplates.standard26Key()
        let k1 = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.05, y: 0.10, width: 0.15, height: 0.20),
            label: "A",
            primaryAction: .character("a")
        )
        let k2 = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.30, y: 0.35, width: 0.20, height: 0.20),
            label: "B",
            primaryAction: .character("b")
        )
        let k3 = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.75, y: 0.25, width: 0.15, height: 0.20),
            label: "C",
            primaryAction: .character("c")
        )
        preset.layers[.main] = KeyLayer(id: .main, keys: [k1, k2, k3])

        let tempRoot = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let viewModel = EditorViewModel(preset: preset, heatmapRootDirectory: tempRoot)
        viewModel.isMultiSelectMode = true
        viewModel.selectedKeyIDs = [k1.id, k2.id, k3.id]

        viewModel.alignSelectedKeys(.top)
        let afterTop = try XCTUnwrap(viewModel.draft.layers[.main]?.keys)
        for key in afterTop {
            XCTAssertEqual(key.frame.y, 0.10, accuracy: 1e-6)
        }

        viewModel.distributeSelectedKeys(.horizontal)
        let afterDist = try XCTUnwrap(viewModel.draft.layers[.main]?.keys)
        let d1 = try XCTUnwrap(afterDist.first { $0.id == k1.id })
        let d2 = try XCTUnwrap(afterDist.first { $0.id == k2.id })
        let d3 = try XCTUnwrap(afterDist.first { $0.id == k3.id })
        let gap1 = d2.frame.x - (d1.frame.x + d1.frame.width)
        let gap2 = d3.frame.x - (d2.frame.x + d2.frame.width)
        XCTAssertEqual(gap1, gap2, accuracy: 1e-5)

        // Single undo reverts horizontal distribution.
        viewModel.undo()
        let revertedDist = try XCTUnwrap(viewModel.draft.layers[.main]?.keys)
        XCTAssertEqual(revertedDist.first { $0.id == k2.id }?.frame.x ?? -1, 0.30, accuracy: 1e-6)
        XCTAssertEqual(revertedDist.first { $0.id == k2.id }?.frame.y ?? -1, 0.10, accuracy: 1e-6)

        // Second undo reverts top alignment.
        viewModel.undo()
        let revertedTop = try XCTUnwrap(viewModel.draft.layers[.main]?.keys)
        XCTAssertEqual(revertedTop.first { $0.id == k2.id }?.frame.y ?? -1, 0.35, accuracy: 1e-6)
        XCTAssertEqual(revertedTop.first { $0.id == k3.id }?.frame.y ?? -1, 0.25, accuracy: 1e-6)
    }

    func testKeycapTextureDownsampleAndAssetPersistenceCollection() async throws {
        let tempRoot = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = PresetGalleryStore(libraryStore: PresetLibraryStore(rootDirectory: tempRoot))
        let basePreset = try XCTUnwrap(store.presets.first)
        let viewModel = EditorViewModel(
            preset: basePreset,
            assetURLProvider: { [store] presetId, assetName in
                store.assetURL(presetId: presetId, assetName: assetName)
            },
            heatmapRootDirectory: tempRoot
        )
        let firstKeyID = try XCTUnwrap(viewModel.draft.layers[.main]?.keys.first?.id)
        viewModel.selectedKeyID = firstKeyID

        let syntheticPNG = try makeSyntheticPNGData(width: 600, height: 600)
        try await viewModel.setKeycapTexture(syntheticPNG, target: .selectedKey)
        try await viewModel.setKeycapTexture(syntheticPNG, target: .globalNormal(isDark: false))

        let selectedTex = try XCTUnwrap(viewModel.selectedKey?.styleOverride?.textureAssetName)
        let globalTex = try XCTUnwrap(viewModel.draft.skin.light.keyStyle.textureAssetName)
        let persisted = viewModel.assetsToPersist()

        let selectedBytes = try XCTUnwrap(persisted[selectedTex])
        let globalBytes = try XCTUnwrap(persisted[globalTex])
        XCTAssertLessThanOrEqual(selectedBytes.count, 256 * 1024)
        XCTAssertLessThanOrEqual(globalBytes.count, 256 * 1024)

        let source = try XCTUnwrap(CGImageSourceCreateWithData(selectedBytes as CFData, nil))
        let props = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertLessThanOrEqual(try XCTUnwrap(props[kCGImagePropertyPixelWidth] as? Int), 256)
        XCTAssertLessThanOrEqual(try XCTUnwrap(props[kCGImagePropertyPixelHeight] as? Int), 256)

        // Save, export .kbpack, and re-import to confirm textures survive round-trip packaging.
        store.saveAndSync(viewModel.draft, assets: persisted)
        let exportedURL = try store.exportKBPack(id: viewModel.draft.id)
        defer { try? FileManager.default.removeItem(at: exportedURL) }

        let imported = try store.importKBPack(from: exportedURL)
        XCTAssertEqual(imported.skin.light.keyStyle.textureAssetName, globalTex)
        let importedKeyTex = imported.layers[.main]?.keys.first { $0.styleOverride?.textureAssetName != nil }?.styleOverride?.textureAssetName
        XCTAssertEqual(importedKeyTex, selectedTex)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.assetURL(presetId: imported.id, assetName: globalTex).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.assetURL(presetId: imported.id, assetName: selectedTex).path))
    }

    func testErgonomicAdjustmentAppliesAndUndoes() throws {
        let tempRoot = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        var preset = StarterTemplates.standard26Key()
        let keyA = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.20, y: 0.20, width: 0.15, height: 0.20),
            label: "A",
            primaryAction: .character("a")
        )
        preset.layers[.main] = KeyLayer(id: .main, keys: [keyA])

        let heatmapStore = TouchHeatmapStore(rootDirectory: tempRoot)
        let samples = (0..<12).map { _ in
            (keyId: keyA.id, layerId: LayerId.main, dx: 0.45, dy: 0.0)
        }
        try heatmapStore.recordBatch(presetId: preset.id, samples: samples)

        let viewModel = EditorViewModel(preset: preset, heatmapRootDirectory: tempRoot)
        viewModel.reloadHeatmap()

        let adjustedCount = viewModel.applyErgonomicAdjustment()
        XCTAssertEqual(adjustedCount, 1)
        let shiftedFrame = try XCTUnwrap(viewModel.draft.layers[.main]?.keys.first?.frame)
        XCTAssertGreaterThan(shiftedFrame.x, keyA.frame.x)
        XCTAssertLessThanOrEqual(shiftedFrame.x - keyA.frame.x, ErgonomicLayoutOptimizer.maxNormalizedShift + 1e-6)

        viewModel.undo()
        let undoneFrame = try XCTUnwrap(viewModel.draft.layers[.main]?.keys.first?.frame)
        XCTAssertEqual(undoneFrame, keyA.frame)
    }

    func testKeyboardViewPresentsTrackpadOverlayAndEmitsHeatmapSamples() throws {
        var preset = StarterTemplates.standard26Key()
        preset.canvas.touchHeatmapEnabled = true

        let keyA = CanvasKeySpec(
            id: UUID(),
            frame: NormalizedRect(x: 0.10, y: 0.10, width: 0.30, height: 0.40),
            label: "A",
            primaryAction: .character("a")
        )
        preset.layers[.main] = KeyLayer(id: .main, keys: [keyA])

        let view = FreeCanvasKeyboardView(
            preset: preset,
            activeLayer: .main,
            isDarkAppearance: false,
            needsInputModeSwitchKey: true,
            renderMode: .interactive
        )
        view.frame = CGRect(x: 0, y: 0, width: 400, height: 260)
        view.layoutIfNeeded()

        // Trackpad overlay toggles cleanly and stays mutually exclusive with emoji overlay.
        XCTAssertTrue(view.trackpadOverlay.isHidden)
        view.presentTrackpadOverlay()
        XCTAssertFalse(view.trackpadOverlay.isHidden)
        view.dismissAllOverlays()
        XCTAssertTrue(view.trackpadOverlay.isHidden)

        // Clean primary tap emits bounded touch sample.
        var recordedSample: (UUID, Double, Double)?
        view.onTouchSample = { keyId, dx, dy in
            recordedSample = (keyId, dx, dy)
        }

        let topBarHeight = CGFloat(preset.canvas.topBarHeight)
        let keyAreaHeight = view.bounds.height - topBarHeight
        // `simulateCleanPrimaryTap(at:)` takes canvasContainerView-local coordinates
        // (keyA spans x: 40..160, y: 10%..50% of keyAreaHeight).
        let tapPoint = CGPoint(
            x: 115,
            y: keyAreaHeight * 0.30
        )
        view.simulateCleanPrimaryTap(at: tapPoint)

        let sample = try XCTUnwrap(recordedSample)
        XCTAssertEqual(sample.0, keyA.id)
        XCTAssertGreaterThan(sample.1, 0)
        XCTAssertLessThanOrEqual(abs(sample.1), 0.75)
        XCTAssertLessThanOrEqual(abs(sample.2), 0.75)
    }

    // MARK: - Helpers

    private func makeTempDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("freekey-v13-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSyntheticPNGData(width: Int, height: Int) throws -> Data {
        let bytesPerRow = width * 4
        var pixels = [UInt8](repeating: 0, count: bytesPerRow * height)
        for y in 0..<height {
            for x in 0..<width {
                let idx = y * bytesPerRow + x * 4
                pixels[idx] = UInt8((x * 255) / max(1, width))
                pixels[idx + 1] = UInt8((y * 255) / max(1, height))
                pixels[idx + 2] = 180
                pixels[idx + 3] = 220
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let cgImage = try XCTUnwrap(
            pixels.withUnsafeMutableBytes { buffer in
                CGContext(
                    data: buffer.baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: bytesPerRow,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )?.makeImage()
            }
        )
        let output = NSMutableData()
        let dest = try XCTUnwrap(
            CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(dest, cgImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return output as Data
    }
}
